//! Where the program keeps what must not leave this computer.
//!
//! macOS lets a program without a paid Apple signature read a keychain item without a question only while it is the very
//! same build that made the item. After an update it shows a dialog that asks for the Mac's password. So on a Mac:
//! - the signing key and the data for the anisette servers are files that only this user can open;
//! - the Apple ID password stays in the keychain, in an item of this build. The next build deletes it unread and the
//!   person signs in once more.
//!
//! Windows does not tell builds apart, everything is in its Credential Manager.

use std::path::{Path, PathBuf};

use isideload::util::{keyring_storage::KeyringStorage, storage::SideloadingStorage};
use rootcause::{Report, prelude::ResultExt};
use sha2::{Digest, Sha256};
use tauri::{AppHandle, Manager};

use crate::{
    errors::{AppError, Result},
    settings::{self, Settings},
};

const KEYCHAIN: &str = "AstraGram Installer";

struct Files(PathBuf);

impl Files {
    /// Keys are "anisette_state" and "<hash>/key".
    fn path(&self, key: &str) -> PathBuf {
        self.0.join(key.replace('/', "-"))
    }
}

fn write_private(path: &Path, value: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    // A half-written signing key would cost the certificate, so the old file stays until the new one is complete.
    let new = path.with_extension("new");
    let _ = std::fs::remove_file(&new);
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    let mut file = options.open(&new)?;
    file.write_all(value)?;
    file.sync_all()?;
    std::fs::rename(new, path)
}

impl SideloadingStorage for Files {
    fn store(&self, key: &str, value: &str) -> std::result::Result<(), Report> {
        Ok(write_private(&self.path(key), value.as_bytes()).context("could not write a private file")?)
    }

    fn retrieve(&self, key: &str) -> std::result::Result<Option<String>, Report> {
        match std::fs::read_to_string(self.path(key)) {
            Ok(value) => Ok(Some(value)),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e).context("could not read a private file")?,
        }
    }

    fn delete(&self, key: &str) -> std::result::Result<bool, Report> {
        match std::fs::remove_file(self.path(key)) {
            Ok(()) => Ok(true),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(false),
            Err(e) => Err(e).context("could not delete a private file")?,
        }
    }
}

pub fn storage(app: &AppHandle) -> Result<Box<dyn SideloadingStorage>> {
    if cfg!(windows) {
        return Ok(Box::new(KeyringStorage::new(KEYCHAIN.to_string())));
    }
    let dir = app.path().app_config_dir().map_err(|e| AppError::new("files", e))?;
    Ok(Box::new(Files(dir.join("private"))))
}

/// The name isideload stores the signing key of an Apple ID under.
pub fn key_name(email: &str) -> String {
    format!("{}/key", hex::encode(Sha256::digest(email)))
}

/// Deletes everything the program has put on this computer. The certificate stays at Apple.
pub fn erase(app: &AppHandle) -> Result<()> {
    let settings = settings::load(app);
    if let Some(email) = &settings.email {
        forget_password(app, email)?;
    }
    let storage = storage(app)?;
    for key in settings.keys.iter().map(String::as_str).chain([isideload::anisette::remote_v3::ANISETTE_STATE_KEY]) {
        storage.delete(key)?;
    }
    let files = |e: std::io::Error| AppError::new("files", e);
    let paths = app.path();
    for dir in [paths.app_config_dir().map(|d| d.join("private")), paths.app_cache_dir().map(|d| d.join("ipa"))] {
        match std::fs::remove_dir_all(dir.map_err(|e| AppError::new("files", e))?) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(files(e)),
            _ => {}
        }
    }
    // The log in use stays open until the program quits, so it is emptied too.
    for log in paths.app_log_dir().ok().and_then(|d| std::fs::read_dir(d).ok()).into_iter().flatten().flatten() {
        std::fs::File::create(log.path()).map_err(files)?;
        let _ = std::fs::remove_file(log.path());
    }
    settings::update(app, |s| *s = Settings { language: s.language.clone(), ..Settings::default() })?;
    Ok(())
}

