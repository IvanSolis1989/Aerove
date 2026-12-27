use crate::{api::CoreApi, control::RouteControl, network_context::{NetworkContext, NetworkContextSlot, TunnelCapture}, runtime_plan::{RuntimeMode, RuntimePlan}, tun_driver::TunDriver, tunnel_packets::TunnelPackets};
use axum::Router;
use futures::FutureExt;
use meow_config::{ListenerSpec, NamedListener, owned_load::OwnedLoadScope};
use meow_tunnel::Tunnel;
use parking_lot::Mutex;
use serde::Serialize;
use std::{io, net::SocketAddr, os::fd::{AsFd, AsRawFd, OwnedFd}, panic::AssertUnwindSafe, sync::{Arc, atomic::{AtomicBool, AtomicU64, Ordering}}, time::Duration};
use tokio::{io::{AsyncReadExt, AsyncWriteExt}, net::{TcpListener, TcpStream, UdpSocket}, sync::{mpsc, oneshot, watch, Notify}, task::{JoinHandle, JoinSet}};
use tokio_util::sync::CancellationToken;
use crate::flow_owner::FlowOwnerLookup;
use crate::providers::provider_health;

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OwnedStatus {
    pub state: &'static str, pub error: Option<String>, pub api_address: Option<SocketAddr>,
    pub runtime_mode: &'static str, pub tun_ready: bool, pub user_listeners_ready: bool,
    pub listening: bool, pub core_ready: bool,
}
#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ListenerStatus {
    pub listening: bool, pub tun_ready: bool, pub user_listeners_ready: bool, pub active_ports: Vec<u16>,
    pub core_epoch: String, pub only_statistics_proxy: bool, pub unified_delay: bool,
    pub tcp_concurrent: bool, pub find_process_mode: &'static str,
}
pub(crate) type RegisterControl = Arc<dyn Fn(Arc<RouteControl>, Tunnel) -> bool + Send + Sync>;
enum Command { GeoPrepare(crate::geo_reload::Prepare,CancellationToken,oneshot::Sender<io::Result<crate::geo_reload::Status>>), GeoCommit(crate::geo_reload::Commit,CancellationToken,oneshot::Sender<io::Result<crate::geo_reload::Status>>), GeoAbort(crate::geo_reload::Token,oneshot::Sender<io::Result<crate::geo_reload::Status>>), Network(crate::network_api::Apply, CancellationToken, u64, Option<Arc<crate::network_api::ConnectionExit>>, oneshot::Sender<Result<crate::network_api::Receipt, crate::network_api::Failure>>), HostPolicy(String, oneshot::Sender<io::Result<String>>), Park(oneshot::Sender<io::Result<()>>), Resume(Option<OwnedFd>, oneshot::Sender<io::Result<()>>) }

#[cfg(test)]
#[derive(Clone, Copy, PartialEq, Eq)]
enum NetworkApplyBoundary { Joined, Bound }
#[cfg(test)]
struct NetworkApplyBarrier {
    boundary: NetworkApplyBoundary, reached: oneshot::Sender<Option<Arc<UserActivation>>>, release: oneshot::Receiver<()>,
}

#[derive(Default)]
struct CleanupState { confirmed: AtomicBool, uncertain: AtomicBool }
impl CleanupState {
    async fn park(&self, active: &mut ActiveListeners) -> io::Result<()> {
        self.uncertain.store(true, Ordering::Release);
        active.close().await?;
        self.uncertain.store(false, Ordering::Release);
        Ok(())
    }
    fn complete(&self, loaded: bool, closed: bool) -> bool {
        let confirmed = loaded && closed && !self.uncertain.load(Ordering::Acquire);
        self.confirmed.store(confirmed, Ordering::Release);
        confirmed
    }
}

