//! What the program remembers between launches. No password here: that one is in the system keychain.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Manager};

use crate::errors::{AppError, Result};

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Settings {
    pub email: Option<String>,
    /// The keychain item that holds the password, see `secrets.rs`.
    pub password_in: Option<String>,
    /// The phone whose signature is kept fresh.
    pub udid: Option<String>,
    pub auto_renew: bool,
    /// The build this program put on that phone. Another one there came from AltStore, Xcode or the like.
    pub installed_build: Option<u64>,
    /// When the signature ends, as last seen on the phone. Seconds since 1970.
    pub expires: Option<u64>,
    /// Of `ui/text/`, for the notifications and the tray menu, which the page does not write: `words.rs`.
    pub language: String,
    /// Names of the signing keys in the storage, one for each Apple ID, so that they can be erased after a sign-out too.
    pub keys: Vec<String>,
}

fn path(app: &AppHandle) -> Result<PathBuf> {
    let dir = app.path().app_config_dir().map_err(|e| AppError::new("files", e))?;
    std::fs::create_dir_all(&dir).map_err(|e| AppError::new("files", e))?;
    Ok(dir.join("settings.json"))
}

pub fn load(app: &AppHandle) -> Settings {
    path(app)
        .ok()
        .and_then(|path| std::fs::read(path).ok())
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default()
}

pub fn update(app: &AppHandle, change: impl FnOnce(&mut Settings)) -> Result<Settings> {
    static LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut settings = load(app);
    change(&mut settings);
    let bytes = serde_json::to_vec_pretty(&settings).map_err(|e| AppError::new("files", e))?;
    std::fs::write(path(app)?, bytes).map_err(|e| AppError::new("files", e))?;
    Ok(settings)
}
