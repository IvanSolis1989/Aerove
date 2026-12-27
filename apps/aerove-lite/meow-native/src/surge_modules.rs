//! Lite admits Surge modules as routing rules. Only sealed inline snapshots reach Meow's runtime.

use serde_yaml::{Mapping, Value};
use std::collections::{BTreeMap, BTreeSet};

const MAX_MODULES: usize = 128;

pub(crate) fn validate_source(root: &mut Value) -> Result<(), String> {
    validate(root, false)?;
    remove_omitted_defaults(root);
    Ok(())
}

pub(crate) fn validate_prepared(root: &mut Value) -> Result<(), String> {
    validate(root, true)?;
    remove_omitted_defaults(root);
    if let Some(modules) = root.get_mut("module").and_then(Value::as_sequence_mut) {
        // Disabled external declarations are saved by the source owner. The native
        // runtime keeps neither paths nor URLs, even for inactive declarations.
        modules.retain(|entry| entry.get("type").and_then(Value::as_str) == Some("inline"));
    }
    Ok(())
}

fn remove_omitted_defaults(root: &mut Value) {
    if let Some(modules) = root.get_mut("module").and_then(Value::as_sequence_mut) {
        for source in modules.iter_mut().filter_map(Value::as_mapping_mut) {
            if source.get("interval").is_some_and(Value::is_null) {
                source.remove("interval");
            }
            if source.get("arguments").and_then(Value::as_mapping).is_some_and(Mapping::is_empty) {
                source.remove("arguments");
            }
        }
    }
}

fn validate(root: &mut Value, prepared: bool) -> Result<(), String> {
    let Some(root) = root.as_mapping_mut() else { return Ok(()); };
    for key in ["mitm", "surge-mitm", "script", "surge-scripts"] {
        if root.contains_key(key) {
            return Err(format!("$.{key}: Lite accepts only Surge routing rules; HTTPS interception and HTTP scripts are unavailable"));
        }
    }
    if let Some(alias) = root.remove("surge-modules") {
        if root.contains_key("module") {
            return Err("$.surge-modules: duplicate alias for $.module".into());
        }
        root.insert(Value::String("module".into()), alias);
    }
    let Some(modules) = root.get("module") else { return Ok(()); };
    if let Some(block) = modules.as_str() {
        if prepared {
            return Err("$.module: expected inline snapshots of the [Module] URL list".into());
        }
        let mut lines = block.lines().enumerate().map(|(index, line)| (index + 1, line.trim()))
            .filter(|(_, line)| !line.is_empty() && !line.starts_with(['#', ';']) && !line.starts_with("//"));
        if !lines.next().is_some_and(|(_, line)| line.eq_ignore_ascii_case("[Module]")) {
            return Err("$.module: expected a [Module] URL list".into());
        }
        for (index, (line, url)) in lines.enumerate() {
            if index >= MAX_MODULES { return Err(format!("$.module: expected at most {MAX_MODULES} Surge sources")); }
            validate_url(url, &format!("$.module line {line}"))?;
        }
        return Ok(());
    }
    let modules = modules.as_sequence().ok_or("$.module: expected a list of named Surge sources")?;
    if modules.len() > MAX_MODULES {
        return Err(format!("$.module: expected at most {MAX_MODULES} Surge sources"));
    }
    let mut names = BTreeSet::new();
    for (index, entry) in modules.iter().enumerate() {
        let field = format!("$.module[{index}]");
        if let Some(url) = entry.as_str() {
            if prepared {
                return Err(format!("{field}: expected an inline snapshot of the HTTPS module"));
            }
            validate_url(url, &field)?;
            continue;
        }
        let entry = entry.as_mapping().ok_or_else(|| format!("{field}: expected a named Surge source"))?;
        let name = text(entry, "name", &field)?;
        if name.trim().is_empty() || name.chars().any(char::is_control) || !names.insert(name) {
            return Err(format!("{field}.name: empty, invalid or duplicate module name"));
        }
        let kind = text(entry, "type", &field)?;
        let source_key = match kind {
            "file" => "path",
            "inline" => "content",
            "http" => "url",
            _ => return Err(format!("{field}.type: expected a named inline, file or HTTPS module")),
        };
        for key in entry.keys() {
            let key = key.as_str().ok_or_else(|| format!("{field}: expected a string field name"))?;
            let permitted = matches!(key, "type" | "name" | "enabled" | "arguments")
                || key == source_key || (kind == "http" && key == "interval");
            if !permitted {
                return Err(format!("{field}.{key}: unknown field for {kind} module"));
            }
        }
        let enabled = match entry.get("enabled") {
            None => true,
            Some(value) => value.as_bool().ok_or_else(|| format!("{field}.enabled: expected a boolean"))?,
        };
        let arguments = match entry.get("arguments") {
            Some(value) => serde_yaml::from_value::<BTreeMap<String, String>>(value.clone())
                .map_err(|_| format!("{field}.arguments: expected string names and values"))?,
            None => BTreeMap::new(),
        };
        let source = text(entry, source_key, &field)?;
        if prepared && kind != "inline" && enabled {
            return Err(format!("{field}.{source_key}: expected an inline snapshot from the authorized resource generation"));
        }
        match kind {
            "file" => {
                if source.is_empty() || source.contains(['\\', ':', '\0']) || !source.ends_with(".sgmodule")
                    || source.chars().any(char::is_control) || source.split('/').any(|part| matches!(part, "" | "." | ".."))
                {
                    return Err(format!("{field}.path: expected a relative .sgmodule path inside the profile imports"));
                }
            }
            "http" => {
                validate_url(source, &format!("{field}.url"))?;
                if entry.get("interval").is_some_and(|value| !value.is_null() && value.as_u64().is_none_or(|seconds| seconds > 315_360_000)) {
                    return Err(format!("{field}.interval: expected 0 through 315360000 seconds"));
                }
            }
            "inline" if enabled => validate_rules(source, &arguments, &field)?,
            _ => {}
        }
    }
    Ok(())
}

