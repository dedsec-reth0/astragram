//! Signs in to Apple. The password goes only to Apple, and stays in this computer's keychain when the person asks
//! for the signature to be renewed.

use std::time::{Duration, Instant};

use futures::FutureExt;
use isideload::{
    anisette::{
        AnisetteClientInfo,
        remote_v3::{ANISETTE_STATE_KEY, RemoteV3AnisetteProvider},
    },
    auth::apple_account::{AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse},
    dev::{certificates::DevelopmentCertificate, developer_session::DeveloperSession},
    sideload::{
        SideloaderBuilder,
        builder::{ExtensionsBehavior, ExtensionsBehaviorSelection, MaxCertsBehavior},
        sideloader::Sideloader,
    },
    util::{
        callbacks::{ExtensionsBehaviorCallbackBox, MaxCertsCallbackBox},
        keyring_storage::KeyringStorage,
        storage::SideloadingStorage,
    },
};
use serde::Serialize;
use tauri::{AppHandle, Emitter, Manager};
use tokio::sync::oneshot;

use crate::{
    app::State,
    errors::{AppError, Result},
};

const KEYCHAIN: &str = "AstraGram Installer";
/// Volunteers' servers that make the "this is a Mac" data Apple wants with a sign-in. They never see the Apple ID.
const ANISETTE_SERVERS: [&str; 3] = ["https://mac-ani.jkcoxson.com", "https://ani.iloader.app", "https://new.ani.sidestore.io"];
const ANSWER_TIME: Duration = Duration::from_secs(300);
/// Apple's token outlives this. A renewal days later signs in anew.
const SESSION_TIME: Duration = Duration::from_secs(3600);

