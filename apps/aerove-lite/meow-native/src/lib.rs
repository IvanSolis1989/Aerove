#![recursion_limit = "256"]

//! Independent Meow candidate; the existing Android core is not switched here.
pub mod runtime;
mod startup_diagnostic;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
pub mod transport_tasks;
pub mod capabilities;
pub mod config_validation;
mod surge_modules;
pub mod api;
pub mod control;
pub mod routed_probe;
pub mod providers;
#[cfg(unix)]
pub mod packet_fd;
pub mod runtime_plan;
pub mod resource_roots;
pub mod request_policies;
pub mod probe_policy;
pub mod host_policies;
pub mod process_policy;
pub mod process_policies;
pub mod statistics_policy;
pub mod statistics_policies;
pub mod network_policy;
pub mod user_controller;
pub mod tcp_dns;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
pub mod network_context;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
pub mod tun_driver;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
pub mod physical_dns;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
pub mod tunnel_packets;
pub mod flow_owner;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
pub mod owned_runtime;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
mod network_api;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
mod geo_reload;
#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
mod meow_jni;
mod script_engine;
mod script_jni;

pub use runtime::{Failure, Phase, Registry, Session, Snapshot, StartOptions};

#[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
pub mod resource_fetch;

pub mod selection_cache;
