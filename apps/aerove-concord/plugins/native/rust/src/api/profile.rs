use anyhow::Result;

pub fn compose_profile(
    home: String,
    recipe: String,
    document: bool,
    output: Option<String>,
) -> Result<String> {
    crate::profile::compose_profile(home, recipe, document, output)
}

pub fn decrypt_profile(home: String, path: String, key: String) -> Result<String> {
    crate::profile::decrypt_profile(home, path, key)
}

pub fn convert_profile_subscription(home: String, path: String) -> Result<String> {
    crate::profile::convert_profile_subscription(home, path)
}

pub fn clear_profile_providers(home: String, profile_id: i64) -> Result<()> {
    crate::profile::clear_profile_providers(home, profile_id)
}