pub struct Session {
    pub sideloader: Sideloader<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>,
    since: Instant,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct Certificate {
    serial: String,
    machine: Option<String>,
}

fn storage() -> Box<dyn SideloadingStorage> {
    Box::new(KeyringStorage::new(KEYCHAIN.to_string()))
}

fn password_entry(email: &str) -> Result<keyring::Entry> {
    keyring::Entry::new(KEYCHAIN, &format!("password:{email}")).map_err(|e| AppError::new("keychain", format!("{e:?}")))
}

pub fn save_password(email: &str, password: &str) -> Result<()> {
    password_entry(email)?.set_password(password).map_err(|e| AppError::new("keychain", format!("{e:?}")))
}

pub fn forget_password(email: &str) -> Result<()> {
    match password_entry(email)?.delete_credential() {
        Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
        Err(e) => Err(AppError::new("keychain", format!("{e:?}"))),
    }
}

fn saved_password(email: &str) -> Result<String> {
    match password_entry(email)?.get_password() {
        Ok(password) => Ok(password),
        Err(keyring::Error::NoEntry) => Err(AppError::new("not_signed_in", "no saved password")),
        Err(e) => Err(AppError::new("keychain", format!("{e:?}"))),
    }
}

fn anisette(server: &str, storage: Box<dyn SideloadingStorage>) -> Result<RemoteV3AnisetteProvider> {
    // The values iloader 2.4.8 signs in with since Apple began to refuse older ones on 25 December 2026.
    let client = AnisetteClientInfo {
        client_info: "<MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>".to_string(),
        user_agent: "akd/1.0 CFNetwork/3896.200.61 Darwin/27.2.0".to_string(),
    };
    Ok(RemoteV3AnisetteProvider::new(server, storage, "0".to_string())?.set_client_info_override(Some(client)))
}

/// `interactive` is false in the background, where nobody is there to type a code.
async fn sign_in_through(app: &AppHandle, server: &str, email: &str, password: &str, interactive: bool) -> Result<Session> {
    let ask_code = {
        let app = app.clone();
        move |params: TwoFactorCallbackParams| {
            let app = app.clone();
            async move {
                if !interactive {
                    return Ok(TwoFactorCallbackResponse::Abort);
                }
                let (sender, receiver) = oneshot::channel();
                *app.state::<State>().code.lock().unwrap() = Some(sender);
                app.emit("ask-code", params)?;
                match tokio::time::timeout(ANSWER_TIME, receiver).await {
                    Ok(Ok(answer)) => Ok(answer),
                    _ => Ok(TwoFactorCallbackResponse::Abort),
                }
            }
            .boxed()
        }
    };

    let anisette = anisette(server, storage())?;
    let mut account = AppleAccount::builder(email).anisette_provider(anisette).login(password, Box::new(ask_code)).await?;
    let developer = DeveloperSession::from_account(&mut account).await?;

    let ask_certificates: MaxCertsCallbackBox = {
        let app = app.clone();
        Box::new(move |certificates: Vec<DevelopmentCertificate>| {
            let app = app.clone();
            Box::pin(async move {
                if !interactive {
                    return Ok(None);
                }
                let certificates: Vec<Certificate> = certificates
                    .into_iter()
                    .filter_map(|c| Some(Certificate { serial: c.serial_number?, machine: c.machine_name.or(c.name) }))
                    .collect();
                let (sender, receiver) = oneshot::channel();
                *app.state::<State>().certificates.lock().unwrap() = Some(sender);
                app.emit("ask-certificates", certificates)?;
                Ok(tokio::time::timeout(ANSWER_TIME, receiver).await.ok().and_then(|r| r.ok()).flatten())
            })
        })
    };

    let sideloader = SideloaderBuilder::new(developer, email.to_string())
        .machine_name(KEYCHAIN.to_string())
        .storage(storage())
        .extensions_behavior(ExtensionsBehaviorSelection::Fixed(ExtensionsBehavior::ReuseMain))
        .max_certs_behavior(MaxCertsBehavior::Prompt(ask_certificates))
        .build();
    Ok(Session { sideloader, since: Instant::now() })
}

/// Tries the next server only when the server failed. A refused password is never sent twice, or Apple locks the account.
pub async fn sign_in(app: &AppHandle, email: &str, password: &str, interactive: bool) -> Result<Session> {
    let mut last = AppError::new("anisette", "no server");
    let mut reset = false;
    let mut servers = ANISETTE_SERVERS.iter();
    let mut server = servers.next();
    while let Some(url) = server {
        match sign_in_through(app, url, email, password, interactive).await {
            Ok(session) => return Ok(session),
            // Apple no longer accepts this computer's made-up Mac: make a new one, once.
            Err(e) if e.kind == "anisette_state" && !reset => {
                reset = true;
                storage().delete(ANISETTE_STATE_KEY)?;
                last = e;
            }
            Err(e) if e.kind == "anisette" => {
                tracing::warn!("anisette server {url} failed: {}", e.details);
                server = servers.next();
                last = e;
            }
            Err(e) => return Err(e),
        }
    }
    Err(last)
}

/// The session in `slot` if it is still good, or a new one from the saved password.
pub async fn session<'a>(app: &AppHandle, slot: &'a mut Option<Session>, email: Option<&str>, interactive: bool) -> Result<&'a mut Session> {
    if slot.as_ref().is_none_or(|s| s.since.elapsed() > SESSION_TIME) {
        let email = email.ok_or_else(|| AppError::new("not_signed_in", "no account"))?;
        let password = saved_password(email)?;
        *slot = Some(sign_in(app, email, &password, interactive).await?);
    }
    slot.as_mut().ok_or_else(|| AppError::new("not_signed_in", "no session"))
}

#[cfg(test)]
mod tests {
    use isideload::util::storage::InMemoryStorage;

    use super::*;

    /// Asks the real Apple about an account that does not exist. If it answers -20970, it refuses the program itself,
    /// and nobody can sign in, whatever their password. Run it with `cargo test -- --ignored --nocapture`.
    #[tokio::test]
    #[ignore = "talks to Apple"]
    async fn apple_talks_to_this_program() {
        let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
        let mut kinds = vec![];
        for server in ANISETTE_SERVERS {
            let provider = anisette(server, Box::new(InMemoryStorage::new())).unwrap();
            let answer = AppleAccount::builder("no-such-account-7f3k9q2x@example.com")
                .anisette_provider(provider)
                .login("not-a-password", |_| async { Ok(TwoFactorCallbackResponse::Abort) })
                .await;
            let error = AppError::from(answer.err().expect("the account does not exist"));
            println!("{server}: {} {}", error.kind, error.details);
            kinds.push(error.kind);
        }
        assert!(kinds.iter().any(|k| matches!(*k, "wrong_password" | "auth")), "{kinds:?}");
    }
}