fn validate_url(source: &str, field: &str) -> Result<(), String> {
    let authority = source.split_once("://").map(|(_, rest)| rest.split(['/', '?', '#']).next().unwrap_or_default());
    let valid = authority.is_some_and(|value| !value.is_empty() && !value.contains('@'))
        && !source.chars().any(|ch| ch == '\\' || ch.is_whitespace() || ch.is_control())
        && url::Url::parse(source).is_ok_and(|url| url.scheme() == "https" && url.has_host() && url.fragment().is_none());
    if valid {
        Ok(())
    } else {
        Err(format!("{field}: expected an HTTPS URL without embedded credentials or fragment"))
    }
}

fn text<'a>(entry: &'a Mapping, key: &str, field: &str) -> Result<&'a str, String> {
    entry.get(key).and_then(Value::as_str).ok_or_else(|| format!("{field}.{key}: expected a string"))
}

fn validate_rules(source: &str, arguments: &BTreeMap<String, String>, field: &str) -> Result<(), String> {
    // The upstream parser retains nonempty HTTPS/script sections but drops empty ones.
    for (index, line) in source.trim_start_matches('\u{feff}').lines().enumerate() {
        let section = line.trim().strip_prefix('[').and_then(|line| line.strip_suffix(']')).map(str::trim);
        if section.is_some_and(|section| ["Script", "MITM", "Header Rewrite"].iter()
            .any(|key| section.eq_ignore_ascii_case(key)))
        {
            return Err(format!("{field}.content: line {}: only Surge [Rule] sections are available in Lite", index + 1));
        }
    }
    let module = meow_module::parse(source, arguments, "android").map_err(|cause| format!("{field}.content: {cause:#}"))?;
    if module.platform_mismatch {
        return Err(format!("{field}.content: module requirements exclude Android"));
    }
    if let Some((line, section)) = module.ignored_sections.first() {
        return Err(format!("{field}.content: line {line}: unsupported section [{section}]"));
    }
    if module.rules.is_empty() {
        return Err(format!("{field}.content: enabled module has no routing rules applicable to Android"));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn admits_local_declarations_but_only_inline_runtime_snapshots() {
        let mut local = serde_yaml::from_str("surge-modules: [{name: Office, type: file, path: modules/office.sgmodule}]").unwrap();
        validate_source(&mut local).unwrap();
        assert!(local.get("surge-modules").is_none());
        assert!(validate_prepared(&mut local).unwrap_err().contains("authorized resource generation"));

        let mut inline = serde_yaml::from_str("module:\n- name: Office\n  type: inline\n  arguments: {policy: REJECT}\n  content: |\n    #!system=Android\n    #!arguments=policy:DIRECT\n    [Rule]\n    DOMAIN,synthetic.test,{{{policy}}}\n").unwrap();
        validate_prepared(&mut inline).unwrap();
        let mut local_escape = serde_yaml::from_str("module: [{name: Office, type: file, path: ../external.sgmodule}]").unwrap();
        assert!(validate_source(&mut local_escape).unwrap_err().contains("$.module[0].path"));
    }

    #[test]
    fn validates_https_shorthand_without_fetching_and_prunes_disabled_external_sources() {
        for source in [
            "module: ['https://example.invalid/rules.sgmodule']",
            "module: |\n  [Module]\n  # comment\n  https://example.invalid/rules.sgmodule\n",
        ] {
            let mut yaml = serde_yaml::from_str(source).unwrap();
            validate_source(&mut yaml).unwrap();
            assert!(validate_prepared(&mut yaml).unwrap_err().contains("inline snapshot"));
        }
        let mut yaml = serde_yaml::from_str("module: [{type: http, name: Off, enabled: false, url: 'https://example.invalid/disabled.sgmodule'}, {type: file, name: Missing, enabled: false, path: missing.sgmodule}]").unwrap();
        validate_prepared(&mut yaml).unwrap();
        assert!(yaml.get("module").unwrap().as_sequence().unwrap().is_empty());
        for url in ["http://example.invalid/a", "https://name@example.invalid/a", "https://example.invalid/a#fragment"] {
            let mut yaml = serde_yaml::to_value(serde_json::json!({"module": [url]})).unwrap();
            assert!(validate_source(&mut yaml).unwrap_err().starts_with("$.module[0]"));
        }
        let mut optional = serde_yaml::from_str("module: [{type: http, name: Default, url: 'https://example.invalid/rules.sgmodule', interval: null, arguments: {}}]").unwrap();
        validate_source(&mut optional).unwrap();
        let source = &optional.get("module").unwrap().as_sequence().unwrap()[0];
        assert!(source.get("interval").is_none());
        assert!(source.get("arguments").is_none());
    }

    #[test]
    fn fixed_core_keeps_rule_precedence_and_base_edit_indices() {
        let mut yaml = serde_yaml::from_str("module:\n- name: First\n  type: inline\n  content: '[Rule]\n\n    DOMAIN,synthetic.test,REJECT'\n- name: Second\n  type: inline\n  content: '[Rule]\n\n    DOMAIN,synthetic.test,DIRECT'\nrules: ['MATCH,DIRECT']\n").unwrap();
        validate_prepared(&mut yaml).unwrap();
        let raw = meow_config::parse_raw_yaml(&serde_yaml::to_string(&yaml).unwrap()).unwrap();
        let result = meow_config::rebuild_from_raw(&raw).unwrap();
        assert_eq!(result.rules.iter().map(|rule| rule.adapter()).collect::<Vec<_>>(), ["REJECT", "DIRECT", "DIRECT"]);
        assert_eq!(result.rules[0].payload(), "synthetic.test");
        let prepared = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap().block_on(async {
            let mut prepared = raw.clone();
            meow_config::surge_modules::prepare(&mut prepared, None).await.unwrap();
            prepared
        });
        assert!(prepared.base_rule_index(0, 3).is_err());
        assert_eq!(prepared.base_rule_index(2, 3).unwrap(), 0);
        assert_eq!(prepared.rules.unwrap(), ["MATCH,DIRECT"]);
        let invalid = serde_yaml::to_string(&yaml).unwrap().replace("synthetic.test,REJECT", "synthetic.test,ABSENT");
        let invalid = meow_config::parse_raw_yaml(&invalid).unwrap();
        assert!(meow_config::rebuild_from_raw(&invalid).err().unwrap().to_string().contains("unknown policy 'ABSENT'"));
    }

    #[test]
    fn rejects_inert_or_unsupported_features_with_a_location() {
        for (content, reason) in [
            ("[Rule]\n[Script]", "line 2"),
            ("[MITM]", "line 1"),
            ("[Header Rewrite]", "line 1"),
            ("[URL Rewrite]", "line 1"),
            ("#!system=iOS\n[Rule]", "exclude Android"),
            ("[Rule]\n# empty response", "no routing rules applicable to Android"),
            ("[Rule]\nDOMAIN,test.invalid,{{{undefined}}}", "line 2"),
        ] {
            let mut config = serde_yaml::to_value(serde_json::json!({"module":[{"name":"synthetic","type":"inline","content":content}]})).unwrap();
            let error = validate_prepared(&mut config).unwrap_err();
            assert!(error.starts_with("$.module[0].content"), "{error}");
            assert!(error.contains(reason), "{error}");
        }
        for field in ["mitm", "surge-mitm", "script", "surge-scripts"] {
            let mut config = serde_yaml::from_str(&format!("{field}: []")).unwrap();
            assert!(validate_source(&mut config).unwrap_err().starts_with(&format!("$.{field}")));
        }
    }
}
