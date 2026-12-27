use aerove_meow_core::{api::CoreApi, probe_policy::ProbePolicies, providers::{ControlPlane, OwnedLoadScope}};
use axum::Router;
use meow_common::{probe_policy::{ProbePolicy,ProbeScope,ProbeSource},transport_tasks::{TransportTaskContext,TransportScope,Work}};
use meow_tunnel::Tunnel;
use std::{io,future::Future,pin::Pin,sync::Arc,time::Duration};
use tokio::{io::{AsyncReadExt,AsyncWriteExt},net::TcpListener,sync::mpsc,task::AbortHandle};
use tokio_util::sync::CancellationToken;

struct Source { plane:Arc<ControlPlane>, policy:Arc<ProbePolicy>, cancel:CancellationToken }
impl ProbeSource for Source {
    fn snapshot(&self)->io::Result<Arc<ProbePolicy>>{if self.cancel.is_cancelled(){Err(io::ErrorKind::Interrupted.into())}else{Ok(self.policy.clone())}}
    fn snapshot_with_epoch(&self)->io::Result<(Arc<ProbePolicy>,Option<u64>)>{Ok((self.snapshot()?,Some(self.plane.stamp().0)))}
    fn cancelled(&self)->Pin<Box<dyn Future<Output=()>+Send+'_>>{Box::pin(self.cancel.cancelled())}
}
struct Transport { source:Arc<Source>, probe:ProbeScope, finished:mpsc::UnboundedSender<u64> }
impl TransportTaskContext for Transport {
    fn spawn(&self,_work:Work)->io::Result<AbortHandle>{Err(io::Error::other("unexpected health task spawn"))}
    fn wrap(&self,work:Work)->Work {
        let epoch=self.source.plane.stamp().0;let probe=self.probe.clone();let finished=self.finished.clone();
        Box::pin(async move{probe.scope(work).await;let _=finished.send(epoch);})
    }
}
async fn request(origin:&TcpListener)->tokio::net::TcpStream {
    let(mut stream,_)=tokio::time::timeout(Duration::from_secs(5),origin.accept()).await.unwrap().unwrap();
    let mut header=Vec::new();while !header.ends_with(b"\r\n\r\n"){header.push(stream.read_u8().await.unwrap());assert!(header.len()<8192);}
    let request_line = header.split(|byte| *byte == b'\r').next().unwrap();
    assert_eq!(request_line, b"HEAD /health HTTP/1.1", "unexpected probe request line: {}", String::from_utf8_lossy(request_line));
    stream
}
#[tokio::test(flavor="multi_thread",worker_threads=3)]
async fn real_periodic_round_reenters_context_and_rejects_old_epoch_health_before_next_round() {
    let origin=TcpListener::bind("127.0.0.1:0").await.unwrap();let address=origin.local_addr().unwrap();
    let scope=OwnedLoadScope::new();let yaml=format!("strict: true\nproxy-groups: [{{name: AUTO,type: fallback,proxies: [DIRECT],url: 'http://{address}/health',interval: 1,lazy: false}}]\nrules: ['MATCH,AUTO']\n");
    let config=meow_config::load_config_from_str_owned(&yaml,&scope).await.unwrap();
    let specs=meow_config::extract_health_check_specs(config.raw.proxy_groups.as_deref().unwrap_or(&[]));assert_eq!(specs.len(),1);
    let tunnel=Tunnel::new_with_slot(config.dns.resolver_slot.clone());
    let cancel=CancellationToken::new();let api=CoreApi::assemble_with_epoch(&config,tunnel.clone(),"127.0.0.1:12345".parse().unwrap(),
        "health-round-private-secret-00000001",None,Router::new(),600,cancel.clone()).unwrap();
    tunnel.update_routing(config.proxies,config.rules,config.sub_rules, config.dialer_registry);let events=api.control.activate_groups(&scope).unwrap();
    let source=Arc::new(Source{plane:api.control.plane.clone(),policy:Arc::new(ProbePolicy{unified_delay:false,tcp_concurrent:true}),cancel});
    let probe=ProbeScope::new(source.clone());let (finished,mut rounds)=mpsc::unbounded_channel();
    let transport=TransportScope::new(Arc::new(Transport{source,probe:probe.clone(),finished}));
    let weak=tunnel.weak_inner();let spec=specs[0].clone();
    let health=scope.spawn_owned(async move{transport.scope(meow_tunnel::health_check::run_health_check_loop(weak,spec)).await}).unwrap();
    let direct=tunnel.route_snapshot().proxies["DIRECT"].clone();let history=direct.health().delay_history().len();
    let mut old=request(&origin).await;let old_snapshot=probe.snapshot().unwrap();
    let (stamp,installed)=api.control.plane.commit_policy(600,true,||()).unwrap();assert!(installed.is_some());assert!(stamp.0>600);
    old_snapshot.scope(async{direct.health().record_delay(777);}).await;assert_eq!(direct.health().delay_history().len(),history);
    old.write_all(b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n").await.unwrap();
    assert_eq!(tokio::time::timeout(Duration::from_secs(5),rounds.recv()).await.unwrap(),Some(600));
    assert_eq!(direct.health().delay_history().len(),history);
    let mut fresh=request(&origin).await;fresh.write_all(b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n").await.unwrap();
    assert_eq!(tokio::time::timeout(Duration::from_secs(5),rounds.recv()).await.unwrap(),Some(stamp.0));
    assert_eq!(direct.health().delay_history().len(),history+1);assert!(direct.health().last_delay()>0);
    api.control.cancel();scope.close().await.unwrap();assert!(health.await.unwrap_err().is_cancelled());if let Err(error)=events.await{assert!(error.is_cancelled());}api.cancel();api.join().await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 3)]
async fn owned_groups_honor_global_lazy_and_wake_on_user_traffic() {
    let lazy_origin = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let eager_origin = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let business_origin = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let lazy_address = lazy_origin.local_addr().unwrap();
    let eager_address = eager_origin.local_addr().unwrap();
    let yaml = format!("strict: true\nhealth-check-lazy: true\nproxy-groups:\n - {{name: LAZY,type: fallback,proxies: [DIRECT],url: 'http://{lazy_address}/health',interval: 60}}\n - {{name: EAGER,type: url-test,proxies: [DIRECT],url: 'http://{eager_address}/health',interval: 60,lazy: false}}\nrules: ['MATCH,LAZY']\n");
    let scope = OwnedLoadScope::new();
    let config = meow_config::load_config_from_str_owned(&yaml, &scope).await.unwrap();
    let specs = meow_config::extract_health_check_specs_with_default(
        config.raw.proxy_groups.as_deref().unwrap(), config.general.health_check_lazy);
    let tunnel = Tunnel::new_with_slot(config.dns.resolver_slot.clone());
    tunnel.update_routing(config.proxies, config.rules, config.sub_rules, config.dialer_registry);
    let cancel = CancellationToken::new();
    let plane = ControlPlane::new(601, cancel.clone()).unwrap();
    let probes = ProbePolicies::new(ProbePolicy { unified_delay: false, tcp_concurrent: true }, plane, cancel);
    let tasks: Vec<_> = meow_tunnel::health_check::owned_health_check_loops(tunnel.weak_inner(), specs)
        .map(|health| {
            let probe = probes.scope();
            scope.spawn_owned(async move { probe.run_owned(health).await.unwrap() }).unwrap()
        }).collect();
    let respond = b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n";
    request(&eager_origin).await.write_all(respond).await.unwrap();

    let lazy = tunnel.route_snapshot().proxies["LAZY"].clone();
    let mut metadata = meow_common::Metadata {
        host: "127.0.0.1".into(),
        dst_port: business_origin.local_addr().unwrap().port(),
        internal: true,
        ..Default::default()
    };
    let connection = lazy.dial_tcp(&metadata).await.unwrap();
    drop((connection, business_origin.accept().await.unwrap()));
    assert_eq!(lazy.usage_generation(), 0);
    assert!(tokio::time::timeout(Duration::from_millis(150), lazy_origin.accept()).await.is_err());

    metadata.internal = false;
    let connection = lazy.dial_tcp(&metadata).await.unwrap();
    drop((connection, business_origin.accept().await.unwrap()));
    assert_eq!(lazy.usage_generation(), 1);
    request(&lazy_origin).await.write_all(respond).await.unwrap();
    assert!(tokio::time::timeout(Duration::from_millis(150), lazy_origin.accept()).await.is_err());
    scope.close().await.unwrap();
    for task in tasks {
        assert!(task.await.unwrap_err().is_cancelled());
    }
    probes.close_and_join().await;
}
