fn main() {
    let core_sha256 = std::env::var("CORE_SHA256").unwrap_or_default();
    let core_name = std::env::var("CORE_NAME").unwrap_or_else(|_| "FlClashCore.exe".to_string());
    println!("cargo:rustc-env=CORE_SHA256={}", core_sha256);
    println!("cargo:rustc-env=CORE_NAME={}", core_name);
    let core_library = std::env::var("CORE_LIBRARY").unwrap_or_default();
    println!("cargo:rustc-env=CORE_LIBRARY={}", core_library);
    println!("cargo:rerun-if-env-changed=CORE_LIBRARY");
    println!("cargo:rerun-if-env-changed=CORE_SHA256");
    println!("cargo:rerun-if-env-changed=CORE_NAME");
    println!("cargo:rerun-if-env-changed=AEROVE_DESKTOP_PREVIEW");

    println!("cargo:rerun-if-changed=names.txt");
    let names = std::fs::read_to_string("names.txt").expect("names.txt");
    let preview = std::env::var("AEROVE_DESKTOP_PREVIEW").as_deref() == Ok("true");
    for line in names.lines() {
        let (name, stable) = line.split_once('=').expect("NAME=value in names.txt");
        let value = match (preview, name) {
            (true, "HELPER_SERVICE_NAME") => "AEROVEConcordPreviewHelperService",
            (true, "HELPER_PORT_KEY") => {
                r"SYSTEM\CurrentControlSet\Services\AEROVEConcordPreviewHelperService\Runtime"
            }
            (true, "HELPER_UNIT_PATH") => {
                "/etc/systemd/system/aerove-concord-preview-helper.service"
            }
            (true, "HELPER_SOCKET_PATH") => "/run/aerove-concord-preview/helper.sock",
            _ => stable,
        };
        println!("cargo:rustc-env={name}={value}");
    }
}