pub struct OwnedRuntime {
    plane: Arc<crate::providers::ControlPlane>,
    policies: Arc<crate::request_policies::RequestPolicies>,
    probes: Arc<crate::probe_policy::ProbePolicies>,
    processes: Arc<crate::process_policies::ProcessPolicies>,
    network_slot: Arc<NetworkContextSlot>,
    network_policy: Mutex<Option<Arc<crate::network_policy::NetworkPolicyOwner>>>,
    geo: Mutex<Option<Arc<crate::geo_reload::Transactions>>>,
    user_controller: Mutex<Option<Arc<crate::user_controller::Owner>>>,
    statistics: Mutex<Option<Arc<crate::statistics_policies::StatisticsPolicies>>>,
    tunnel_capture: Arc<std::sync::OnceLock<std::sync::Weak<TunnelCapture>>>,
    cancel: CancellationToken, scope: Mutex<Option<Arc<OwnedLoadScope>>>, network: Mutex<Option<NetworkContext>>,
    status: watch::Sender<OwnedStatus>, listeners: Mutex<ListenerStatus>, commands: mpsc::Sender<Command>,
    failure: Mutex<Option<crate::runtime::Failure>>,
    original_failure: Mutex<Option<Arc<io::Error>>>,
    startup_diagnostic: AtomicBool,
    safe_startup: crate::startup_diagnostic::Shared,
    task: tokio::sync::Mutex<Option<JoinHandle<()>>>,
    listener_intents: AtomicU64,
    network_state: Mutex<crate::network_api::StateValue>,
    network_fence: Arc<Mutex<()>>,
    #[cfg(test)]
    network_apply_barrier: Mutex<Option<NetworkApplyBarrier>>,
    #[cfg(test)]
    network_bind_attempts: AtomicU64,
    #[cfg(test)]
    control_setup_probe: Mutex<Option<Box<dyn FnOnce(&Arc<Self>, &Arc<CoreApi>) -> io::Result<()> + Send>>>,
    cleanup: CleanupState,
    transports: Arc<crate::transport_tasks::TransportTasks>,
    transport_scope: crate::transport_tasks::ScopeSlot,
}
fn error(message: &'static str) -> io::Error { io::Error::other(message) }

fn cleanup_outcome<E: std::fmt::Display>(result: &Result<(), E>) -> serde_json::Value {
    match result {
        Ok(()) => serde_json::json!({"ok":true}),
        Err(cause) => serde_json::json!({"ok":false,"error":cause.to_string()}),
    }
}

fn join_cleanup_results<const N: usize>(results: [(&str, io::Result<()>); N]) -> io::Result<()> {
    let failures: Vec<String> = results.into_iter().filter_map(|(stage,result)|
        result.err().map(|cause| format!("{stage}: {cause}"))).collect();
    if failures.is_empty() { Ok(()) } else { Err(io::Error::other(failures.join("; "))) }
}

fn group_activation_error(cause: crate::control::ControlError) -> io::Error {
    match cause {
        crate::control::ControlError::DialerProxyNotIntegrated => io::Error::other(crate::runtime::Failure {
            code: "managedDialerProxyGraphNotIntegrated",
            field: Some("proxies.dialer-proxy".to_owned()),
            reason: Some("injected dialer edges require managed graph activation and health/selection ownership".to_owned()),
        }),
        _ => error("groupActivationFailed"),
    }
}

impl OwnedRuntime {
    pub(crate) fn start(json: String, fd: Option<OwnedFd>, network: NetworkContext, generation: u64,
        cancel: CancellationToken, register: RegisterControl, lookup: Option<Arc<dyn FlowOwnerLookup>>,
        install_owner: impl FnOnce(Arc<Self>)) -> io::Result<Arc<Self>> {
        Self::start_observed(json, fd, network, generation, cancel, register, lookup, install_owner,
            crate::startup_diagnostic::Diagnostic::shared())
    }
    pub(crate) fn start_observed(json: String, fd: Option<OwnedFd>, network: NetworkContext, generation: u64,
        cancel: CancellationToken, register: RegisterControl, lookup: Option<Arc<dyn FlowOwnerLookup>>,
        install_owner: impl FnOnce(Arc<Self>), safe_startup: crate::startup_diagnostic::Shared) -> io::Result<Arc<Self>> {
        let raw_fd = fd.as_ref().map_or(-1, AsRawFd::as_raw_fd);
        let mode = serde_json::from_str::<serde_json::Value>(&json).ok().and_then(|v| v.get("runtimeMode").and_then(|v| v.as_str()).map(str::to_owned));
        safe_startup.lock().advance(crate::startup_diagnostic::Stage::PlanDecode);
        let plan = Arc::new(RuntimePlan::parse(&json, raw_fd, mode.as_deref() == Some("tun"), false)?);
        let fake_ip_root = plan.fake_ip_store_root.as_deref()
            .map(|root| crate::resource_roots::validate_fake_ip_root(root, plan.cache_root.as_deref()))
            .transpose()?;
        safe_startup.lock().advance(crate::startup_diagnostic::Stage::HostPolicy);
        let initial_probe = crate::probe_policy::ProbePolicies::from_host(&plan.host_policy_yaml)?;
        let initial_policy = crate::request_policies::RequestPolicies::from_host(&plan.host_policy_yaml)?;
        let find_mode = crate::process_policies::ProcessPolicies::from_host(&plan.host_policy_yaml)?.wire();
        if find_mode == "always" && plan.runtime_mode == RuntimeMode::Tun && lookup.is_none() { return Err(error("connectionOwnerRequired")); }
        let lookup = if plan.runtime_mode == RuntimeMode::Tun { lookup } else { None };
        let runtime = tokio::runtime::Handle::try_current().map_err(|_| error("runtimeUnavailable"))?;
        let plane = crate::providers::ControlPlane::new(generation, cancel.clone()).map_err(error)?;
        if cancel.is_cancelled() { plane.cancel(); }
        let policies = crate::request_policies::RequestPolicies::new(initial_policy, plane.clone(), cancel.clone())?;
        let processes = crate::process_policies::ProcessPolicies::new(generation,lookup.clone(),crate::process_policy::FindProcessMode::parse(find_mode)?,plane.clone(),cancel.clone())?;
        let probes = crate::probe_policy::ProbePolicies::new(initial_probe.clone(), plane.clone(), cancel.clone());
        let tunnel_capture = Arc::new(std::sync::OnceLock::new());
        let network = network.with_control_plane(plane.clone()).with_request_policy(policies.clone()).with_probe_policies(probes.clone()).with_tunnel_capture(tunnel_capture.clone());
        safe_startup.lock().advance(crate::startup_diagnostic::Stage::PhysicalDns);
        let network = match network.dns_owner() {
            Some(owner) => network.with_dns_transport(owner.transport_scope(&network)),
            None => {
                let raw = meow_config::parse_raw_yaml(&plan.engine_yaml).map_err(|_| error("invalidConfig"))?;
                let ipv6 = meow_config::effective_ipv6(raw.ipv6);
                if plan.physical_network.handle.is_none() && network.network_handle().is_none()
                    && plan.physical_network.dns.default_interface.is_none() && plan.physical_network.dns.interfaces.is_empty()
                    && (plan.runtime_mode == RuntimeMode::Proxy || plan.initially_parked) {
                    crate::physical_dns::PhysicalResolver::not_connected(network,ipv6)?.network()
                } else {
                    let servers = network.physical_dns_snapshot().ok_or_else(|| error("physicalDnsSnapshotMissing"))?;
                    crate::physical_dns::PhysicalResolver::from_servers(servers,network,ipv6)?.network()
                }
            }
        };
        let network = network.with_physical_dns_plan(plan.physical_network.dns.clone());
        let network_slot = NetworkContextSlot::new(&network);
        let network = network_slot.view(&network);
        let transports = crate::transport_tasks::TransportTasks::new();
        let transport_scope = Arc::new(std::sync::OnceLock::new());
        let network = network.with_transport(transports.clone(), transport_scope.clone());
        let scope = OwnedLoadScope::with_context_and_fake_ip_root(Arc::new(network.clone()), fake_ip_root);
        transport_scope.set(Arc::downgrade(&scope)).map_err(|_| error("transportScopeAlreadySet"))?;
        let (status, _) = watch::channel(OwnedStatus { state: "Starting", error: None, api_address: None,
            runtime_mode: if plan.runtime_mode == RuntimeMode::Tun { "tun" } else { "proxy" },
            tun_ready: false, user_listeners_ready: false, listening: false, core_ready: false });
        let (commands, receiver) = mpsc::channel(8);
        let owner = Arc::new(Self { plane, policies, probes, processes, network_slot, network_policy: Mutex::new(None), geo:Mutex::new(None), user_controller: Mutex::new(None), statistics: Mutex::new(None), tunnel_capture, cancel: cancel.clone(), scope: Mutex::new(Some(scope.clone())), network: Mutex::new(Some(network.clone())),
            status, commands, failure: Mutex::new(None), original_failure: Mutex::new(None), safe_startup, startup_diagnostic: AtomicBool::new(false), listeners: Mutex::new(ListenerStatus { listening: false, tun_ready: false,
                user_listeners_ready: false, active_ports: Vec::new(), core_epoch: generation.to_string(),
                only_statistics_proxy: crate::statistics_policies::StatisticsPolicies::from_host(&plan.host_policy_yaml)?, unified_delay: initial_probe.unified_delay, tcp_concurrent: initial_probe.tcp_concurrent, find_process_mode: find_mode }),
            task: tokio::sync::Mutex::new(None), listener_intents: AtomicU64::new(0), network_state: Mutex::new(crate::network_api::StateValue::default()), network_fence: Arc::new(Mutex::new(())),
            #[cfg(test)] network_apply_barrier: Mutex::new(None),
            #[cfg(test)] network_bind_attempts: AtomicU64::new(0),
            #[cfg(test)] control_setup_probe: Mutex::new(None),
            cleanup: CleanupState::default(), transports, transport_scope });
        // Register before spawn so cancellation always sees the typed-error owner.
        install_owner(owner.clone());
        let worker = owner.clone();
        let task = runtime.spawn(async move {
            let mut core = None;
            // Keep startup ownership outside the unwinding serve future: CoreApi::drop
            // cancels the shared plane and must not reclassify an IO failure as a stop.
            let mut startup_api = None;
            let serving = Box::pin(worker.serve(json, plan, fd, network.clone(), scope.clone(), generation, register, receiver, &mut core, &mut startup_api));
            let result = AssertUnwindSafe(serving).catch_unwind().await
                .map(|result| result.map_err(Arc::new));
            if let Ok(Err(cause)) = &result {
                let mut original = worker.original_failure.lock();
                if original.is_none() { *original = Some(cause.clone()); }
            }
            let stopping = cancel.is_cancelled();
            match &result {
                Ok(Err(cause)) if !stopping => worker.safe_startup.lock().record_io(cause),
                Err(_) => {
                    let mut diagnostic = worker.safe_startup.lock(); let stage = diagnostic.stage;
                    diagnostic.record_code(stage, "ownedRuntimePanicked");
                },
                _ => {},
            }
            let mut cleanup_details = serde_json::Map::new();
            cleanup_details.insert("serve".into(), match &result {
                Ok(result) => cleanup_outcome(result),
                Err(payload) => serde_json::json!({"ok":false,"panicked":true,"error":payload.downcast_ref::<&str>().copied()
                    .or_else(||payload.downcast_ref::<String>().map(String::as_str)).unwrap_or("ownedRuntimePanicked")}),
            });
            cleanup_details.insert("stopping".into(),stopping.into());
            if !stopping && !worker.safe_startup.lock().completed
                && result.as_ref().is_ok_and(|outcome| outcome.is_err()) {
                worker.startup_diagnostic.store(true, Ordering::Release);
            }
            worker.plane.cancel(); scope.cancel();
            let geo=worker.geo.lock().clone();
            let geo_closed=match geo {Some(geo)=>geo.close().await,None=>Ok(())};
            cleanup_details.insert("geo".into(),cleanup_outcome(&geo_closed));
            let user = worker.user_controller.lock().clone();
            let user_closed = match &user { Some(owner) => owner.stop().await, None => Ok(()) };
            cleanup_details.insert("userController".into(),cleanup_outcome(&user_closed));
            let closed = match core {
                Some(mut core) => core.close().await,
                None => {
                    if let Some(api) = startup_api.as_ref() { api.cancel(); api.join().await; }
                    Ok(())
                },
            };
            drop(startup_api.take());
            cleanup_details.insert("core".into(),cleanup_outcome(&closed));
            let closed = closed.and(user_closed).and(geo_closed);
            let network_policy = worker.network_policy.lock().clone();
            let network_closed = match &network_policy {
                Some(owner) => match owner.close().await { Ok(()) => Ok(()), Err(_) if owner.cleanup_confirmed() => Ok(()), Err(cause) => Err(io::Error::other(cause)) },
                None => match network.dns_owner() {
                    Some(owner) => match owner.close().await { Ok(()) => Ok(()), Err(_) if owner.cleanup_confirmed() => Ok(()), Err(cause) => Err(io::Error::other(cause)) },
                    None => Ok(()),
                }
            };
            cleanup_details.insert("networkDns".into(),cleanup_outcome(&network_closed));
            cleanup_details.insert("networkFailure".into(),serde_json::json!(network_policy.as_ref().and_then(|owner|owner.failure())));
            cleanup_details.insert("userControllerFailure".into(),serde_json::json!(user.as_ref().and_then(|owner|owner.failure())));
            let closed = closed.and(network_closed);
            let transports = worker.transports.close_joined().await.map(|_| ());
            cleanup_details.insert("transports".into(),cleanup_outcome(&transports));
            let closed = closed.and(transports);
            worker.probes.close_and_join().await;
            let loaded = scope.close().await;
            cleanup_details.insert("probes".into(),serde_json::json!({"ok":true}));
            cleanup_details.insert("loads".into(),cleanup_outcome(&loaded));
            let fake_ip = if closed.is_ok() && loaded.is_ok() && worker.safe_startup.lock().completed {
                if let Some(resolver) = worker.network_slot.current_core_resolver() {
                    tokio::task::spawn_blocking(move || resolver.shutdown_fake_ip())
                        .await.map_err(io::Error::other).and_then(|persisted| persisted)
                } else {
                    Err(error("activeDnsResolverMissing"))
                }
            } else {
                Ok(())
            };
            cleanup_details.insert("fakeIp".into(),cleanup_outcome(&fake_ip));
            let processes = worker.processes.close_after_flows_join();
            cleanup_details.insert("processes".into(),cleanup_outcome(&processes));
            let closed = closed.and(processes);
            network.cancel();
            let old_scope = worker.scope.lock().take(); drop(old_scope);
            let old_network = worker.network.lock().take(); drop(old_network);
            let cleanup_confirmed = worker.cleanup.complete(matches!(loaded, Ok(()) | Err("providerThreadPanicked")), closed.is_ok());
            if cleanup_confirmed {
                worker.network_slot.retire_after_join();
                let old_user = worker.user_controller.lock().take();
                let old_network = worker.network_policy.lock().take();
                let old_geo=worker.geo.lock().take();drop(old_geo);
                let old_statistics = worker.statistics.lock().take();
                drop((old_user,old_network,old_statistics));
            }
            cleanup_details.insert("acknowledged".into(),cleanup_confirmed.into());
            cleanup_details.insert("parkUncertain".into(),worker.cleanup.uncertain.load(Ordering::Acquire).into());
            let cleanup_failed = closed.is_err() || (loaded.is_ok() && !cleanup_confirmed);
            worker.safe_startup.lock().cleaned(!cleanup_failed, loaded.is_ok());
            let cleanup_failure = cleanup_failed.then(|| crate::runtime::Failure {
                code:"runtimeCleanupFailed", field:Some("runtime.cleanup".into()),
                reason:Some(serde_json::Value::Object(cleanup_details).to_string()),
            });
            if let Some(detail) = &cleanup_failure { *worker.failure.lock() = Some(detail.clone()); }
            let fake_ip_failure = fake_ip.err().map(|cause| crate::runtime::Failure {
                code: "fakeIpPersistFailed",
                field: Some("profile.store-fake-ip".into()),
                reason: Some(cause.to_string()),
            });
            let failure = match (result, loaded, closed) {
                (_, _, _) if cleanup_failed => cleanup_failure.map(|failure|failure.to_string()),
                (_, _, _) if fake_ip_failure.is_some() => {
                    let detail = fake_ip_failure.expect("checked Fake-IP persistence error");
                    let message = detail.to_string();
                    *worker.failure.lock() = Some(detail);
                    Some(message)
                },
                (_, Err(_), _) => Some("loadJoinFailed".to_owned()),
                (_, _, _) if network_policy.as_ref().and_then(|owner| owner.failure()).is_some() => network_policy.as_ref().and_then(|owner| owner.failure()).map(str::to_owned),
                (_, _, _) if user.as_ref().and_then(|owner| owner.failure()).is_some() => user.as_ref().and_then(|owner| owner.failure()).map(str::to_owned),
                (_, _, _) if worker.transports.panicked() => Some("transportTaskPanicked".to_owned()),
                (Err(_), _, _) => Some("ownedRuntimePanicked".to_owned()),
                (Ok(Err(failure)), _, _) if !stopping => {
                    // Cleanup/owner failures take priority over the selected serve error.
                    if let Some(detail) = crate::runtime::failure_detail(&failure) {
                        *worker.failure.lock() = Some(detail.clone());
                    }
                    Some(failure.to_string())
                },
                _ => None,
            };
            worker.status.send_modify(|status| {
                status.state = if failure.is_some() { "Failed" } else { "Exited" }; status.error = failure.clone();
                status.core_ready = false; status.listening = false; status.tun_ready = false;
                status.user_listeners_ready = false; status.api_address = None;
            });
            worker.publish_inactive();
        });
        *owner.task.try_lock().expect("new owned runtime task") = Some(task);
        Ok(owner)
    }

    pub fn user_controller(&self) -> io::Result<Arc<crate::user_controller::Owner>> { self.user_controller.lock().clone().ok_or_else(|| error("runtimeNotReady")) }
    pub fn statistics(&self) -> io::Result<Arc<crate::statistics_policies::StatisticsPolicies>> { self.statistics.lock().clone().ok_or_else(|| error("runtimeNotReady")) }
    pub fn network_policy(&self) -> io::Result<Arc<crate::network_policy::NetworkPolicyOwner>> { self.network_policy.lock().clone().ok_or_else(|| error("runtimeNotReady")) }
    pub fn network_identity(&self) -> (Option<u64>,Option<Vec<SocketAddr>>) { self.network_slot.current_identity() }
    pub(crate) fn publish_statistics(&self, only: bool) { self.listeners.lock().only_statistics_proxy = only; }
    pub fn policies(&self) -> Arc<crate::request_policies::RequestPolicies> { self.policies.clone() }
    pub fn processes(&self) -> Arc<crate::process_policies::ProcessPolicies> { self.processes.clone() }
    pub(crate) fn publish_process_mode(&self, mode: &'static str) { self.listeners.lock().find_process_mode = mode; }
    pub(crate) fn publish_probe_policy(&self, policy: &meow_common::probe_policy::ProbePolicy) {
        let mut status = self.listeners.lock(); status.unified_delay = policy.unified_delay; status.tcp_concurrent = policy.tcp_concurrent;
    }
    pub fn probes(&self) -> Arc<crate::probe_policy::ProbePolicies> { self.probes.clone() }
    pub async fn host_policy_command(&self, json: String) -> io::Result<String> {
        if json.len() > 65536 { return Err(error("hostPolicyCommandTooLarge")); }
        let (reply, receipt) = oneshot::channel();
        tokio::select! { biased;
            _ = self.cancel.cancelled() => return Err(error("runtimeExited")),
            result = self.commands.send(Command::HostPolicy(json, reply)) => result.map_err(|_| error("runtimeExited"))?,
        }
        receipt.await.map_err(|_| error("runtimeExited"))?
    }
    pub fn cleanup_confirmed(&self) -> bool { self.cleanup.confirmed.load(Ordering::Acquire) }
    pub fn status(&self) -> OwnedStatus { self.status.borrow().clone() }
    pub fn route_stamp(&self) -> (u64, u64) { self.plane.stamp() }
    pub fn listener_status(&self) -> ListenerStatus {
        let gate = self.plane.gate.lock();
        let mut status = self.listeners.lock().clone();
        status.core_epoch = gate.core_epoch.to_string();
        if !gate.closed {
            let actual = self.probes.policy_under_plane_gate();
            status.unified_delay = actual.unified_delay; status.tcp_concurrent = actual.tcp_concurrent;
            status.find_process_mode = self.processes.mode_under_plane_gate();
            if let Some(statistics) = self.statistics.lock().as_ref() { if let Ok(only) = statistics.value_under_plane_gate(gate.core_epoch) { status.only_statistics_proxy = only; } }
        }
        status
    }
    pub(crate) fn failure(&self) -> Option<crate::runtime::Failure> { self.failure.lock().clone() }
    /// Native owned diagnostic/replay only. No public log or serialized source error.
    pub(crate) fn original_failure(&self) -> Option<Arc<io::Error>> { self.original_failure.lock().clone() }
    pub(crate) fn joining_startup_diagnostic(&self) -> bool { self.startup_diagnostic.load(Ordering::Acquire) }
    pub fn subscribe(&self) -> watch::Receiver<OwnedStatus> { self.status.subscribe() }
    pub async fn ready(&self) -> io::Result<OwnedStatus> {
        let mut changed = self.subscribe();
        loop {
            let status = changed.borrow_and_update().clone();
            match status.state {
                "Running" => return Ok(status),
                "Failed" | "Exited" => return Err(self.failure().map(io::Error::other).unwrap_or_else(|| error("runtimeNotReady"))),
                _ => {},
            }
            changed.changed().await.map_err(|_| error("runtimeExited"))?;
        }
    }
    pub(crate) fn cancel(&self) {
        self.plane.cancel();
        if let Some(scope) = self.scope.lock().as_ref() { scope.cancel(); }
    }
    pub(crate) async fn wait(&self) -> io::Result<OwnedStatus> {
        let mut slot = self.task.lock().await;
        if let Some(task) = slot.as_mut() {
            let result = task.await; slot.take(); result.map_err(|_| error("runtimeOwnerPanicked"))?;
        }
        Ok(self.status())
    }
    pub async fn park(&self) -> io::Result<ListenerStatus> {
        self.admit_listener_intent()?;
        let (reply, receipt) = oneshot::channel();
        tokio::select! { biased;
            _ = self.cancel.cancelled() => return Err(error("runtimeExited")),
            sent = self.commands.send(Command::Park(reply)) => sent.map_err(|_| error("runtimeExited"))?,
        }
        receipt.await.map_err(|_| error("runtimeExited"))??;
        Ok(self.listener_status())
    }
    pub async fn resume(&self, fd: Option<OwnedFd>) -> io::Result<ListenerStatus> {
        if (self.status().runtime_mode == "tun") != fd.is_some() { return Err(error("resumeFdModeMismatch")); }
        self.admit_listener_intent()?;
        let (reply, receipt) = oneshot::channel();
        tokio::select! { biased;
            _ = self.cancel.cancelled() => return Err(error("runtimeExited")),
            sent = self.commands.send(Command::Resume(fd, reply)) => sent.map_err(|_| error("runtimeExited"))?,
        }
        receipt.await.map_err(|_| error("runtimeExited"))??;
        Ok(self.listener_status())
    }
    fn admit_listener_intent(&self) -> io::Result<()> {
        let _fence = self.network_fence.lock();
        if self.cancel.is_cancelled() { return Err(error("runtimeExited")); }
        self.listener_intents.fetch_update(Ordering::AcqRel, Ordering::Acquire, |value| value.checked_add(1))
            .map_err(|_| error("listenerIntentExhausted"))?;
        Ok(())
    }
    fn publish_inactive(&self) {
        { let mut state = self.network_state.lock(); state.active_ports.clear(); state.applying = false; }
        let mut listeners = self.listeners.lock(); listeners.listening = false; listeners.tun_ready = false;
        listeners.user_listeners_ready = false; listeners.active_ports.clear();
        self.status.send_modify(|status| { status.listening = false; status.tun_ready = false; status.user_listeners_ready = false; });
    }

    async fn serve(self: &Arc<Self>, json: String, plan: Arc<RuntimePlan>, fd: Option<OwnedFd>, network: NetworkContext,
        scope: Arc<OwnedLoadScope>, _generation: u64, register: RegisterControl,
        mut commands: mpsc::Receiver<Command>, core_slot: &mut Option<RunningCore>,
        startup_api: &mut Option<Arc<CoreApi>>) -> io::Result<()> {
        self.safe_startup.lock().advance(crate::startup_diagnostic::Stage::ManagedConfig);
        let engine = managed_yaml(&plan)?;
        self.safe_startup.lock().advance(crate::startup_diagnostic::Stage::ConfigLoad);
        let config_work = Box::pin(meow_config::load_config_from_str_owned(&engine, &scope));
        let loading = scope.run(network.serve_scope(config_work));
        let config = tokio::select! { biased;
            _ = self.cancel.cancelled() => return Ok(()),
            result = loading => result.map_err(|cause| {
                let root = serde_yaml::from_str::<serde_yaml::Value>(&engine).ok();
                let provider_config = root.as_ref().is_some_and(|root|root.get("proxy-providers").is_some() || root.get("rule-providers").is_some());
                let general_group = root.as_ref().and_then(|root|root.get("proxy-groups")).and_then(serde_yaml::Value::as_sequence)
                    .is_some_and(|groups|groups.iter().any(|group|matches!(group.get("type").and_then(serde_yaml::Value::as_str),Some("relay"|"load-balance"))));
                let context = if provider_config {
                    crate::runtime::Failure { code:"providerConfigRejected",field:Some("engineYaml".into()),reason:Some(format!("{cause:#}")) }
                } else if root.as_ref().and_then(|root|root.get("proxies")).and_then(serde_yaml::Value::as_sequence).is_some_and(|nodes|nodes.iter().any(|node|node.get("dialer-proxy").is_some())) {
                    crate::runtime::Failure { code:"managedDialerProxyGraphRejected",field:Some("proxies.dialer-proxy".into()),reason:Some(format!("{cause:#}")) }
                } else if general_group {
                    crate::runtime::Failure { code:"managedConfigRejected",field:Some("engineYaml".into()),reason:Some(format!("{cause:#}")) }
                } else {
                    crate::runtime::Failure { code:"configLoadFailed",field:Some("engineYaml".into()),reason:Some(format!("{cause:#}")) }
                };
                crate::runtime::failure_with_source(context, cause)
            })?,
        };
        if self.cancel.is_cancelled() { return Ok(()); }
        let mut specs = config.listeners.named.clone();
        for spec in &specs { if !matches!(spec.spec, ListenerSpec::Mixed | ListenerSpec::Http | ListenerSpec::Socks5) { return Err(error("managedListenerNotIntegrated")); } }
        let mixed = specs.iter().find(|spec| matches!(spec.spec, ListenerSpec::Mixed)).ok_or_else(|| error("mixedListenerRequired"))?;
        let mixed_address = listener_address(mixed)?;
        let tunnel = Tunnel::new_with_slot(config.dns.resolver_slot.clone());
        tunnel.set_dns_outbound_cell(Arc::clone(&config.provider_dns_cell));
        tunnel.set_selection_backing(Arc::clone(&config.selection));
        tunnel.set_tcp_idle_timeout(config.general.tcp_idle_timeout);
        tunnel.set_process_lookup_mode(config.general.find_process_mode);
        let capture = Arc::new(TunnelCapture { tunnel: tunnel.clone() });
        self.tunnel_capture.set(Arc::downgrade(&capture)).map_err(|_| error("tunnelCaptureAlreadySet"))?;
        let resolver_slot = tunnel.resolver_slot();
        let initial_resolver = Arc::clone(&resolver_slot.read().resolver);
        let initial_pair = crate::network_context::ResolverPair { main: initial_resolver, proxy: config.dns.proxy_resolver.clone() };
        self.safe_startup.lock().advance(crate::startup_diagnostic::Stage::DnsSetup);
        let (initial_pair,initial_dns_scope)=crate::geo_reload::rehome_initial_dns(initial_pair,network.captured()).await?;
        crate::network_policy::bind_resolver_observations(&tunnel, &initial_pair)?;
        tunnel.set_resolver(initial_pair.main.clone(), config.dns.enabled);
        let retired_initial = self.network_slot.replace(&network.captured().with_resolver_pair(initial_pair));
        drop(retired_initial);
        let dns_inputs=Arc::new(parking_lot::RwLock::new(Arc::new(meow_config::GeoReloadInputs::new(config.raw.clone(),config.proxies.clone(),config.dialer_registry.clone(),config.rule_providers.clone(),None,None))));
        let factory_inputs=dns_inputs.clone();
        let factory:crate::network_policy::DnsFactory=Arc::new(move|context,prior|crate::geo_reload::dns_build(factory_inputs.read().clone(),context,prior));
        let network_policy = crate::network_policy::NetworkPolicyOwner::new(self.plane.clone(),tunnel.clone(),self.network_slot.clone(),network.captured(),factory,config.general.ipv6,self.cancel.clone(),0).map_err(error)?;
        network_policy.adopt_initial_dns_scope(initial_dns_scope).map_err(error)?;
        network_policy.bind_process_policy(self.processes.clone());
        *self.network_policy.lock() = Some(network_policy.clone());
        self.safe_startup.lock().advance(crate::startup_diagnostic::Stage::ControlSetup);
        let only = crate::statistics_policies::StatisticsPolicies::from_host(&plan.host_policy_yaml)?;
        let statistics = crate::statistics_policies::StatisticsPolicies::new(tunnel.statistics().clone(),_generation,only,self.plane.clone(),self.cancel.clone())?;
        *self.statistics.lock() = Some(statistics);
        tunnel.set_dialer_registry(config.provider_dialer_registry.clone());
        tunnel.set_mode(config.general.mode); tunnel.set_connection_notes(config.general.connection_notes);
        let listener = TcpListener::bind(plan.private_control.address).await.map_err(|_| error("privateApiBindFailed"))?;
        let address = listener.local_addr()?;
        let api = Arc::new(CoreApi::assemble_with_plane(&config, tunnel.clone(), mixed_address,
            &plan.private_control.secret, None, crate::network_api::router(Arc::downgrade(self)), self.plane.clone()).map_err(|_| error("apiAssemblyFailed"))?);
        *startup_api = Some(api.clone());
        #[cfg(test)]
        {
            let probe = self.control_setup_probe.lock().take();
            if let Some(probe) = probe { probe(self, &api)?; }
        }
        let geo=crate::geo_reload::Transactions::new(api.clone(),network.clone(),network_policy,&plan,dns_inputs,self.cancel.clone(),config.dns.enabled)?;
        *self.geo.lock()=Some(geo);
        let user = crate::user_controller::Owner::new(api.clone(),address,Arc::new(network.clone()))?;
        let mut user_failure = user.subscribe_failure();
        *self.user_controller.lock() = Some(user.clone());
        if !register(api.control.clone(), tunnel.clone()) { api.cancel(); api.join().await; return Ok(()); }
        let api_cancel = self.cancel.child_token();
        let (fault, mut faults) = mpsc::channel(8);
        *core_slot = Some(RunningCore { tunnel: tunnel.clone(), api: api.clone(), private_task: None,
            private_cancel: api_cancel.clone(), active: None, fault: fault.clone(), dns_enabled: config.dns.enabled, group_events: None, health: Vec::new(), _capture: capture });
        api.install_log_sink().map_err(|_| error("logSinkFailed"))?;
        // Standard also forbids implicit loopback exemptions for explicit credentials.
        let mut auth = Arc::new(meow_common::AuthConfig::new(config.auth.credentials.clone(), Vec::new()));
        self.network_state.lock().settings = Some(crate::network_api::initial(
            &specs, config.general.allow_lan, &config.general.bind_address, &auth));
        let health_specs = meow_config::extract_health_check_specs_with_default(
            config.raw.proxy_groups.as_deref().unwrap_or(&[]), config.general.health_check_lazy);
        tunnel.update_routing(config.proxies, config.rules, config.sub_rules, config.dialer_registry);
        self.safe_startup.lock().advance(crate::startup_diagnostic::Stage::GraphActivation);
        let group_events = api.control.activate_groups(&scope).map_err(group_activation_error)?;
        core_slot.as_mut().expect("installed core").group_events = Some(group_events);
        for health in meow_tunnel::health_check::owned_health_check_loops(tunnel.weak_inner(), health_specs) {
            let probe = self.probes.scope();
            let health_fault = fault.clone(); let health_cancel = self.cancel.clone();
            let work = async move {
                let result = AssertUnwindSafe(probe.run_owned(health)).catch_unwind().await;
                if !health_cancel.is_cancelled() || result.is_err() { let _ = health_fault.try_send("healthOwnerExited"); }
            };
            let task = scope.spawn_owned(work).map_err(|_| error("healthOwnerAdmissionFailed"))?;
            core_slot.as_mut().expect("installed core").health.push(task);
        }
        api.activate_providers().map_err(|_| error("providerActivationFailed"))?;
        for policy in provider_health::Policy::parse(&engine)? {
            let control=api.control.clone();let plane=self.plane.clone();let owner=scope.clone();
            let probe=self.probes.scope();let health_fault=fault.clone();let health_cancel=self.cancel.clone();
            let work=async move {
                let result=AssertUnwindSafe(probe.run_owned(provider_health::run(control,plane,policy,owner))).catch_unwind().await;
                if !health_cancel.is_cancelled() || result.is_err(){let _=health_fault.try_send("providerHealthOwnerExited");}
            };
            let task=scope.spawn_owned(work).map_err(|_|error("providerHealthAdmissionFailed"))?;
            core_slot.as_mut().expect("installed core").health.push(task);
        }
        let serving = api.clone(); let stop = api_cancel.clone();
        let private_fault = fault.clone();
        let context = network.clone();
        let private_router = crate::network_context::scope_router(crate::probe_policy::scope_router(serving.private_router(), &self.probes), &network);
        let private_task = tokio::spawn(async move {
            let result = AssertUnwindSafe(context.serve_scope(serve_private(listener, private_router, stop.clone(), context.clone()))).catch_unwind().await
                .unwrap_or(Err(crate::api::ApiError("privateApiPanicked")));
            if !stop.is_cancelled() { let _ = private_fault.try_send("privateApiOwnerExited"); }
            result
        });
        core_slot.as_mut().expect("installed core").private_task = Some(private_task);
        self.safe_startup.lock().advance(crate::startup_diagnostic::Stage::UserActivation);
        let startup_user = crate::host_policies::startup_user(&plan.host_policy_yaml)?;
        if startup_user.enabled { user.configure(self.route_stamp().0,true,&startup_user.secret).await?; }
        self.status.send_modify(|status| { status.api_address = Some(address); status.core_ready = true; });
        if !plan.initially_parked && self.listener_intents.load(Ordering::Acquire) == 0 {
            self.activate(core_slot.as_mut().expect("installed core"), &json, &plan, fd, &network, &specs, &auth).await?;
        } else { drop(fd); }
        {
            let admission = self.plane.gate.lock();
            if !admission.closed && !self.cancel.is_cancelled() {
                let resolver = self.network_slot.current_core_resolver()
                    .ok_or_else(|| error("activeDnsResolverMissing"))?;
                resolver.activate_fake_ip_persistence();
                self.safe_startup.lock().running();
                self.status.send_modify(|status| status.state = "Running");
            }
        }
        loop { tokio::select! { biased;
            _ = self.cancel.cancelled() => { if let Some(cause) = user.failure() { return Err(error(cause)); } if let Some(cause) = self.network_policy()?.failure() { return Err(error(cause)); } return Ok(()); },
            changed = user_failure.changed() => { if changed.is_err() { return Err(error("userControllerFailureChannelClosed")); } if let Some(cause) = user.failure() { return Err(error(cause)); } },
            fault = faults.recv() => return Err(error(fault.unwrap_or("listenerOwnerExited"))),
            command = commands.recv() => match command {
                Some(Command::Network(request, cancelled, intent, connection, reply)) => {
                    let result = self.apply_network(core_slot.as_mut().expect("installed core"),
                        request, cancelled, intent, &mut specs, &mut auth).await;
                    let fatal = result.as_ref().err().filter(|cause| cause.fatal).map(|cause| cause.code);
                    let _ = reply.send(result);
                    if let Some(cause) = fatal {
                        // Finish the response before cancelling/joining its own HTTP scope.
                        if let Some(connection) = connection { tokio::select! { biased;
                            _ = self.cancel.cancelled() => {},
                            completed = tokio::time::timeout(Duration::from_secs(5),connection.wait()) => {
                                if completed.is_err() { tracing::warn!(code=cause,"networkFailureResponseCompletionUnconfirmed"); }
                            },
                        } }
                        return Err(error(cause));
                    }
                },
                Some(Command::GeoPrepare(request,cancelled,reply))=>{
                    let result=match self.geo_transactions(){Ok(geo)=>geo.prepare(request,cancelled).await,Err(cause)=>Err(cause)};let _=reply.send(result);
                },
                Some(Command::GeoCommit(request,cancelled,reply))=>{
                    let result=match self.geo_transactions(){Ok(geo)=>geo.commit(request,cancelled,&self.network_fence).await,Err(cause)=>Err(cause)};let _=reply.send(result);
                },
                Some(Command::GeoAbort(token,reply))=>{
                    let result=match self.geo_transactions(){Ok(geo)=>geo.abort(&token).await,Err(cause)=>Err(cause)};let _=reply.send(result);
                },
                Some(Command::HostPolicy(json, reply)) => {
                    let result=match crate::geo_reload::parse_renew(&json) {
                        Ok(Some((request_id,request)))=>match self.geo_transactions(){Ok(geo)=>geo.renew(request,||reply.is_closed()).await.and_then(|value|
                            serde_json::to_string(&serde_json::json!({"requestId":request_id,"coreEpoch":self.route_stamp().0.to_string(),"operation":"renewGeoBinding","value":value})).map_err(io::Error::other)),Err(cause)=>Err(cause)},
                        Ok(None)=>crate::host_policies::execute(self,&json).await,
                        Err(cause)=>Err(cause),
                    };
                    let _ = reply.send(result);
                },
                Some(Command::Park(reply)) => {
                    let core = core_slot.as_mut().expect("installed core");
                    core.tunnel.close_all_udp_sessions();
                    if let Some(mut active) = core.active.take() { self.cleanup.park(&mut active).await?; }
                    self.publish_inactive();
                    if self.transports.panicked() { return Err(error("transportTaskPanicked")); }
                    let _ = reply.send(Ok(()));
                },
                Some(Command::Resume(fd, reply)) => {
                    let core = core_slot.as_mut().expect("installed core");
                    if core.active.is_some() { let _ = reply.send(Err(error("alreadyListening"))); continue; }
                    let result = self.activate(core, &json, &plan, fd, &network, &specs, &auth).await;
                    let failed = result.is_err(); let _ = reply.send(result);
                    if failed { return Err(error("listenerResumeFailed")); }
                },
                None => return Ok(()),
            },
        } }
    }

    pub(crate) fn geo_transactions(&self)->io::Result<Arc<crate::geo_reload::Transactions>>{self.geo.lock().clone().ok_or_else(||error("geo.runtimeNotReady"))}
    pub(crate) fn geo_status(&self,token:&crate::geo_reload::Token)->io::Result<crate::geo_reload::Status>{self.geo_transactions()?.status(token)}
    pub(crate) async fn geo_prepare(&self,request:crate::geo_reload::Prepare)->io::Result<crate::geo_reload::Status>{
        let geo=self.geo_transactions()?;request.validate()?;
        let lease=crate::network_api::Lease::new(self.network_fence.clone());let(reply,receipt)=oneshot::channel();
        // Reserve before mutating the ledger: cancellation while this existing
        // queue is full cannot leave a preparing token with no owner command.
        let permit=tokio::select!{biased;_=self.cancel.cancelled()=>return Err(error("geo.cancelled")),permit=self.commands.reserve()=>permit.map_err(|_|error("geo.runtimeExited"))?,};
        if !geo.admit(&request)?{return geo.status(&request.token());}
        permit.send(Command::GeoPrepare(request,lease.cancel.clone(),reply));
        tokio::select!{biased;_=self.cancel.cancelled()=>Err(error("geo.cancelled")),value=receipt=>value.map_err(|_|error("geo.runtimeExited"))?,}
    }
    pub(crate) async fn geo_commit(&self,request:crate::geo_reload::Commit)->io::Result<crate::geo_reload::Status>{
        request.token.validate()?;let lease=crate::network_api::Lease::new(self.network_fence.clone());let(reply,receipt)=oneshot::channel();
        tokio::select!{biased;_=self.cancel.cancelled()=>return Err(error("geo.cancelled")),sent=self.commands.send(Command::GeoCommit(request,lease.cancel.clone(),reply))=>sent.map_err(|_|error("geo.runtimeExited"))?,}
        tokio::select!{biased;_=self.cancel.cancelled()=>Err(error("geo.cancelled")),value=receipt=>value.map_err(|_|error("geo.runtimeExited"))?,}
    }
    pub(crate) async fn geo_abort(&self,token:crate::geo_reload::Token)->io::Result<crate::geo_reload::Status>{
        self.geo_transactions()?.request_abort(&token)?;let(reply,receipt)=oneshot::channel();
        tokio::select!{biased;_=self.cancel.cancelled()=>return Err(error("geo.cancelled")),sent=self.commands.send(Command::GeoAbort(token,reply))=>sent.map_err(|_|error("geo.runtimeExited"))?,}
        receipt.await.map_err(|_|error("geo.runtimeExited"))?
    }

    pub(crate) fn network_snapshot(&self) -> Result<crate::network_api::Snapshot, crate::network_api::Failure> {
        use crate::network_api::{Failure, Snapshot};
        let gate = self.plane.gate.lock();
        if gate.closed || self.cancel.is_cancelled() { return Err(Failure::exited()); }
        let state = self.network_state.lock();
        if state.applying { return Err(Failure::conflict("networkApplying")); }
        let settings = state.settings.clone().ok_or_else(|| Failure::conflict("runtimeNotReady"))?;
        Ok(Snapshot { core_epoch: gate.core_epoch.to_string(), network: settings, active_ports: state.active_ports.clone() })
    }
    pub(crate) async fn network_command(&self, request: crate::network_api::Apply)
        -> Result<crate::network_api::Receipt, crate::network_api::Failure> {
        use crate::network_api::{Failure, Lease};
        request.expected()?; request.network.validate()?;
        let lease = Lease::new(self.network_fence.clone());
        let intent = self.listener_intents.load(Ordering::Acquire);
        let (reply, receipt) = oneshot::channel();
        tokio::select! { biased;
            _ = self.cancel.cancelled() => return Err(Failure::exited()),
            sent = self.commands.send(Command::Network(request, lease.cancel.clone(), intent, crate::network_api::connection_exit(), reply)) => sent.map_err(|_| Failure::exited())?,
        }
        tokio::select! { biased;
            _ = self.cancel.cancelled() => Err(Failure::exited()),
            result = receipt => result.map_err(|_| Failure::exited())?,
        }
    }
    async fn apply_network(&self, core: &mut RunningCore, request: crate::network_api::Apply,
        cancelled: CancellationToken, intent: u64, specs: &mut Vec<NamedListener>, auth: &mut Arc<meow_common::AuthConfig>)
        -> Result<crate::network_api::Receipt, crate::network_api::Failure> {
        use crate::network_api::{Failure, Receipt};
        let expected = request.expected()?;
        request.network.validate()?;
        let next_specs = request.network.listeners(specs);
        let readback = request.network.readback();
        let reuse = {
            let gate = self.plane.gate.lock();
            if gate.closed || self.cancel.is_cancelled() || cancelled.is_cancelled() { return Err(Failure::exited()); }
            if gate.core_epoch != expected { return Err(Failure::conflict("staleCoreEpoch")); }
            if expected == u64::MAX { return Err(Failure::conflict("coreEpochExhausted")); }
            if intent != self.listener_intents.load(Ordering::Acquire) { return Err(Failure::conflict("listenerIntentSuperseded")); }
            let active = core.active.as_ref().ok_or_else(|| Failure::conflict("listenersParked"))?;
            let private = self.status().api_address.ok_or_else(Failure::exited)?.port();
            if [request.network.mixed_port, request.network.port, request.network.socks_port].iter()
                .any(|port| *port != 0 && (*port == private || active.background_ports.contains(port))) { return Err(Failure::invalid()); }
            let mut state = self.network_state.lock();
            let same = state.settings.as_ref() == Some(&readback)
                && active.users.as_ref().is_some_and(|users| !users.cancel.is_cancelled())
                && specs.len() == next_specs.len() && specs.iter().zip(&next_specs).all(|(old,new)|
                    old.name == new.name && old.spec == new.spec && old.port == new.port
                    && old.listen == new.listen && old.max_connections == new.max_connections)
                && core.api.state.raw_config.read().authentication.as_deref().unwrap_or(&[]) == request.network.authentication.as_slice();
            if !same { state.applying = true; }
            same
        };
        if reuse {
            let _fence = self.network_fence.lock();
            if self.transports.panicked() { return Err(Failure::fatal("transportTaskPanicked")); }
            if self.cancel.is_cancelled() || cancelled.is_cancelled() { return Err(Failure::exited()); }
            if intent != self.listener_intents.load(Ordering::Acquire) { return Err(Failure::conflict("listenerIntentSuperseded")); }
            let committed = self.plane.commit_policy(expected, true, || ())
                .map_err(|_| Failure::conflict("staleCoreEpoch"))?;
            return Ok(Receipt { request_id: request.request_id, core_epoch: committed.0.0.to_string() });
        }
        let active = core.active.as_mut().expect("admitted active listeners");
        if let Some(users) = active.users.as_mut() {
            if users.close().await.is_err() {
                self.cleanup.uncertain.store(true, Ordering::Release);
                return Err(Failure::fatal("userListenerJoinFailed"));
            }
        }
        active.users.take();
        #[cfg(test)] self.network_apply_boundary(NetworkApplyBoundary::Joined,None).await;
        self.check_network_rebind(expected, &cancelled, intent)?;
        let next_auth = request.network.auth();
        #[cfg(test)] self.network_bind_attempts.fetch_add(1,Ordering::AcqRel);
        let bound = bind_users(&next_specs).await.map_err(|_| Failure::fatal("userListenerBindFailed"))?;
        let network = active.network.as_ref().ok_or_else(|| Failure::fatal("activeNetworkMissing"))?;
        active.users = Some(UserListeners::pending(bound, network, &self.transport_scope,
            &active.transports, &core.tunnel, &next_auth, &core.fault).map_err(|_| Failure::fatal("userListenerStartFailed"))?);
        #[cfg(test)] self.network_apply_boundary(NetworkApplyBoundary::Bound,
            Some(active.users.as_ref().expect("registered pending owner").activation.clone())).await;
        let ports = active.users.as_ref().expect("registered user owner").ports.clone();
        let mut all = active.background_ports.clone(); all.extend_from_slice(&ports); all.sort_unstable(); all.dedup();
        let _fence = self.network_fence.lock();
        if self.transports.panicked() { return Err(Failure::fatal("transportTaskPanicked")); }
        if cancelled.is_cancelled() || self.cancel.is_cancelled()
            || intent != self.listener_intents.load(Ordering::Acquire) {
            return Err(Failure::fatal("networkApplyCancelled"));
        }
        let ((epoch,_),retired) = self.plane.commit_policy(expected, true, || {
            let retired_raw = {
                let mut raw = core.api.state.raw_config.write();
                raw.mixed_port = Some(request.network.mixed_port); raw.port = Some(request.network.port);
                raw.socks_port = Some(request.network.socks_port); raw.allow_lan = Some(request.network.allow_lan);
                (raw.bind_address.replace(request.network.bind_address),
                    raw.authentication.replace(request.network.authentication),
                    raw.skip_auth_prefixes.replace(Vec::new()),raw.listeners.take())
            };
            let mut state = self.network_state.lock();
            let retired_state = (state.settings.replace(readback),std::mem::replace(&mut state.active_ports,ports));
            let retired_ports = std::mem::replace(&mut self.listeners.lock().active_ports,all);
            (retired_raw,retired_state,retired_ports,std::mem::replace(specs,next_specs),std::mem::replace(auth,next_auth))
        }).map_err(|_| Failure::fatal("networkCommitInvalidated"))?;
        {
            let gate = self.plane.gate.lock();
            if gate.closed || self.cancel.is_cancelled() || cancelled.is_cancelled()
                || intent != self.listener_intents.load(Ordering::Acquire) || gate.core_epoch != epoch {
                return Err(Failure::fatal("networkActivationInvalidated"));
            }
            active.users.as_ref().expect("committed pending owner").activation.commit();
            self.network_state.lock().applying = false;
        }
        active.users.as_ref().expect("activated user owner").activation.wake();
        drop(_fence);drop(retired);
        Ok(Receipt { request_id: request.request_id, core_epoch: epoch.to_string() })
    }

    fn check_network_rebind(&self, expected: u64, cancelled: &CancellationToken, intent: u64)
        -> Result<(), crate::network_api::Failure> {
        use crate::network_api::Failure;
        let _fence = self.network_fence.lock(); let gate = self.plane.gate.lock();
        if gate.closed || self.cancel.is_cancelled() || cancelled.is_cancelled() { return Err(Failure::fatal("networkApplyCancelled")); }
        if intent != self.listener_intents.load(Ordering::Acquire) { return Err(Failure::fatal("networkIntentSuperseded")); }
        if gate.core_epoch != expected { return Err(Failure::fatal("networkCommitInvalidated")); }
        if self.transports.panicked() { return Err(Failure::fatal("transportTaskPanicked")); }
        Ok(())
    }
    #[cfg(test)]
    async fn network_apply_boundary(&self, boundary: NetworkApplyBoundary, activation: Option<Arc<UserActivation>>) {
        let barrier = {
            let mut slot = self.network_apply_barrier.lock();
            if slot.as_ref().is_some_and(|barrier| barrier.boundary == boundary) { slot.take() } else { None }
        };
        if let Some(barrier) = barrier { let _ = barrier.reached.send(activation); let _ = barrier.release.await; }
    }

    async fn activate(&self, core: &mut RunningCore, json: &str, plan: &RuntimePlan, fd: Option<OwnedFd>,
        network: &NetworkContext, specs: &[NamedListener], auth: &Arc<meow_common::AuthConfig>) -> io::Result<()> {
        let bound = bind_users(specs).await?;
        let mut ports: Vec<u16> = bound.iter().map(|(socket, _)| socket.local_addr().map(|address| address.port())).collect::<io::Result<_>>()?;
        let mut user_ports = ports.clone(); user_ports.sort_unstable();
        let mut background_ports = Vec::new();
        let dns_address = if core.dns_enabled { dns_listen(plan)? } else { None };
        let dns = match dns_address {
            Some(address) => { let tcp = TcpListener::bind(address).await.map_err(|_| error("dnsTcpBindFailed"))?;
                let udp = UdpSocket::bind(tcp.local_addr()?).await.map_err(|_| error("dnsUdpBindFailed"))?;
                let port = tcp.local_addr()?.port(); ports.push(port); background_ports.push(port); Some((tcp, udp)) },
            None => None,
        };
        let transports = self.transports.child();
        let network = network.child().with_transport(transports.clone(), self.transport_scope.clone());
        let stop = network.cancellation();
        core.active = Some(ActiveListeners { cancel: stop.clone(), tasks: JoinSet::new(), driver: None,
            users: None, network: Some(network.clone()), background_ports, transports });
        let active = core.active.as_mut().expect("registered listeners");
        if plan.runtime_mode == RuntimeMode::Tun {
            let fd = fd.ok_or_else(|| error("attachedTunFdRequired"))?;
            let (driver_json, driver_network) = attachment_plan(json, &network)?;
            let tunnel = core.tunnel.clone(); let processes = self.processes.clone(); let handler_network = network.clone();
            let driver = TunDriver::start(&driver_json, fd.as_fd(), driver_network, stop.clone(), move |_, _| async move {
                TunnelPackets::with_context(tunnel, Duration::from_secs(60), processes, handler_network).map(|handler| handler as Arc<dyn crate::tun_driver::PacketHandler>)
            })?;
            active.driver = Some(driver.clone());
            driver.await_ready().await?;
            let fault = core.fault.clone(); let cancel = stop.clone();
            active.tasks.spawn(async move {
                let result = driver.exited().await;
                if !cancel.is_cancelled() || result.is_err() { let _ = fault.try_send("tunDriverExited"); }
            });
        } else if fd.is_some() { return Err(error("proxyFdForbidden")); }
        active.users = Some(UserListeners::start(bound, &network, &self.transport_scope, &active.transports, &core.tunnel, auth, &core.fault)?);
        if let Some((tcp, udp)) = dns {
            let tunnel = core.tunnel.clone(); let cancel = stop.clone(); let context = network.clone(); let fault = core.fault.clone();
            active.tasks.spawn(async move {
                let result = AssertUnwindSafe(context.serve_scope(serve_dns(tcp, udp, tunnel, cancel.clone(), context.clone()))).catch_unwind().await;
                if !cancel.is_cancelled() || result.is_err() { let _ = fault.try_send("dnsListenerOwnerExited"); }
            });
        }
        ports.sort_unstable(); ports.dedup();
        if self.cancel.is_cancelled() { return Err(error("cancelled")); }
        self.network_state.lock().active_ports = user_ports;
        let tun = plan.runtime_mode == RuntimeMode::Tun;
        { let mut listeners = self.listeners.lock(); listeners.listening = true; listeners.tun_ready = tun;
            listeners.user_listeners_ready = true; listeners.active_ports = ports; }
        self.status.send_modify(|status| { status.listening = true; status.tun_ready = tun; status.user_listeners_ready = true; });
        Ok(())
    }
}

struct RunningCore { tunnel: Tunnel, api: Arc<CoreApi>, private_task: Option<JoinHandle<Result<(), crate::api::ApiError>>>, private_cancel: CancellationToken, active: Option<ActiveListeners>, fault: mpsc::Sender<&'static str>, dns_enabled: bool, group_events: Option<JoinHandle<()>>, health: Vec<JoinHandle<()>>, _capture: Arc<TunnelCapture> }
impl RunningCore {
    async fn close(&mut self) -> io::Result<()> {
        self.tunnel.statistics().observation_feed().stop();
        self.api.cancel(); self.private_cancel.cancel();
        let active_result = match self.active.take() { Some(mut active) => active.close().await, None => Ok(()) };
        self.tunnel.statistics().close_all_connections(); self.tunnel.close_all_udp_sessions();
        let private_result = match self.private_task.as_mut() { Some(task) => task.await.map_err(|_| error("privateApiOwnerPanicked")).and_then(|result| result.map_err(|_| error("privateApiOwnerFailed"))), None => Ok(()) };
        self.private_task.take();
        self.api.join().await;
        let mut task_result = Ok(());
        while let Some(task) = self.health.last_mut() {
            if task.await.is_err_and(|joined| !joined.is_cancelled()) { task_result = Err(error("healthOwnerPanicked")); }
            self.health.pop();
        }
        if let Some(task) = self.group_events.as_mut() {
            if task.await.is_err_and(|joined| !joined.is_cancelled()) { task_result = Err(error("groupEventOwnerPanicked")); }
        }
        self.group_events.take();
        join_cleanup_results([("activeListeners",active_result),("privateApi",private_result),("tasks",task_result)])
    }
}
struct ActiveListeners {
    cancel: CancellationToken, tasks: JoinSet<()>, driver: Option<Arc<TunDriver>>,
    users: Option<UserListeners>, network: Option<NetworkContext>, background_ports: Vec<u16>,
    transports: Arc<crate::transport_tasks::TransportTasks>,
}
struct UserListeners {
    cancel: CancellationToken, tasks: JoinSet<()>, ingress: Arc<meow_listener::owned_ingress::OwnedIngress>,
    transports: Arc<crate::transport_tasks::TransportTasks>, ports: Vec<u16>,
    activation: Arc<UserActivation>,
}
#[derive(Default)]
struct UserActivation { committed: AtomicBool, changed: Notify }
impl UserActivation {
    fn commit(&self) { self.committed.store(true,Ordering::Release); }
    fn wake(&self) { self.changed.notify_waiters(); }
    fn is_committed(&self) -> bool { self.committed.load(Ordering::Acquire) }
    async fn wait(&self, cancel: &CancellationToken) -> bool {
        loop {
            let changed=self.changed.notified();tokio::pin!(changed);changed.as_mut().enable();
            if self.is_committed() { return !cancel.is_cancelled(); }
            tokio::select! { biased; _ = cancel.cancelled() => return false, _ = changed => {} }
        }
    }
}
async fn bind_users(specs: &[NamedListener]) -> io::Result<Vec<(TcpListener, NamedListener)>> {
    let mut bound = Vec::new();
    for spec in specs {
        let socket = TcpListener::bind(listener_address(spec)?).await.map_err(|_| error("userListenerBindFailed"))?;
        bound.push((socket, spec.clone()));
    }
    Ok(bound)
}
impl UserListeners {
    fn start(bound: Vec<(TcpListener, NamedListener)>, network: &NetworkContext,
        scope: &crate::transport_tasks::ScopeSlot, parent: &Arc<crate::transport_tasks::TransportTasks>,
        tunnel: &Tunnel, auth: &Arc<meow_common::AuthConfig>, fault: &mpsc::Sender<&'static str>) -> io::Result<Self> {
        let owner = Self::pending(bound,network,scope,parent,tunnel,auth,fault)?;
        owner.activate(); Ok(owner)
    }
    fn activate(&self) { self.activation.commit(); self.activation.wake(); }
    fn pending(bound: Vec<(TcpListener, NamedListener)>, network: &NetworkContext,
        scope: &crate::transport_tasks::ScopeSlot, parent: &Arc<crate::transport_tasks::TransportTasks>,
        tunnel: &Tunnel, auth: &Arc<meow_common::AuthConfig>, fault: &mpsc::Sender<&'static str>) -> io::Result<Self> {
        let mut ports: Vec<u16> = bound.iter().map(|(socket, _)| socket.local_addr().map(|address| address.port())).collect::<io::Result<_>>()?;
        ports.sort_unstable();
        let transports = parent.child();
        let network = network.child().with_transport(transports.clone(), scope.clone());
        let cancel = network.cancellation();
        let mut owner = Self { cancel: cancel.clone(), tasks: JoinSet::new(),
            ingress: meow_listener::owned_ingress::OwnedIngress::new(), transports, ports, activation: Arc::new(UserActivation::default()) };
        for (socket, spec) in bound {
            let tunnel = tunnel.clone(); let auth = auth.clone(); let context = network.clone();
            let cancel = cancel.clone(); let ingress = owner.ingress.clone(); let fault = fault.clone();
            let activation = owner.activation.clone();
            owner.tasks.spawn(async move {
                // Pending sockets cannot enter ingress/transport scope before the committed activation.
                if !activation.wait(&cancel).await || cancel.is_cancelled() { return; }
                let result = AssertUnwindSafe(ingress.scope(context.serve_scope(serve_inbound(socket, spec,
                    tunnel, auth, cancel.clone(), context.clone())))).catch_unwind().await;
                if !cancel.is_cancelled() || result.is_err() { let _ = fault.try_send("userListenerOwnerExited"); }
            });
        }
        Ok(owner)
    }
    async fn close(&mut self) -> io::Result<()> {
        self.cancel.cancel();
        let mut tasks = Ok(());
        while let Some(joined) = self.tasks.join_next().await {
            if joined.is_err() { tasks = Err(error("userListenerOwnerPanicked")); }
        }
        // Parents must stop admitting ingress children before its gate closes.
        self.ingress.close().await;
        let transports = self.transports.close_joined().await.map(|_| ());
        join_cleanup_results([("userListeners", tasks), ("userTransports", transports)])
    }
}
impl ActiveListeners {
    async fn close(&mut self) -> io::Result<()> {
        self.cancel.cancel();
        let users = match self.users.as_mut() { Some(users) => users.close().await, None => Ok(()) };
        self.users.take();
        let driver = match self.driver.as_ref() { Some(driver) => driver.stop().await.map(|_| ()), None => Ok(()) };
        self.driver.take();
        while self.tasks.join_next().await.is_some() {}
        let transports = self.transports.close_joined().await.map(|_| ());
        join_cleanup_results([("userListeners",users),("tunDriver",driver),("transports",transports)])
    }
}
fn listener_address(spec: &NamedListener) -> io::Result<SocketAddr> {
    Ok(SocketAddr::new(spec.listen.parse().map_err(|_| error("listenerMustUseIpLiteral"))?, spec.port))
}
fn attachment_plan(json: &str, network: &NetworkContext) -> io::Result<(String,NetworkContext)> {
    let captured = network.captured();
    let dns = captured.captured_dns_plan().ok_or_else(|| error("physicalDnsPlanMissing"))?;
    let mut value: serde_json::Value = serde_json::from_str(json).map_err(|_| error("invalidPlan"))?;
    value["initiallyParked"] = false.into();
    value["physicalNetwork"] = serde_json::json!({"handle":captured.network_handle().map(|handle|handle.to_string()),"dns":dns.as_ref()});
    Ok((value.to_string(),captured))
}
fn dns_listen(plan: &RuntimePlan) -> io::Result<Option<SocketAddr>> {
    let value: serde_yaml::Value = serde_yaml::from_str(&plan.inbounds.config_yaml).map_err(|_| error("invalidInbounds"))?;
    match value.get("dns-listen") { None | Some(serde_yaml::Value::Null) => Ok(None), Some(serde_yaml::Value::String(value)) => value.parse().map(Some).map_err(|_| error("invalidDnsListen")), _ => Err(error("invalidDnsListen")) }
}
fn runtime_protocol_enabled(kind: &str) -> bool {
    match kind {
        "http" | "socks5" | "direct" => true,
        "ss" => cfg!(feature = "ss"), "trojan" => cfg!(feature = "trojan"),
        "vmess" => cfg!(feature = "vmess"), "vless" => cfg!(feature = "vless"),
        "snell" => cfg!(feature = "snell"), "hysteria2" => cfg!(feature = "hysteria2"),
        "tuic" => cfg!(feature = "tuic"),
        "anytls" => cfg!(feature = "anytls"), "trusttunnel" => cfg!(feature = "trusttunnel"),
        _ => false,
    }
}
fn provider_configuration_error(reason: String) -> io::Error {
    io::Error::other(crate::runtime::Failure {
        code: "providerConfigRejected", field: Some("engineYaml".to_owned()), reason: Some(reason),
    })
}
// Admit only provider fields actually consumed by the owned factory. Resource
// containment is still checked by captured ResourceRoots/ProviderRoots there.
fn validate_managed_providers(map: &serde_yaml::Mapping, plan: &RuntimePlan) -> io::Result<()> {
    for (field, proxy) in [("proxy-providers",true),("rule-providers",false)] {
        let Some(providers) = map.get(&serde_yaml::Value::String(field.into())) else { continue; };
        let providers = providers.as_mapping().ok_or_else(|| io::Error::other(format!("{field}: expected provider mapping")))?;
        for (name, value) in providers {
            let name = name.as_str().ok_or_else(|| io::Error::other(format!("{field}.name: expected string")))?;
            let prefix = format!("{field}.{name}");
            let definition = value.as_mapping().ok_or_else(|| io::Error::other(format!("{prefix}: expected provider mapping")))?;
            for key in definition.keys() {
                let key = key.as_str().ok_or_else(|| io::Error::other(format!("{prefix}: expected string field")))?;
                let known = if proxy { matches!(key,"type"|"url"|"path"|"interval"|"filter"|"exclude-filter"|"exclude-type"|"health-check"|"header"|"allow-external-plugin"|"proxy"|"dialer-proxy"|"override"|"payload") }
                    else { matches!(key,"type"|"behavior"|"format"|"url"|"path"|"interval"|"proxy"|"header"|"payload") };
                if !known { return Err(io::Error::other(format!("{prefix}.{key}: no consumed provider field"))); }
            }
            let kind = value.get("type").and_then(serde_yaml::Value::as_str).ok_or_else(|| io::Error::other(format!("{prefix}.type: required provider type")))?;
            if !matches!(kind, "http" | "file" | "inline") { return Err(io::Error::other(format!("{prefix}.type: provider vehicle not integrated"))); }
            for key in ["override"] {
                if definition.contains_key(&serde_yaml::Value::String(key.into())) { return Err(io::Error::other(format!("{prefix}.{key}: managed dialer graph not integrated"))); }
            }
            if value.get("allow-external-plugin").is_some_and(|flag| flag.as_bool()!=Some(false)) {
                return Err(io::Error::other(format!("{prefix}.allow-external-plugin: remote executable lifecycle not integrated")));
            }
            if let Some(front) = value.get("proxy") {
                if kind!="http" || front.as_str()!=Some("DIRECT") { return Err(io::Error::other(format!("{prefix}.proxy: provider fetch currently requires explicit DIRECT or absent"))); }
            }
            if kind!="http" {
                for key in ["url","header"] { if definition.contains_key(&serde_yaml::Value::String(key.into())) { return Err(io::Error::other(format!("{prefix}.{key}: only HTTP providers consume this field"))); } }
            }
            if kind=="file" && plan.resource_read_root.is_none() { return Err(io::Error::other(format!("{prefix}.path: trusted resourceReadRoot required"))); }
            if !proxy && kind=="file" && value.get("interval").is_some_and(|interval|interval.as_u64()!=Some(0)) {
                return Err(io::Error::other(format!("{prefix}.interval: file rule provider has no timed refresh")));
            }
            if kind != "inline" && value.get("payload").is_some() {
                return Err(io::Error::other(format!("{prefix}.payload: only inline providers consume payload")));
            }
            if kind == "inline" {
                if value.get("path").is_some() {
                    return Err(io::Error::other(format!("{prefix}.path: inline provider does not consume this field")));
                }
                if value.get("interval").is_some_and(|interval| !proxy || interval.as_u64() != Some(0)) {
                    return Err(io::Error::other(format!("{prefix}.interval: inline provider cannot refresh")));
                }
                if proxy && !value.get("payload").is_some_and(serde_yaml::Value::is_sequence) {
                    return Err(io::Error::other(format!("{prefix}.payload: inline proxy provider requires a node list")));
                }
            }
            if proxy {
                if let Some(health) = value.get("health-check") {
                    let health = health.as_mapping().ok_or_else(|| io::Error::other(format!("{prefix}.health-check: expected mapping")))?;
                    for key in health.keys() { if !matches!(key.as_str(),Some("enable"|"url"|"interval"|"timeout"|"expected-status"|"lazy")) { return Err(io::Error::other(format!("{prefix}.health-check.{}: no consumed health field",key.as_str().unwrap_or("field")))); } }
                }
            }
        }
    }
    Ok(())
}

fn managed_yaml(plan: &RuntimePlan) -> io::Result<String> {
    let host: serde_yaml::Value = serde_yaml::from_str(&plan.host_policy_yaml).map_err(|_| error("invalidHostPolicy"))?;
    for (key, value) in host.as_mapping().ok_or_else(|| error("invalidHostPolicy"))? {
        if value.is_null() { return Err(io::Error::other(format!("hostPolicy.{}: null is invalid",key.as_str().unwrap_or("field")))); }
        match key.as_str() {
            Some("find-process-mode") => {},
            Some("aerove-system-dns") => {
                let snapshot: crate::runtime_plan::PhysicalDns = serde_yaml::from_value(value.clone()).map_err(|_| error("invalidHostPolicy.aerove-system-dns"))?;
                if snapshot != plan.physical_network.dns { return Err(error("hostPolicy.aerove-system-dnsMismatch")); }
            },
            Some("global-ua" | "check-certificate") => {},
            Some("unified-delay" | "tcp-concurrent") => {},
            Some("cors-allow-origins") if value.as_sequence().is_some_and(Vec::is_empty) => {},
            Some("cors-allow-origins") => return Err(error("privateControllerCorsRequiresEmptyOrigins")),
            Some("only-statistics-proxy" | "user-controller") => {},
            _ => return Err(error("unknownHostPolicyField")),
        }
    }
    let mut root: serde_yaml::Value = serde_yaml::from_str(&plan.engine_yaml).map_err(|_| error("invalidEngineYaml"))?;
    root.apply_merge().map_err(|_| error("invalidEngineYaml"))?;
    let default_health_lazy = provider_health::default_lazy(&root)?;
    let map = root.as_mapping_mut().ok_or_else(|| error("invalidEngineYaml"))?;
    // Standard provider defaults, before Meow's different implicit defaults.
    if let Some(providers)=map.get_mut(&serde_yaml::Value::String("proxy-providers".into())).and_then(serde_yaml::Value::as_mapping_mut) {
        for definition in providers.values_mut() {
            if let Some(health)=definition.get_mut("health-check").and_then(serde_yaml::Value::as_mapping_mut) {
                for (key,value) in [("enable",serde_yaml::Value::Bool(false)),("lazy",serde_yaml::Value::Bool(default_health_lazy))] {
                    health.entry(serde_yaml::Value::String(key.into())).or_insert(value);
                }
                // An empty URL preserves Standard's disabled timer instead of Meow's implicit gstatic URL.
                health.entry(serde_yaml::Value::String("url".into())).or_insert(serde_yaml::Value::String(String::new()));
                if health.get(&serde_yaml::Value::String("enable".into())).and_then(serde_yaml::Value::as_bool)==Some(true) && health.get(&serde_yaml::Value::String("interval".into())).and_then(serde_yaml::Value::as_u64)==Some(0) {
                    health.insert(serde_yaml::Value::String("interval".into()),serde_yaml::Value::Number(300u64.into()));
                }
                if health.get(&serde_yaml::Value::String("timeout".into())).and_then(serde_yaml::Value::as_u64)==Some(0) {
                    health.insert(serde_yaml::Value::String("timeout".into()),serde_yaml::Value::Number(5000u64.into()));
                }
            }
        }
    }
    for key in ["external-controller", "secret", "listeners", "mixed-port", "port", "socks-port"] {
        if map.contains_key(&serde_yaml::Value::String(key.into())) { return Err(error("engineFieldNotIntegrated")); }
    }
    validate_managed_providers(map, plan).map_err(|cause| provider_configuration_error(cause.to_string()))?;
    if let Some(proxies) = map.get(&serde_yaml::Value::String("proxies".into())) {
        for (index, proxy) in proxies.as_sequence().ok_or_else(|| error("proxiesMustBeSequence"))?.iter().enumerate() {
            if !proxy.get("type").and_then(serde_yaml::Value::as_str).is_some_and(runtime_protocol_enabled) {
                return Err(io::Error::other(format!("proxies[{index}].type: protocol is unavailable in this compiled runtime")));
            }
        }
    }
    if map.get(&serde_yaml::Value::String("strict".into())).and_then(serde_yaml::Value::as_bool) != Some(true) { return Err(error("strictConfigRequired")); }
    if let Some(groups) = map.get(&serde_yaml::Value::String("proxy-groups".into())) {
        for (index, group) in groups.as_sequence().ok_or_else(|| error("groupsMustBeSequence"))?.iter().enumerate() {
            let kind = group.get("type").and_then(serde_yaml::Value::as_str);
            if !matches!(kind, Some("select" | "fallback" | "url-test" | "relay" | "load-balance")) {
                return Err(io::Error::other(format!("proxy-groups[{index}].type: runtime health ownership not integrated")));
            }
            if kind==Some("relay") {
                let definition=group.as_mapping().ok_or_else(||io::Error::other(format!("proxy-groups[{index}]: expected mapping")))?;
                for key in definition.keys() {
                    if !matches!(key.as_str(),Some("name"|"type"|"proxies"|"include-all-proxies"|"hidden"|"icon")) {
                        return Err(io::Error::other(crate::runtime::Failure { code:"managedGroupConfigRejected",field:Some(format!("proxy-groups[{index}].{}",key.as_str().unwrap_or("field"))),reason:Some("Relay does not consume this field".into()) }));
                    }
                }
            }
            if kind==Some("load-balance") && group.get("strategy").is_some_and(|value| !matches!(value.as_str(),Some("round-robin"|"consistent-hashing"|""))) {
                return Err(io::Error::other(crate::runtime::Failure { code:"managedGroupConfigRejected",field:Some(format!("proxy-groups[{index}].strategy")),reason:Some("expected round-robin or consistent-hashing".into()) }));
            }
        }
    }
    if let Some(tun) = map.get(&serde_yaml::Value::String("tun".into())) {
        if tun.get("enable").and_then(serde_yaml::Value::as_bool) != Some(false) || tun.get("auto-route").and_then(serde_yaml::Value::as_bool) != Some(false) { return Err(error("engineTunMustBeDisabled")); }
        if !tun.as_mapping().is_some_and(|map| map.keys().all(|key| matches!(key.as_str(), Some("enable" | "auto-route")))) { return Err(error("engineTunMustBeManaged")); }
    }
    if map.get(&serde_yaml::Value::String("dns".into())).and_then(|dns| dns.get("listen")).is_some_and(|value| !value.is_null()) { return Err(error("engineDnsListenMustBeManaged")); }
    if map.get(&serde_yaml::Value::String("geodata".into())).and_then(|geo| geo.get("auto-update")).and_then(serde_yaml::Value::as_bool) == Some(true) { return Err(error("geodataAutoUpdateNotIntegrated")); }
    let inbounds: serde_yaml::Value = serde_yaml::from_str(&plan.inbounds.config_yaml).map_err(|_| error("invalidInbounds"))?;
    for (key, value) in inbounds.as_mapping().ok_or_else(|| error("invalidInbounds"))? {
        let key_string = key.as_str().ok_or_else(|| error("invalidInbounds"))?;
        if key_string == "dns-listen" { continue; }
        if matches!(key_string, "redir-port" | "tproxy-port") && value.as_u64() == Some(0) { continue; }
        if !["mixed-port", "port", "socks-port", "allow-lan", "bind-address", "authentication", "listeners"].contains(&key_string) { return Err(error("inboundFieldNotIntegrated")); }
        if map.insert(key.clone(), value.clone()).is_some() { return Err(error("duplicateManagedField")); }
    }
    crate::surge_modules::validate_prepared(&mut root).map_err(io::Error::other)?;
    let yaml=serde_yaml::to_string(&root).map_err(|_| error("invalidEngineYaml"))?;
    provider_health::Policy::parse(&yaml)?;
    Ok(yaml)
}
async fn serve_inbound(socket: TcpListener, spec: NamedListener, tunnel: Tunnel, auth: Arc<meow_common::AuthConfig>, cancel: CancellationToken, network: NetworkContext) {
    let mut connections = JoinSet::new();
    loop { tokio::select! { biased;
        _ = cancel.cancelled() => break,
        result = connections.join_next(), if !connections.is_empty() => { if result.is_some_and(|result| result.is_err()) { break; } },
        accepted = socket.accept(), if spec.max_connections == 0 || connections.len() < spec.max_connections => {
            let Ok((stream, peer)) = accepted else { break; };
            let tunnel = tunnel.clone(); let auth = auth.clone(); let spec = spec.clone();
            let context = network.clone();
            let ingress = meow_listener::owned_ingress::OwnedIngress::current();
            connections.spawn(async move {
                let work = inbound_connection(stream, peer, spec, tunnel, auth);
                if let Some(ingress) = ingress { ingress.scope(context.scope(work)).await; }
            });
        },
    } }
    connections.abort_all(); while connections.join_next().await.is_some() {}
}
async fn serve_private(listener: TcpListener, router: Router, cancel: CancellationToken, network: NetworkContext) -> Result<(), crate::api::ApiError> {
    let mut tasks = JoinSet::new();
    let result = loop { tokio::select! { biased;
        _ = cancel.cancelled() => break Ok(()),
        joined = tasks.join_next(), if !tasks.is_empty() => {
            if joined.is_some_and(|result| result.is_err()) { break Err(crate::api::ApiError("apiConnectionPanicked")); }
        },
        accepted = listener.accept(), if tasks.len() < 256 => {
            let (stream, _) = match accepted { Ok(accepted) => accepted, Err(_) => break Err(crate::api::ApiError("apiAcceptFailed")) };
            let context = network.clone(); let router = router.clone();
            tasks.spawn(async move { crate::network_api::connection_scope(context.scope(crate::api::serve_connection(stream, router))).await; });
        },
    } };
    tasks.abort_all(); while tasks.join_next().await.is_some() {}
    result
}
async fn inbound_connection(stream: TcpStream, peer: SocketAddr, spec: NamedListener, tunnel: Tunnel, auth: Arc<meow_common::AuthConfig>) {
    let socks = match spec.spec {
        ListenerSpec::Socks5 => true, ListenerSpec::Http => false,
        ListenerSpec::Mixed => { let mut byte = [0u8];
            if !matches!(tokio::time::timeout(meow_listener::DEFAULT_HANDSHAKE_TIMEOUT, stream.peek(&mut byte)).await, Ok(Ok(1))) { return; } byte[0] == 5 },
        _ => return,
    };
    if socks { meow_listener::socks5::handle_socks5(&tunnel, stream, peer, None, Some(&auth), &spec.name, spec.port, None, None).await; }
    else { meow_listener::http_proxy::handle_http(&tunnel, stream, peer, None, Some(&auth), &spec.name, spec.port, None).await; }
}
async fn serve_dns(tcp: TcpListener, udp: UdpSocket, tunnel: Tunnel, cancel: CancellationToken, network: NetworkContext) {
    let udp = Arc::new(udp); let mut tasks = JoinSet::new(); let mut buffer = vec![0u8; 65535];
    loop { tokio::select! { biased;
        _ = cancel.cancelled() => break,
        _ = tasks.join_next(), if !tasks.is_empty() => {},
        request = udp.recv_from(&mut buffer), if tasks.len() < 256 => {
            let Ok((count, peer)) = request else { break; }; let request = buffer[..count].to_vec();
            let socket = udp.clone(); let (context, resolver) = network.captured_with_resolver();
            let resolver = resolver.unwrap_or_else(|| tunnel.resolver());
            tasks.spawn(async move { context.scope(async move {
                if let Ok(answer) = meow_dns::DnsServer::handle_query(&request, &resolver).await { let _ = socket.send_to(&answer, peer).await; }
            }).await; });
        },
        accepted = tcp.accept(), if tasks.len() < 256 => {
            let Ok((mut stream, _)) = accepted else { break; };
            let network = network.clone(); let tunnel = tunnel.clone();
            tasks.spawn(async move {
                loop {
                    let Ok(length) = stream.read_u16().await else { break; }; let mut request = vec![0u8; usize::from(length)];
                    if stream.read_exact(&mut request).await.is_err() { break; }
                    let (context, resolver) = network.captured_with_resolver();
                    let resolver = resolver.unwrap_or_else(|| tunnel.resolver());
                    let Ok(answer) = context.scope(meow_dns::DnsServer::handle_query(&request, &resolver)).await else { break; };
                    let Ok(length) = u16::try_from(answer.len()) else { break; };
                    if stream.write_u16(length).await.is_err() || stream.write_all(&answer).await.is_err() { break; }
                }
            });
        },
    } }
    tasks.abort_all(); while tasks.join_next().await.is_some() {}
}

#[cfg(test)]
#[path = "../tests/support/resource_roots.rs"]
mod resume_roots;

#[cfg(test)]
mod cleanup_ack_tests {
    use super::*;
    async fn assert_network_boundary_rejects_uncommitted_ingress(boundary: NetworkApplyBoundary, action: &str) {
        use std::{future::{poll_fn, Future}, task::Poll};
        use tokio::time::timeout;
        let roots=super::resume_roots::Roots::new();
        let private=TcpListener::bind("127.0.0.1:0").await.unwrap();let address=private.local_addr().unwrap();
        let mixed=TcpListener::bind("127.0.0.1:0").await.unwrap();let old=mixed.local_addr().unwrap();
        let mut next=None;
        for port in 30000..=49151 {
            if let Ok(socket)=TcpListener::bind((std::net::Ipv4Addr::LOCALHOST,port)).await {next=Some(socket);break;}
        }
        let next=next.unwrap();let candidate=next.local_addr().unwrap();
        let origin=TcpListener::bind("127.0.0.1:0").await.unwrap();let target=origin.local_addr().unwrap();
        let request_bytes=format!("GET http://{target}/uncommitted HTTP/1.1\r\nHost: {target}\r\nConnection: close\r\n\r\n");
        let mut json:serde_json::Value=serde_json::from_str(&attachment_fixture(Some(&roots),address,old.port(),"proxy","{}")).unwrap();
        json["initiallyParked"]=false.into();
        json["inbounds"]["configYaml"]=format!("mixed-port: {}\nbind-address: 127.0.0.1\nauthentication: ['previous:credential']\n",old.port()).into();
        let resource=Arc::new(crate::resource_roots::ResourceRoots::validate(roots.read.to_str(),roots.cache.to_str()).unwrap());
        let cancel=CancellationToken::new();
        let network=NetworkContext::platform(cancel.clone()).with_resource_roots(resource).with_physical_dns(vec!["127.0.0.1:53".parse().unwrap()]);
        drop((private,mixed,next));
        let owner=OwnedRuntime::start(json.to_string(),None,network,4242,cancel,Arc::new(|_,_|true),None,|_|{}).unwrap();
        timeout(Duration::from_secs(5),owner.ready()).await.unwrap().unwrap();let epoch=owner.route_stamp();
        let mut before=TcpStream::connect(old).await.unwrap();before.write_all(request_bytes.as_bytes()).await.unwrap();
        let mut denied=Vec::new();timeout(Duration::from_secs(5),before.read_to_end(&mut denied)).await.unwrap().unwrap();assert!(denied.starts_with(b"HTTP/1.1 407"));
        let (reached,arrived)=oneshot::channel();let (release,waiting)=oneshot::channel();
        *owner.network_apply_barrier.lock()=Some(NetworkApplyBarrier {boundary,reached,release:waiting});
        let request:crate::network_api::Apply=serde_json::from_value(serde_json::json!({
            "requestId":"88888888-8888-4888-8888-888888888888","expectedCoreEpoch":epoch.0.to_string(),
            "network":{"mixed-port":candidate.port(),"allow-lan":false,"bind-address":"127.0.0.1","authentication":[]}})).unwrap();
        let applying_owner=owner.clone();let mut applying=Some(tokio::spawn(async move {applying_owner.network_command(request).await}));
        let activation=timeout(Duration::from_secs(5),arrived).await.unwrap().unwrap();
        assert!(TcpListener::bind(old).await.is_ok());
        let mut uncommitted=if boundary==NetworkApplyBoundary::Bound {
            let mut stream=TcpStream::connect(candidate).await.unwrap();stream.write_all(request_bytes.as_bytes()).await.unwrap();
            assert!(timeout(Duration::from_millis(100),origin.accept()).await.is_err(),"uncommitted request reached origin");
            assert!(!activation.as_ref().unwrap().is_committed(),"uncommitted authentication policy was activated");
            Some(stream)
        } else {assert!(activation.is_none());assert!(TcpListener::bind(candidate).await.is_ok());None};
        let mut api=TcpStream::connect(address).await.unwrap();
        api.write_all(b"GET /aerove/network HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer attachment-private-secret-000000000001\r\nConnection: close\r\n\r\n").await.unwrap();
        let mut response=Vec::new();timeout(Duration::from_secs(5),api.read_to_end(&mut response)).await.unwrap().unwrap();
        assert!(response.starts_with(b"HTTP/1.1 409"));assert!(String::from_utf8_lossy(&response).contains("networkApplying"));
        let mut parking=Box::pin(owner.park());
        let expected_epoch=match action {
            "cancel" => {
                let task=applying.take().unwrap();task.abort();
                match task.await {Err(cause)=>assert!(cause.is_cancelled()),Ok(_)=>panic!("handler cancellation did not take ownership")};epoch.0
            },
            "park" => {poll_fn(|cx| {assert!(parking.as_mut().poll(cx).is_pending());Poll::Ready(())}).await;epoch.0},
            "epoch" => owner.plane.commit_policy(epoch.0,true,||()).unwrap().0.0,
            "stop" => {owner.cancel();epoch.0},
            _ => panic!("unknown boundary action"),
        };
        release.send(()).unwrap();
        if let Some(task)=applying {assert!(timeout(Duration::from_secs(5),task).await.unwrap().unwrap().is_err());}
        if action=="park" {assert!(timeout(Duration::from_secs(5),parking.as_mut()).await.unwrap().is_err());}
        let status=timeout(Duration::from_secs(5),owner.wait()).await.unwrap().unwrap();
        assert_eq!(status.state,if action=="stop" {"Exited"} else {"Failed"});assert!(owner.cleanup_confirmed());
        assert_eq!(owner.route_stamp().0,expected_epoch);assert!(owner.network_snapshot().is_err());
        assert!(owner.listener_status().active_ports.is_empty());assert!(!owner.status().listening);assert!(owner.status().api_address.is_none());
        assert_eq!(owner.network_bind_attempts.load(Ordering::Acquire),if boundary==NetworkApplyBoundary::Joined {0} else {1});
        if let Some(gate)=activation {assert!(!gate.is_committed(),"rejected candidate was activated");}
        if let Some(stream)=uncommitted.as_mut() {
            let mut bytes=Vec::new();let read=timeout(Duration::from_secs(5),stream.read_to_end(&mut bytes)).await.unwrap();
            if let Err(cause)=read {assert!(matches!(cause.kind(),io::ErrorKind::ConnectionReset|io::ErrorKind::UnexpectedEof));}
            assert!(!bytes.starts_with(b"HTTP/1.1 200"));
        }
        assert!(timeout(Duration::from_millis(100),origin.accept()).await.is_err(),"rejected candidate forwarded after cleanup");
        for endpoint in [address,old,candidate] {assert!(TcpListener::bind(endpoint).await.is_ok());}
    }
    #[tokio::test]
    async fn joined_network_domain_rechecks_cancel_park_epoch_and_stop_before_any_rebind() {
        for action in ["cancel","park","epoch","stop"] {assert_network_boundary_rejects_uncommitted_ingress(NetworkApplyBoundary::Joined,action).await;}
    }
    #[tokio::test]
    async fn pending_network_sockets_cannot_accept_uncommitted_auth_or_forward_before_cas() {
        for action in ["cancel","park","epoch","stop"] {assert_network_boundary_rejects_uncommitted_ingress(NetworkApplyBoundary::Bound,action).await;}
    }
    async fn assert_cancelled_network_command_never_commits(stopping: bool) {
        use std::{future::{poll_fn, Future}, task::Poll};
        use tokio::time::timeout;
        let roots = super::resume_roots::Roots::new();
        let private = TcpListener::bind("127.0.0.1:0").await.unwrap(); let address=private.local_addr().unwrap();
        let mixed = TcpListener::bind("127.0.0.1:0").await.unwrap(); let old=mixed.local_addr().unwrap();
        let mut next=None;
        for port in 30000..=49151 {
            if let Ok(socket)=TcpListener::bind((std::net::Ipv4Addr::LOCALHOST,port)).await {next=Some(socket);break;}
        }
        let next=next.unwrap();let new_port=next.local_addr().unwrap().port();
        let mut json:serde_json::Value=serde_json::from_str(&attachment_fixture(Some(&roots),address,old.port(),"proxy","{}")).unwrap();
        json["initiallyParked"]=false.into();
        let resource=Arc::new(crate::resource_roots::ResourceRoots::validate(roots.read.to_str(),roots.cache.to_str()).unwrap());
        let cancel=CancellationToken::new();
        let network=NetworkContext::platform(cancel.clone()).with_resource_roots(resource).with_physical_dns(vec!["127.0.0.1:53".parse().unwrap()]);
        drop((private,mixed,next));
        let owner=OwnedRuntime::start(json.to_string(),None,network,4242,cancel,Arc::new(|_,_|true),None,|_|{}).unwrap();
        timeout(Duration::from_secs(5),owner.ready()).await.unwrap().unwrap();
        let epoch=owner.route_stamp();let before=owner.network_snapshot().unwrap().network.mixed_port;
        let value=serde_json::json!({
            "requestId":"44444444-4444-4444-8444-444444444444","expectedCoreEpoch":epoch.0.to_string(),
            "network":{"mixed-port":new_port,"allow-lan":false,"bind-address":"127.0.0.1","authentication":[]}});
        let count=if stopping {9} else {1};let mut pending=Vec::new();
        // Current-thread polling fills the real lane before its owner runs.
        for index in 0..count {
            let request:crate::network_api::Apply=serde_json::from_value(value.clone()).unwrap();
            let mut work=Box::pin(owner.network_command(request));
            poll_fn(|cx| {assert!(work.as_mut().poll(cx).is_pending());Poll::Ready(())}).await;
            assert_eq!(owner.commands.capacity(),8usize.saturating_sub(index+1));pending.push(work);
        }
        if stopping {
            owner.cancel();
            for work in pending {assert!(timeout(Duration::from_secs(5),work).await.unwrap().is_err());}
        } else {
            drop(pending);
            // A later real command is the ordering barrier, without a sleep.
            owner.park().await.unwrap();assert_eq!(owner.status().state,"Running");
            assert_eq!(owner.network_snapshot().unwrap().network.mixed_port,before);
            owner.resume(None).await.unwrap();assert!(TcpListener::bind(old).await.is_err());
            assert!(TcpListener::bind((std::net::Ipv4Addr::LOCALHOST,new_port)).await.is_ok());
            owner.cancel();
        }
        let status=timeout(Duration::from_secs(5),owner.wait()).await.unwrap().unwrap();
        assert_eq!(status.state,"Exited");assert!(status.error.is_none());assert!(owner.cleanup_confirmed());
        assert_eq!(owner.route_stamp(),epoch);assert!(owner.network_snapshot().is_err());
        for endpoint in [address,old,SocketAddr::from(([127,0,0,1],new_port))] {assert!(TcpListener::bind(endpoint).await.is_ok());}
    }
    #[tokio::test]
    async fn dropped_private_network_request_before_owner_admission_cannot_rebind_or_commit() {
        assert_cancelled_network_command_never_commits(false).await;
    }
    #[tokio::test]
    async fn stop_with_full_private_network_queue_finishes_all_replies_without_a_late_commit() {
        assert_cancelled_network_command_never_commits(true).await;
    }
    #[test]
    fn cleanup_diagnostic_keeps_original_serve_and_every_failed_stage() {
        let mut details = serde_json::Map::new();
        details.insert("serve".into(),cleanup_outcome(&Err::<(),_>(error("fixture serve failed"))));
        details.insert("userController".into(),cleanup_outcome(&Ok::<(),io::Error>(())));
        details.insert("core".into(),cleanup_outcome(&Err::<(),_>(join_cleanup_results([
            ("tunDriver",Err(error("fixture TUN close failed"))),
            ("transports",Err(error("transportRegistrationUnconfirmed"))),
        ]).unwrap_err())));
        assert_eq!(details["serve"]["error"],"fixture serve failed");
        assert_eq!(details["userController"]["ok"],true);
        assert_eq!(details["core"]["ok"],false);
        let cause = details["core"]["error"].as_str().unwrap();
        assert!(cause.contains("tunDriver: fixture TUN close failed"));
        assert!(cause.contains("transports: transportRegistrationUnconfirmed"));
    }
    #[test]
    fn joined_cleanup_stays_successful_and_failed_cleanup_stays_failed() {
        assert!(join_cleanup_results([("tunDriver",Ok(())),("transports",Ok(()))]).is_ok());
        assert!(join_cleanup_results([("tunDriver",Err(error("packet owner panicked"))),("transports",Ok(()))]).is_err());
    }
    use std::os::{fd::{AsFd, AsRawFd}, unix::net::UnixDatagram};
    fn active(driver: Option<Arc<TunDriver>>) -> ActiveListeners {
        ActiveListeners { cancel: CancellationToken::new(), tasks: JoinSet::new(), driver,
            users: None, network: None, background_ports: Vec::new(), transports: crate::transport_tasks::TransportTasks::new() }
    }
    #[tokio::test]
    async fn park_failed_driver_join_cannot_be_acknowledged_by_later_empty_cleanup() {
        let (caller, _peer) = UnixDatagram::pair().unwrap(); caller.set_nonblocking(true).unwrap();
        let json = serde_json::json!({"schemaVersion":1,"runtimeMode":"tun","initiallyParked":false,
            "engineYaml":"{}","privateControl":{"address":"127.0.0.1:19090","secret":"cleanup-failure-regression-private-0001"},
            "inbounds":{"configYaml":"mixed-port: 17890"},"tun":{"mtu":1500,"ipv6":false,
                "inet4Address":"198.18.0.1/30","inet6Address":null,"dnsHijack":["any:53"],"autoRoute":false},
            "physicalNetwork":{"handle":null,"dns":{"defaultInterface":null,"interfaces":{}}},
            "hostPolicyYaml":"{}","profileId":null,"revision":null,"resourceGeneration":null});
        let driver = TunDriver::start(&json.to_string(),caller.as_fd(),NetworkContext::platform(CancellationToken::new()),
            CancellationToken::new(),|_,_| async { Err(error("fixture factory failed before netstack")) }).unwrap();
        assert!(driver.await_ready().await.is_err());
        let cleanup = CleanupState::default(); let mut listeners = Some(active(Some(driver)));
        let mut taken = listeners.take().unwrap();
        assert!(cleanup.park(&mut taken).await.is_err()); drop(taken);
        assert!(listeners.is_none());
        assert!(!cleanup.complete(true,true));
        assert!(!cleanup.confirmed.load(Ordering::Acquire));
        assert!(unsafe { libc::fcntl(caller.as_raw_fd(),libc::F_GETFD) } >= 0);
    }
    #[tokio::test]
    async fn joined_cleanup_is_acknowledged_without_erasing_failed_business_status() {
        let cleanup = CleanupState::default(); let mut listeners = active(None);
        cleanup.park(&mut listeners).await.unwrap();
        assert!(cleanup.complete(true,true));
        assert!(cleanup.confirmed.load(Ordering::Acquire));
    }
    fn attachment_fixture(roots: Option<&super::resume_roots::Roots>, private: SocketAddr, mixed: u16, mode: &str, host: &str) -> String {
        serde_json::json!({"schemaVersion":1,"runtimeMode":mode,"initiallyParked":true,
            "engineYaml":"strict: true\ndns: {enable: false}\nrules: ['MATCH,DIRECT']\ntun: {enable: false, auto-route: false}\n",
            "privateControl":{"address":private.to_string(),"secret":"attachment-private-secret-000000000001"},
            "inbounds":{"configYaml":format!("mixed-port: {mixed}")},
            "tun":if mode=="tun" {serde_json::json!({"mtu":1500,"ipv6":false,"inet4Address":"198.18.0.1/30","inet6Address":null,"dnsHijack":["any:53"],"autoRoute":false})} else {serde_json::Value::Null},
            "physicalNetwork":{"handle":if mode=="tun" {Some("1")} else {None},"dns":{"defaultInterface":"first","interfaces":{"first":["127.0.0.1"]}}},
            "hostPolicyYaml":host,"profileId":null,"revision":null,"resourceGeneration":null,
            "resourceReadRoot":roots.map(|roots|roots.read.to_str().unwrap()),"cacheRoot":roots.map(|roots|roots.cache.to_str().unwrap())}).to_string()
    }
    async fn start_fake_ip_owner(
        roots: &super::resume_roots::Roots,
        cache_id: &str,
        profile: &str,
        range: &str,
        legacy: bool,
        register: RegisterControl,
    ) -> Arc<OwnedRuntime> {
        let private = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let mixed = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let mut json: serde_json::Value = serde_json::from_str(&attachment_fixture(
            Some(roots), private.local_addr().unwrap(), mixed.local_addr().unwrap().port(), "proxy", "{}"
        )).unwrap();
        let cache = roots.base.join("meow-cache").join(cache_id);
        let durable = roots.base.join("fake-ip");
        std::fs::create_dir_all(&cache).unwrap();
        std::fs::create_dir_all(&durable).unwrap();
        json["cacheRoot"] = cache.to_str().unwrap().into();
        json["fakeIpStoreRoot"] = durable.to_str().unwrap().into();
        json["engineYaml"] = format!(
            "strict: true\nipv6: true\n{profile}dns:\n  enable: true\n  ipv6: true\n  enhanced-mode: fake-ip\n  fake-ip-range: {range}\n  fake-ip-range6: fdfe:123::1/112\n  store-fake-ip: {legacy}\n  nameserver: ['rcode://success']\nrules: ['MATCH,DIRECT']\n"
        ).into();
        let resources = Arc::new(crate::resource_roots::ResourceRoots::validate(
            roots.read.to_str(), cache.to_str()
        ).unwrap());
        let cancel = CancellationToken::new();
        let network = NetworkContext::platform(cancel.clone()).with_resource_roots(resources)
            .with_physical_dns(vec!["127.0.0.1:53".parse().unwrap()]);
        drop((private, mixed));
        OwnedRuntime::start(json.to_string(), None, network, 4242, cancel, register, None, |_| {}).unwrap()
    }

    async fn allocate_fake_ip(
        owner: &OwnedRuntime, name: &str, record: hickory_proto::rr::RecordType,
    ) -> std::net::IpAddr {
        use hickory_proto::{
            op::{Message, MessageType, OpCode, Query},
            rr::RData,
            serialize::binary::{BinDecodable, BinEncodable},
        };
        let resolver = owner.network_slot.current_core_resolver().unwrap();
        let mut query = Message::new(23, MessageType::Query, OpCode::Query);
        query.add_query(Query::query(name.parse().unwrap(), record));
        let answer = meow_dns::DnsServer::handle_query(&query.to_bytes().unwrap(), &resolver).await.unwrap();
        let response = Message::from_bytes(&answer).unwrap();
        match &response.answers[0].data {
            RData::A(address) => std::net::IpAddr::V4(address.0),
            RData::AAAA(address) => std::net::IpAddr::V6(address.0),
            _ => panic!("expected Fake-IP answer"),
        }
    }

    #[tokio::test]
    async fn fake_ip_snapshots_survive_runtime_switch_and_rejected_start() {
        use hickory_proto::rr::RecordType::{A, AAAA};
        use tokio::time::timeout;
        let roots = super::resume_roots::Roots::new();
        let okay: RegisterControl = Arc::new(|_, _| true);
        let snapshot = roots.base.join("fake-ip/fakeip-v4-c6120000-16.json");
        let range = "198.18.0.1/16";
        let first = start_fake_ip_owner(&roots, "first", "profile: {store-fake-ip: true}\n", range, false, okay.clone()).await;
        timeout(Duration::from_secs(5), first.ready()).await.unwrap().unwrap();
        let address = allocate_fake_ip(&first, "mapping.example", A).await;
        let address6 = allocate_fake_ip(&first, "mapping.example", AAAA).await;
        first.cancel();
        let stopped = timeout(Duration::from_secs(5), first.wait()).await.unwrap().unwrap();
        assert_eq!(stopped.state, "Exited");
        assert!(first.cleanup_confirmed());
        let persisted = std::fs::read(&snapshot).unwrap();
        let snapshot6 = roots.base.join("fake-ip/fakeip-v6-fdfe0123000000000000000000000000-112.json");
        let persisted6 = std::fs::read(&snapshot6).unwrap();
        assert!(!roots.base.join("meow-cache/first/fakeip-v4-c6120000-16.json").exists());

        let reject: RegisterControl = Arc::new(|_, tunnel| {
            let resolver = tunnel.resolver();
            let prefix = resolver.fake_ip_v4_net().unwrap();
            let pool = resolver.fakeip_pool_over(prefix).unwrap();
            assert!(pool.lookup("rejected.example").is_some());
            false
        });
        let rejected = start_fake_ip_owner(&roots, "rejected", "", range, true, reject).await;
        let rejected_status = timeout(Duration::from_secs(5), rejected.wait()).await.unwrap().unwrap();
        assert_ne!(rejected_status.state, "Running");
        assert!(rejected.cleanup_confirmed());
        assert_eq!(std::fs::read(&snapshot).unwrap(), persisted);

        let memory = start_fake_ip_owner(&roots, "memory", "profile: {store-fake-ip: false}\n", range, true, okay.clone()).await;
        timeout(Duration::from_secs(5), memory.ready()).await.unwrap().unwrap();
        assert!(!memory.network_slot.current_core_resolver().unwrap().is_fake_ip(address));
        allocate_fake_ip(&memory, "temporary.example", A).await;
        allocate_fake_ip(&memory, "temporary.example", AAAA).await;
        memory.cancel();
        assert_eq!(timeout(Duration::from_secs(5), memory.wait()).await.unwrap().unwrap().state, "Exited");
        assert_eq!(std::fs::read(&snapshot).unwrap(), persisted);

        let switched = start_fake_ip_owner(&roots, "switched", "", "198.19.0.1/16", true, okay.clone()).await;
        timeout(Duration::from_secs(5), switched.ready()).await.unwrap().unwrap();
        let switched_address = allocate_fake_ip(&switched, "mapping.example", A).await;
        assert_eq!(allocate_fake_ip(&switched, "mapping.example", AAAA).await, address6);
        assert_eq!(switched_address, "198.19.0.4".parse::<std::net::IpAddr>().unwrap());
        switched.cancel();
        assert_eq!(timeout(Duration::from_secs(5), switched.wait()).await.unwrap().unwrap().state, "Exited");
        assert_eq!(std::fs::read(&snapshot).unwrap(), persisted);

        let restarted = start_fake_ip_owner(&roots, "restart", "", range, true, okay).await;
        timeout(Duration::from_secs(5), restarted.ready()).await.unwrap().unwrap();
        assert!(restarted.network_slot.current_core_resolver().unwrap().is_fake_ip(address));
        assert_eq!(allocate_fake_ip(&restarted, "mapping.example", A).await, address);
        assert_eq!(allocate_fake_ip(&restarted, "mapping.example", AAAA).await, address6);
        assert_eq!(std::fs::read(&snapshot6).unwrap(), persisted6);
        restarted.cancel();
        assert_eq!(timeout(Duration::from_secs(5), restarted.wait()).await.unwrap().unwrap().state, "Exited");
    }

    #[tokio::test]
    async fn failed_fake_ip_flush_releases_runtime_and_reports_error() {
        use tokio::time::timeout;
        let roots = super::resume_roots::Roots::new();
        let owner = start_fake_ip_owner(&roots, "failure", "", "198.18.0.1/16", true, Arc::new(|_, _| true)).await;
        timeout(Duration::from_secs(5), owner.ready()).await.unwrap().unwrap();
        let impossible_target = roots.base.join("fake-ip/fakeip-v4-c6120000-16.json");
        std::fs::create_dir(impossible_target).unwrap();
        allocate_fake_ip(&owner, "unwritable.example", hickory_proto::rr::RecordType::A).await;
        owner.cancel();
        let status = timeout(Duration::from_secs(5), owner.wait()).await.unwrap().unwrap();
        assert_eq!(status.state, "Failed");
        assert!(owner.cleanup_confirmed());
        assert_eq!(owner.failure().unwrap().code, "fakeIpPersistFailed");
    }

    #[test]
    fn explicit_null_startup_policies_are_rejected_but_missing_defaults_remain() {
        for field in ["only-statistics-proxy","user-controller","cors-allow-origins","unknown-field"] {
            let json = attachment_fixture(None,"127.0.0.1:39875".parse().unwrap(),39876,"proxy",&format!("{field}: null"));
            let plan = RuntimePlan::parse(&json,-1,false,false).unwrap();
            assert!(managed_yaml(&plan).unwrap_err().to_string().contains(field));
        }
        assert!(crate::statistics_policies::StatisticsPolicies::from_host("only-statistics-proxy: null").is_err());
        assert!(crate::host_policies::startup_user("user-controller: null").is_err());
        assert!(crate::statistics_policies::StatisticsPolicies::from_host("{}").unwrap());
        assert!(!crate::host_policies::startup_user("{}").unwrap().enabled);
        let json = attachment_fixture(None,"127.0.0.1:39875".parse().unwrap(),39876,"proxy","{}");
        assert!(managed_yaml(&RuntimePlan::parse(&json,-1,false,false).unwrap()).is_ok());
    }
    async fn assert_owner_install_callback_stages(missing_target: bool) {
        use tokio::time::{timeout, Duration};
        let roots = super::resume_roots::Roots::new();
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let private = listener.local_addr().unwrap(); drop(listener);
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let mixed = listener.local_addr().unwrap(); drop(listener);
        let mut json: serde_json::Value = serde_json::from_str(&attachment_fixture(Some(&roots),private,mixed.port(),"proxy","{}")).unwrap();
        let dialer = if missing_target { "MISSING" } else { "FIRST" };
        json["engineYaml"] = format!("strict: true\nproxies:\n - {{name: FIRST,type: http,server: 127.0.0.1,port: 443}}\n - {{name: NODE,type: http,server: 127.0.0.1,port: 444,dialer-proxy: {dialer}}}\nrules: ['MATCH,NODE']\ndns: {{enable: false,use-system-hosts: false}}\ntun: {{enable: false,auto-route: false}}\n").into();
        let resources = Arc::new(crate::resource_roots::ResourceRoots::validate(
            roots.read.to_str(),roots.cache.to_str()).unwrap());
        let cancel = CancellationToken::new();
        let network = NetworkContext::platform(cancel.clone()).with_resource_roots(resources)
            .with_physical_dns(vec!["127.0.0.1:53".parse().unwrap()]);
        let installed = Arc::new(Mutex::new(None::<Arc<OwnedRuntime>>));
        let registered = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let calls = registered.clone();
        let register: RegisterControl = Arc::new(move |_,_| { calls.fetch_add(1,Ordering::AcqRel); true });
        let (visible, observed) = oneshot::channel();
        let (release, paused) = std::sync::mpsc::channel();
        let target = installed.clone(); let shared_cancel = cancel.clone();
        let starting = tokio::spawn(async move {
            OwnedRuntime::start(json.to_string(),None,network,4242,shared_cancel,register,None,move |owner| {
                *target.lock() = Some(owner.clone());
                assert!(visible.send(owner).is_ok());
                paused.recv_timeout(Duration::from_secs(5)).unwrap();
            })
        });
        let owner = timeout(Duration::from_secs(5),observed).await.unwrap().unwrap();
        assert!(Arc::ptr_eq(installed.lock().as_ref().unwrap(),&owner));
        assert!(!cancel.is_cancelled()); assert!(!owner.joining_startup_diagnostic());
        assert!(owner.task.try_lock().unwrap().is_none(), "worker registered before install returned");
        assert_eq!(registered.load(Ordering::Acquire),0); assert_eq!(owner.status().state,"Starting");
        release.send(()).unwrap();
        let returned = timeout(Duration::from_secs(5),starting).await.unwrap().unwrap().unwrap();
        assert!(Arc::ptr_eq(&owner,&returned));
        if missing_target {
            let failure = match timeout(Duration::from_secs(5),owner.ready()).await.unwrap() {
                Err(cause) => cause,
                Ok(_) => panic!("missing injected dialer unexpectedly became ready"),
            };
            let detail = crate::runtime::failure_detail(&failure).unwrap();
            assert_eq!(detail.code,"managedDialerProxyGraphRejected");
            let safe = serde_json::to_value(&*owner.safe_startup.lock()).unwrap();
            assert_eq!(safe["primary"]["stage"], "configLoad");
            assert_eq!(safe["primary"]["code"], "managedDialerProxyGraphRejected");
            assert!(!safe.to_string().contains("MISSING"));
            assert_eq!(detail.field.as_deref(),Some("proxies.dialer-proxy"));
            assert!(detail.reason.as_deref().unwrap().contains("MISSING"));
            let original = owner.original_failure().expect("original loader cause retained by owner");
            assert!(original.get_ref().unwrap().source().expect("original Core source retained").to_string().contains("MISSING"));
            let private = crate::runtime::retained_failure_context(&original).unwrap();
            assert_eq!(private.field.as_deref(),Some("proxies.dialer-proxy"));
            assert!(private.reason.as_deref().unwrap().contains("MISSING"));
            assert_eq!(detail.reason, private.reason);
            let status = timeout(Duration::from_secs(5),owner.wait()).await.unwrap().unwrap();
            assert_eq!(status.state,"Failed"); assert_eq!(status.error,Some(failure.to_string()));
            // Factory validation rejects MISSING before a CoreApi/control exists.
            assert_eq!(registered.load(Ordering::Acquire),0);
        } else {
            let status = timeout(Duration::from_secs(5),owner.ready()).await.unwrap().unwrap();
            assert_eq!(status.state,"Running"); assert!(status.core_ready);
            assert_eq!(status.api_address,Some(private)); assert!(!status.listening);
            assert_eq!(registered.load(Ordering::Acquire),1);
            assert!(!cancel.is_cancelled());
            let mut client = TcpStream::connect(private).await.unwrap();
            client.write_all(b"GET /aerove/route HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer attachment-private-secret-000000000001\r\nConnection: close\r\n\r\n").await.unwrap();
            let mut response = String::new();
            timeout(Duration::from_secs(5),client.read_to_string(&mut response)).await.unwrap().unwrap();
            assert!(response.starts_with("HTTP/1.1 200"));
            owner.cancel();
            let status = timeout(Duration::from_secs(5),owner.wait()).await.unwrap().unwrap();
            assert_eq!(status.state,"Exited"); assert!(status.error.is_none());
            assert_eq!(registered.load(Ordering::Acquire),1, "stop registered a second control");
        }
        assert!(owner.cleanup_confirmed()); assert!(cancel.is_cancelled());
        for address in [private,mixed] { assert!(TcpListener::bind(address).await.is_ok()); }
    }
    #[tokio::test(flavor="multi_thread", worker_threads=3)]
    async fn owner_install_callback_precedes_worker_spawn_and_typed_startup_cancellation() {
        assert_owner_install_callback_stages(true).await;
    }
    #[tokio::test(flavor="multi_thread", worker_threads=3)]
    async fn owner_install_callback_precedes_worker_spawn_and_registers_one_valid_core() {
        assert_owner_install_callback_stages(false).await;
    }

    async fn assert_post_api_startup_error(cancel_first: bool, actual_geo_error: bool) {
        use tokio::time::{timeout, Duration};
        let roots = super::resume_roots::Roots::new();
        let private = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = private.local_addr().unwrap();
        let mixed = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let mixed_address = mixed.local_addr().unwrap();
        let mut plan: serde_json::Value = serde_json::from_str(&attachment_fixture(Some(&roots), address, mixed_address.port(), "proxy", "{}")).unwrap();
        if actual_geo_error {
            plan["hostBinding"] = serde_json::json!({"serviceOwner":"1", "sessionGeneration":"1", "intentEpoch":"0",
                "compiledSha256":"a".repeat(64), "sourceGuard":"b".repeat(64)});
            // Both paths exist and pass plan parsing, but authority is not readRoot's parent.
            plan["geoReadRootAuthority"] = roots.cache.to_str().unwrap().into();
        }
        let json = plan.to_string();
        RuntimePlan::parse(&json, -1, false, false).unwrap();
        let resources = Arc::new(crate::resource_roots::ResourceRoots::validate(roots.read.to_str(), roots.cache.to_str()).unwrap());
        let cancel = CancellationToken::new();
        let network = NetworkContext::platform(cancel.clone()).with_resource_roots(resources)
            .with_physical_dns(vec!["127.0.0.1:53".parse().unwrap()]);
        let observed = Arc::new(Mutex::new(None::<std::sync::Weak<CoreApi>>));
        let probe_observed = observed.clone();
        let registered = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let calls = registered.clone();
        drop((private, mixed));
        let owner = OwnedRuntime::start(json, None, network, 4242, cancel.clone(),
            Arc::new(move |_, _| { calls.fetch_add(1, Ordering::AcqRel); true }), None, move |owner| {
                *owner.control_setup_probe.lock() = Some(Box::new(move |owner, api| {
                    *probe_observed.lock() = Some(Arc::downgrade(api));
                    if cancel_first { owner.cancel(); }
                    if actual_geo_error { Ok(()) }
                    else { Err(io::Error::new(io::ErrorKind::PermissionDenied, "private-path-not-for-log")) }
                }));
            }).unwrap();
        assert!(timeout(Duration::from_secs(5), owner.ready()).await.unwrap().is_err());
        let status = timeout(Duration::from_secs(5), owner.wait()).await.unwrap().unwrap();
        assert_eq!(status.state, if cancel_first { "Exited" } else { "Failed" });
        assert_eq!(status.error.is_some(), !cancel_first);
        assert_eq!(registered.load(Ordering::Acquire), 0);
        let original = owner.original_failure().unwrap();
        if actual_geo_error { assert_eq!(original.to_string(), "geo.invalidInitialAuthority"); }
        else { assert_eq!(original.kind(), io::ErrorKind::PermissionDenied); }
        assert_eq!(owner.joining_startup_diagnostic(), !cancel_first);
        let safe = serde_json::to_value(&*owner.safe_startup.lock()).unwrap();
        if cancel_first { assert!(safe["primary"].is_null()); }
        else {
            assert_eq!(safe["primary"]["stage"], "controlSetup");
            assert_eq!(safe["primary"]["code"], "controlSetupFailed");
            assert_eq!(safe["primary"]["ioKind"], if actual_geo_error { "invalidInput" } else { "permissionDenied" });
        }
        assert!(!safe.to_string().contains("private-path-not-for-log"));
        assert!(owner.cleanup_confirmed() && cancel.is_cancelled());
        assert!(observed.lock().as_ref().expect("real CoreApi assembled").upgrade().is_none(), "startup API leaked after joined cleanup");
        for address in [address, mixed_address] { assert!(TcpListener::bind(address).await.is_ok()); }
    }

    #[tokio::test(flavor="multi_thread", worker_threads=3)]
    async fn post_api_permission_failure_is_not_destructor_cancellation() {
        assert_post_api_startup_error(false, false).await;
    }

    #[tokio::test(flavor="multi_thread", worker_threads=3)]
    async fn explicit_stop_before_post_api_failure_stays_cancelled() {
        assert_post_api_startup_error(true, false).await;
    }

    #[tokio::test(flavor="multi_thread", worker_threads=3)]
    async fn post_api_real_geo_authority_error_is_not_destructor_cancellation() {
        assert_post_api_startup_error(false, true).await;
    }

    #[test]
    fn protocol_and_urltest_admission_preserves_fields_and_rejects_unowned_groups() {
        let cases = [("http",true),("socks5",true),("direct",true),("ss",cfg!(feature="ss")),
            ("trojan",cfg!(feature="trojan")),("vmess",cfg!(feature="vmess")),("vless",cfg!(feature="vless")),
            ("snell",cfg!(feature="snell")),("hysteria2",cfg!(feature="hysteria2")),("tuic",cfg!(feature="tuic")),
            ("anytls",cfg!(feature="anytls")),("trusttunnel",cfg!(feature="trusttunnel"))];
        for (kind,enabled) in cases {
            let json = attachment_fixture(None,"127.0.0.1:39875".parse().unwrap(),39876,"proxy","{}");
            let mut plan = RuntimePlan::parse(&json,-1,false,false).unwrap();
            let yaml = format!("strict: true\nproxies:\n - {{name: NODE,type: {kind},server: 127.0.0.1,port: 443,udp: true}}\nproxy-groups:\n - {{name: AUTO,type: url-test,proxies: [NODE],url: 'http://probe.invalid/health',interval: 17,lazy: false,tolerance: 55}}\nrules: ['MATCH,AUTO']\n");
            plan.engine_yaml = yaml.clone();
            match managed_yaml(&plan) {
                Ok(result) => { assert!(enabled,"{kind}"); let result:serde_yaml::Value=serde_yaml::from_str(&result).unwrap();
                    let source:serde_yaml::Value=serde_yaml::from_str(&yaml).unwrap(); assert_eq!(result["proxies"],source["proxies"]);assert_eq!(result["proxy-groups"],source["proxy-groups"]); },
                Err(_) => assert!(!enabled,"compiled protocol {kind} was rejected"),
            }
        }
        for kind in ["ssh","wireguard","tailscale","shadowquic","unknown"] { assert!(!runtime_protocol_enabled(kind)); }
        for group in ["{name: BLOCKED,type: relay,proxies: [DIRECT],use: [feed]}","{name: BLOCKED,type: load-balance,proxies: [DIRECT],strategy: sticky-sessions}","{name: BLOCKED,type: unknown,proxies: [DIRECT]}"] {
            let json = attachment_fixture(None,"127.0.0.1:39875".parse().unwrap(),39876,"proxy","{}");let mut plan=RuntimePlan::parse(&json,-1,false,false).unwrap();
            plan.engine_yaml=format!("strict: true\nproxy-groups: [{group}]\n"); assert!(managed_yaml(&plan).is_err());
        }
    }
    #[tokio::test]
    async fn explicitly_disconnected_proxy_keeps_private_api_and_owned_dns_then_joins_without_user_ports() {
        use tokio::{net::TcpListener,time::{timeout,Duration}};
        let roots = super::resume_roots::Roots::new();
        let private = TcpListener::bind("127.0.0.1:0").await.unwrap(); let address = private.local_addr().unwrap(); drop(private);
        let mixed = TcpListener::bind("127.0.0.1:0").await.unwrap(); let mixed_address = mixed.local_addr().unwrap(); drop(mixed);
        let mut json: serde_json::Value = serde_json::from_str(&attachment_fixture(Some(&roots),address,mixed_address.port(),"proxy","{}")).unwrap();
        json["physicalNetwork"] = serde_json::json!({"handle":null,"dns":{"defaultInterface":null,"interfaces":{}}});
        let upstream = TcpListener::bind("127.0.0.1:0").await.unwrap(); let upstream_address = upstream.local_addr().unwrap();
        json["engineYaml"] = format!("strict: true\nrules: ['MATCH,DIRECT']\ntun: {{enable: false, auto-route: false}}\ndns:\n  enable: true\n  use-system-hosts: false\n  nameserver: ['tcp://{upstream_address}']\n").into();
        let session = crate::Registry::start_owned(json.to_string(),None,NetworkContext::platform(CancellationToken::new()),None).unwrap();
        timeout(Duration::from_secs(5),session.ready()).await.unwrap().unwrap(); let owner = session.owned_runtime().unwrap();
        assert!(!owner.listener_status().listening);
        let network = owner.network.lock().as_ref().unwrap().clone(); let captured = network.captured();
        let dns_owner = captured.dns_owner().unwrap(); assert!(dns_owner.is_unavailable_not_connected());
        assert!(matches!(meow_config::owned_load::LoadContext::disabled_dns_source(&captured).unwrap(),meow_config::owned_load::DisabledDnsSource::UnavailableNotConnected));
        let resolver = owner.network_slot.current_core_resolver().unwrap();
        let failure = timeout(Duration::from_secs(2),network.scope(resolver.resolve_ips("not-connected.invalid"))).await.unwrap().unwrap_err();
        assert_eq!(failure.kind(),io::ErrorKind::NotConnected);
        assert!(timeout(Duration::from_millis(50),upstream.accept()).await.is_err());
        let mut client = TcpStream::connect(address).await.unwrap();
        client.write_all(b"GET /aerove/route HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer attachment-private-secret-000000000001\r\nConnection: close\r\n\r\n").await.unwrap();
        let mut response = String::new(); timeout(Duration::from_secs(2),client.read_to_string(&mut response)).await.unwrap().unwrap();
        assert!(response.starts_with("HTTP/1.1 200"));
        let port = TcpListener::bind(mixed_address).await.unwrap(); drop(port);
        timeout(Duration::from_secs(5),session.stop()).await.unwrap().unwrap(); assert!(owner.cleanup_confirmed());
        assert!(dns_owner.cleanup_confirmed()); assert!(TcpListener::bind(address).await.is_ok());
    }
    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn hot_binding_park_resume_uses_one_live_plan_and_joins_real_stack_without_closing_caller() {
        use tokio::{net::TcpListener, time::{timeout,Duration}};
        let roots = super::resume_roots::Roots::new();
        let private = TcpListener::bind("127.0.0.1:0").await.unwrap(); let private_address = private.local_addr().unwrap(); drop(private);
        let mixed = TcpListener::bind("127.0.0.1:0").await.unwrap(); let mixed_address = mixed.local_addr().unwrap(); drop(mixed);
        let (caller,_peer) = UnixDatagram::pair().unwrap(); caller.set_nonblocking(true).unwrap();
        let json = attachment_fixture(Some(&roots),private_address,mixed_address.port(),"tun","find-process-mode: off");
        let initial = NetworkContext::platform(CancellationToken::new()).fixture_network_identity(1).with_physical_dns(vec!["127.0.0.1:53".parse().unwrap()]);
        let session = crate::Registry::start_owned(json.clone(),None,initial,None).unwrap();
        timeout(Duration::from_secs(5),session.ready()).await.unwrap().unwrap(); let owner = session.owned_runtime().unwrap(); let generation = session.generation();
        assert!(timeout(Duration::from_secs(5),owner.resume(Some(caller.try_clone().unwrap().into()))).await.unwrap().unwrap().tun_ready);
        assert!(!timeout(Duration::from_secs(5),owner.park()).await.unwrap().unwrap().listening);
        let host_dns = crate::runtime_plan::PhysicalDns { default_interface:Some("second".into()),interfaces:std::collections::BTreeMap::from([("second".into(),vec!["127.0.0.2".into()])]) };
        let base = owner.network.lock().as_ref().unwrap().clone().fixture_network_identity(2);
        let physical = crate::physical_dns::PhysicalResolver::from_snapshot(&host_dns,base,false).unwrap();
        let next = physical.network().with_core_resolver(physical.core_resolver());
        let capture = owner.tunnel_capture.get().and_then(std::sync::Weak::upgrade).unwrap();
        let identity = owner.processes.prepare_network_invalidation().unwrap();
        let (stamp,retired) = owner.plane.commit_policy(owner.route_stamp().0,true,|| {
            let old_identity = owner.processes.install_network_invalidation(identity);
            let enabled = capture.tunnel.resolver_slot().read().enabled;
            capture.tunnel.set_resolver(physical.core_resolver(), enabled);
            (owner.network_slot.replace(&next),old_identity)
        }).unwrap();
        let (old,old_identity) = retired.unwrap();
        if let Some(dns) = old.dns_owner() { timeout(Duration::from_secs(5),dns.close()).await.unwrap().unwrap(); }
        drop((old,old_identity));
        let live = owner.network.lock().as_ref().unwrap().clone();
        let (attachment,captured) = attachment_plan(&json,&live).unwrap(); let attachment:serde_json::Value=serde_json::from_str(&attachment).unwrap();
        assert_eq!(attachment["physicalNetwork"]["handle"],"2"); assert_eq!(attachment["physicalNetwork"]["dns"],serde_json::to_value(&host_dns).unwrap());
        assert_eq!(captured.network_handle(),Some(2)); assert_eq!(captured.physical_dns_snapshot(),Some(vec!["127.0.0.2:53".parse().unwrap()]));
        assert_eq!(attachment["tun"]["mtu"],1500); assert_eq!(attachment["tun"]["dnsHijack"],serde_json::json!(["any:53"]));
        let mut stale: serde_json::Value = serde_json::from_str(&json).unwrap(); stale["initiallyParked"] = false.into();
        let stale = TunDriver::start(&stale.to_string(),caller.as_fd(),captured,CancellationToken::new(),|_,_| {
            std::future::ready(Err::<Arc<dyn crate::tun_driver::PacketHandler>,io::Error>(error("stalePlanFactoryMustNotRun")))
        });
        match stale {
            Err(error) => assert_eq!(error.to_string(),"physical network binding context mismatch"),
            Ok(driver) => { let _ = driver.stop().await; panic!("stale network binding was admitted"); },
        }
        let resumed = timeout(Duration::from_secs(5),owner.resume(Some(caller.try_clone().unwrap().into()))).await.unwrap().unwrap();
        assert!(resumed.tun_ready && resumed.listening); assert_eq!(resumed.core_epoch,stamp.0.to_string());
        assert_eq!(session.generation(),generation);
        assert!(!timeout(Duration::from_secs(5),owner.park()).await.unwrap().unwrap().listening);
        timeout(Duration::from_secs(5),session.stop()).await.unwrap().unwrap(); assert!(owner.cleanup_confirmed());
        assert!(unsafe{libc::fcntl(caller.as_raw_fd(),libc::F_GETFD)}>=0);
        assert!(TcpListener::bind(private_address).await.is_ok()); assert!(TcpListener::bind(mixed_address).await.is_ok());
    }


    #[test]
    fn managed_provider_fields_preserved_and_ignored_or_unowned_fields_rejected() {
        let roots=super::resume_roots::Roots::new();
        let json=attachment_fixture(Some(&roots),"127.0.0.1:39875".parse().unwrap(),39876,"proxy","{}");
        let mut plan=RuntimePlan::parse(&json,-1,false,false).unwrap();
        let providers="proxy-providers: {P: {type: http, url: 'http://127.0.0.1:39877/feed', interval: 17, path: seed.yaml, filter: '^node', header: {X-Test: [one,two]}, health-check: {enable: false, url: 'http://127.0.0.1:39877/health', interval: 3, timeout: 1234, lazy: false, expected-status: 204}}}\nrule-providers: {R: {type: inline, behavior: domain, payload: ['+.test']}}\n";
        plan.engine_yaml=format!("strict: true\n{providers}rules: ['MATCH,DIRECT']\n");
        let accepted:serde_yaml::Value=serde_yaml::from_str(&managed_yaml(&plan).unwrap()).unwrap();
        let input:serde_yaml::Value=serde_yaml::from_str(&plan.engine_yaml).unwrap();
        assert_eq!(accepted["proxy-providers"],input["proxy-providers"]);assert_eq!(accepted["rule-providers"],input["rule-providers"]);
        for (definition,field) in [
            ("proxy-providers: {P: {type: http, url: 'http://127.0.0.1:1', override: {dialer-proxy: DIRECT}}}","override"),
            ("proxy-providers: {P: {type: http, url: 'http://127.0.0.1:1', proxy: PICK}}","proxy"),
            ("proxy-providers: {P: {type: file, path: seed.yaml, header: {X-Test: ignored}}}","header"),
            ("proxy-providers: {P: {type: file, path: seed.yaml, ignored: true}}","ignored"),
            ("proxy-providers: {P: {type: http, url: 'http://127.0.0.1:1', health-check: {enable: invalid}}}","health-check.enable"),
            ("proxy-providers: {P: {type: file, path: seed.yaml, health-check: {enable: true, undocumented: true}}}","undocumented"),
            ("rule-providers: {R: {type: file, behavior: domain, path: seed.yaml, interval: 1}}","interval"),
            ("rule-providers: {R: {type: http, behavior: domain, url: 'http://127.0.0.1:1', payload: [ignored]}}","payload"),
        ] { plan.engine_yaml=format!("strict: true\n{definition}\nrules: ['MATCH,DIRECT']\n");assert!(managed_yaml(&plan).unwrap_err().to_string().contains(field),"{field}"); }
    }
    #[test]
    fn provider_health_defaults_match_standard_without_enabling_periodic_meow_default() {
        let roots=super::resume_roots::Roots::new();
        let json=attachment_fixture(Some(&roots),"127.0.0.1:39875".parse().unwrap(),39876,"proxy","{}");
        let mut plan=RuntimePlan::parse(&json,-1,false,false).unwrap();
        for health in ["{}","{url: 'http://probe.test/health'}","{enable: false,lazy: false,interval: 0}"] {
            plan.engine_yaml=format!("strict: true\nproxy-providers: {{P: {{type: file,path: seed.yaml,health-check: {health}}}}}\nrules: ['MATCH,DIRECT']\n");
            let canonical:serde_yaml::Value=serde_yaml::from_str(&managed_yaml(&plan).unwrap()).unwrap();
            let hc=&canonical["proxy-providers"]["P"]["health-check"];assert_eq!(hc["enable"],false);
            assert_eq!(hc["lazy"],if health.contains("lazy: false"){false}else{true});
            if health.contains("interval: 0"){assert_eq!(hc["interval"],0);}
        }
        for health in ["{enable: true,interval: 0,timeout: 0}","{enable: true,interval: 1,lazy: false}"] {
            plan.engine_yaml=format!("strict: true\nproxy-providers: {{P: {{type: http,url: 'http://127.0.0.1:1',health-check: {health}}}}}\nrules: ['MATCH,DIRECT']\n");
            let canonical:serde_yaml::Value=serde_yaml::from_str(&managed_yaml(&plan).unwrap()).unwrap();
            assert_eq!(canonical["proxy-providers"]["P"]["health-check"]["enable"],true);
            assert_eq!(canonical["proxy-providers"]["P"]["health-check"]["url"],"");
            if health.contains("interval: 0"){assert_eq!(canonical["proxy-providers"]["P"]["health-check"]["interval"],300);}
            if health.contains("timeout: 0"){assert_eq!(canonical["proxy-providers"]["P"]["health-check"]["timeout"],5000);}
            assert!(provider_health::Policy::parse(&managed_yaml(&plan).unwrap()).unwrap().is_empty());
        }
    }

}

#[cfg(all(test, feature = "fresh-producer-replay"))]
#[path = "fresh_shared_producer_replay.rs"]
mod fresh_shared_producer_replay;