/// Differs between builds on a Mac, never on Windows.
fn service() -> Result<&'static str> {
    static SERVICE: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    if let Some(service) = SERVICE.get() {
        return Ok(service);
    }
    let service = if cfg!(target_os = "macos") {
        let program = std::env::current_exe().and_then(std::fs::read).map_err(|e| AppError::new("files", e))?;
        format!("{KEYCHAIN} {}", &hex::encode(Sha256::digest(program))[..12])
    } else {
        KEYCHAIN.to_string()
    };
    Ok(SERVICE.get_or_init(|| service))
}

fn entry(email: &str) -> Result<keyring::Entry> {
    keyring::Entry::new(service()?, &format!("password:{email}")).map_err(|e| AppError::new("keychain", format!("{e:?}")))
}

pub fn save_password(app: &AppHandle, email: &str, password: &str) -> Result<()> {
    entry(email)?.set_password(password).map_err(|e| AppError::new("keychain", format!("{e:?}")))?;
    let service = service()?.to_string();
    settings::update(app, |s| s.password_in = Some(service))?;
    Ok(())
}

/// Does not touch the keychain when this program has nothing there.
pub fn forget_password(app: &AppHandle, email: &str) -> Result<()> {
    if settings::load(app).password_in.is_none() {
        return Ok(());
    }
    match entry(email)?.delete_credential() {
        Ok(()) | Err(keyring::Error::NoEntry) => {}
        Err(e) => return Err(AppError::new("keychain", format!("{e:?}"))),
    }
    settings::update(app, |s| s.password_in = None)?;
    Ok(())
}

pub fn password(app: &AppHandle, email: &str) -> Result<String> {
    if settings::load(app).password_in.is_none() {
        return Err(AppError::new("not_signed_in", "no saved password"));
    }
    match entry(email)?.get_password() {
        Ok(password) => Ok(password),
        Err(keyring::Error::NoEntry) => Err(AppError::new("not_signed_in", "no saved password")),
        Err(e) => Err(AppError::new("keychain", format!("{e:?}"))),
    }
}

/// Run at the start. Without a saved password the person signs in anew. After an update on a Mac that is so too, and the
/// password the previous build saved is deleted.
pub fn at_start(app: &AppHandle) -> Result<()> {
    let settings = settings::load(app);
    let Some(old) = settings.password_in else {
        settings::update(app, |s| s.email = None)?;
        return Ok(());
    };
    if old == service()? {
        return Ok(());
    }
    // The system's own tool deletes an item without reading it, so there is no dialog.
    if let Some(email) = &settings.email {
        let deleted = std::process::Command::new("/usr/bin/security")
            .args(["delete-generic-password", "-s", &old, "-a", &format!("password:{email}")])
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status();
        tracing::info!("the password of the previous build: {deleted:?}");
    }
    settings::update(app, |s| {
        s.email = None;
        s.password_in = None;
    })?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_name_is_the_one_isideload_uses() {
        let hash = "973dfe463ec85785f5f95af5ba3906eedb2d931c24e69824a89ea65dba4e813b";
        assert_eq!(key_name("test@example.com"), format!("{hash}/key"));
    }

    #[test]
    fn private_files_keep_what_they_are_given_and_only_for_this_user() {
        let dir = std::env::temp_dir().join(format!("astragram-{}", uuid::Uuid::new_v4()));
        let files = Files(dir.join("private"));
        assert_eq!(files.retrieve_data("ab/key").unwrap(), None);
        assert!(!files.delete("ab/key").unwrap());
        files.store_data("ab/key", &[0, 255, 7]).unwrap();
        files.store_data("ab/key", &[1, 2]).unwrap();
        assert_eq!(files.retrieve_data("ab/key").unwrap(), Some(vec![1, 2]));
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(std::fs::metadata(files.path("ab/key")).unwrap().permissions().mode() & 0o777, 0o600);
        }
        assert!(files.delete("ab/key").unwrap());
        assert_eq!(files.retrieve_data("ab/key").unwrap(), None);
        std::fs::remove_dir_all(dir).unwrap();
    }
}
