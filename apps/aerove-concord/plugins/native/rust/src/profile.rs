use std::{cell::RefCell, io, path::Path, rc::Rc};

use anyhow::{anyhow, Result};
use concord_compose::{compose, project, Console, Host, Recipe};
use concord_config::{crypt, share_link, RawConfig};
use concord_platform::HomeDir;
use serde_json::json;
use sha2::{Digest, Sha256};

const INPUT_LIMIT: u64 = 128 * 1024 * 1024;

struct ProfileHost {
    home: HomeDir,
    logs: Rc<RefCell<Vec<(String, String)>>>,
}

impl Host for ProfileHost {
    fn read(&self, path: &str) -> io::Result<Vec<u8>> {
        self.home
            .read_caller(self.home.root().join(path), INPUT_LIMIT)
    }

    fn kept(&self, slot: &str) -> Option<Vec<u8>> {
        self.home.read_bounded(slot, INPUT_LIMIT).ok()
    }

    fn keep(&self, slot: &str, text: &str) {
        if let Some(parent) = Path::new(slot).parent() {
            if self.home.create_dir_all(parent).is_ok() {
                let _ = self.home.write_private(slot, text.as_bytes());
            }
        }
    }

    fn build(&self) -> &str {
        "aerove-concord-c6d556a1"
    }

    fn console(&self, _: &str) -> Console {
        let logs = Rc::clone(&self.logs);
        Box::new(move |level, message| {
            let mut logs = logs.borrow_mut();
            if logs.len() < 256 {
                logs.push((format!("{level:?}"), message.to_owned()));
            }
        })
    }
}

fn on_profile_stack<T: Send + 'static>(
    action: impl FnOnce() -> Result<T> + Send + 'static,
) -> Result<T> {
    std::thread::Builder::new()
        .name("aerove-profile".into())
        .stack_size(32 << 20)
        .spawn(action)?
        .join()
        .map_err(|_| anyhow!("profile worker terminated"))?
}

pub(crate) fn compose_profile(
    home: String,
    recipe: String,
    document: bool,
    output: Option<String>,
) -> Result<String> {
    on_profile_stack(move || {
        let host = ProfileHost {
            home: HomeDir::new(home),
            logs: Rc::default(),
        };
        let recipe = Recipe::from_value(serde_json::from_str(&recipe)?)?;
        let made = match compose(&host, &recipe) {
            Ok(made) => made,
            Err(error) => {
                return Ok(json!({
                    "rejected": error.to_string(),
                    "reason": error.stage.code(),
                })
                .to_string());
            }
        };
        let projection = project(&made.document, &[]);
        let text = made.document.to_text();
        let parsed = RawConfig::from_document(made.document);
        let valid = parsed.is_ok();
        if document || output.is_some() {
            if let Err(error) = parsed {
                return Ok(json!({
                    "rejected": error.to_string(),
                    "reason": "compose_load",
                })
                .to_string());
            }
        }
        if let Some(path) = &output {
            if let Some(parent) = Path::new(path).parent() {
                host.home.create_dir_all(parent)?;
            }
            host.home.write_private(path, text.as_bytes())?;
        }
        let rows = |outbounds: Vec<concord_config::ProfileOutbound>| {
            outbounds
                .into_iter()
                .map(|entry| json!({ "name": entry.name, "type": entry.kind }))
                .collect::<Vec<_>>()
        };
        Ok(json!({
            "proxies": rows(projection.proxies),
            "proxyGroups": rows(projection.proxy_groups),
            "rules": projection.rules,
            "matchRules": projection.match_rules,
            "report": { "inbounds": made.inbounds },
            "digest": valid.then(|| hex::encode(Sha256::digest(text.as_bytes()))),
            "document": (document && output.is_none()).then_some(text),
            "logs": *host.logs.borrow(),
        })
        .to_string())
    })
}

pub(crate) fn decrypt_profile(home: String, path: String, key: String) -> Result<String> {
    on_profile_stack(move || {
        let home = HomeDir::new(home);
        let encrypted = home.read_caller(home.root().join(path), INPUT_LIMIT)?;
        let bytes = crypt::decrypt_bytes_bounded(&encrypted, &[key.as_str()], INPUT_LIMIT)?;
        Ok(String::from_utf8_lossy(&bytes).into_owned())
    })
}

pub(crate) fn convert_profile_subscription(home: String, path: String) -> Result<String> {
    on_profile_stack(move || {
        let home = HomeDir::new(home);
        let source = home.read_caller(home.root().join(path), INPUT_LIMIT)?;
        let proxies = share_link::decode_subscription_bytes(&source)?;
        Ok(serde_json::to_string(&proxies)?)
    })
}

pub(crate) fn clear_profile_providers(home: String, profile_id: i64) -> Result<()> {
    if profile_id <= 0 {
        anyhow::bail!("invalid profile id");
    }
    let home = HomeDir::new(home);
    let root = Path::new("profiles").join("providers");
    home.remove_dir_confined(root.join(profile_id.to_string()))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::compose_profile;
    use serde_json::{json, Value};
    use sha2::{Digest, Sha256};
    use std::fs;

    #[test]
    fn compiled_profile_matches_preview_and_bad_script_cannot_replace_it() {
        let dir = tempfile::tempdir().unwrap();
        let home = dir.path().to_string_lossy().into_owned();
        fs::write(
            dir.path().join("source.json"),
            json!({"proxies": [{"name": "US fixture", "type": "socks5",
                "server": "192.0.2.10", "port": 1080, "udp": true}]})
            .to_string(),
        )
        .unwrap();
        let script = dir.path().join("script.js");
        fs::write(
            &script,
            include_bytes!("../../../../assets/data/smart-config-kit-concord.js"),
        )
        .unwrap();
        let recipe =
            json!({"source": {"path": "source.json", "system": false}, "script": "script.js"})
                .to_string();
        let preview: Value = serde_json::from_str(
            &compose_profile(home.clone(), recipe.clone(), true, None).unwrap(),
        )
        .unwrap();
        let output = dir.path().join("prepared/config.yaml");
        let output_path = output.to_string_lossy().into_owned();
        let compiled: Value = serde_json::from_str(
            &compose_profile(
                home.clone(),
                recipe.clone(),
                false,
                Some(output_path.clone()),
            )
            .unwrap(),
        )
        .unwrap();
        let saved = fs::read_to_string(&output).unwrap();
        assert_eq!(preview["document"], saved);
        assert_eq!(preview["digest"], compiled["digest"]);
        assert_eq!(
            compiled["digest"],
            hex::encode(Sha256::digest(saved.as_bytes()))
        );
        assert!(saved.contains("♻️ 全球自动"));
        assert!(saved.contains("🛰️ ZeroTier 根节点"));
        fs::write(
            &script,
            "function main() { throw new Error('probe error') }",
        )
        .unwrap();
        let refused: Value =
            serde_json::from_str(&compose_profile(home, recipe, false, Some(output_path)).unwrap())
                .unwrap();
        assert_eq!(refused["reason"], "compose_script");
        assert!(refused["rejected"]
            .as_str()
            .unwrap()
            .contains("probe error"));
        assert_eq!(fs::read_to_string(output).unwrap(), saved);
    }
}
