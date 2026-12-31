//! Keeps the signature fresh. A free Apple ID signs for 7 days. A new provisioning profile is enough to go on: AstraGram
//! is not reinstalled and does not close, the same way AltStore refreshes its apps.

use std::time::{Duration, SystemTime};

use isideload::dev::app_ids::AppIdsApi;
use tauri::{AppHandle, Emitter, Manager};
use tauri_plugin_notification::NotificationExt;

use crate::{
    account,
    app::State,
    errors::{AppError, Result},
    phone::{self, Installed, Profile},
    settings, words,
};

const DAY: u64 = 86400;
/// Renewed with this much left, so that a few days away from the computer do no harm.
const RENEW_BEFORE: u64 = 5 * DAY;
const WARN_BEFORE: u64 = 2 * DAY;
const CHECK_EVERY: Duration = Duration::from_secs(20 * 60);
const RETRY_AFTER: u64 = 3 * 3600;

/// AstraGram must open with the new profile at least as well as with the current one.
fn check(new: &Profile, current: Option<&Profile>, installed: &Installed, udid: &str) -> Result<()> {
    let refuse = |why: &str| Err(AppError::new("needs_install", why));
    if new.app_id != format!("{}.{}", installed.team, installed.bundle_id) {
        return refuse("the profile is for another app");
    }
    if !new.devices.iter().any(|d| d == udid) {
        return refuse("the profile does not name this iPhone");
    }
    let Some(current) = current else { return refuse("the iPhone has no profile to compare with") };
    // The phone does not say which of the certificates AstraGram was signed with, so none of them may be missing.
    if current.certificates.is_empty() || !current.certificates.iter().all(|c| new.certificates.contains(c)) {
        return refuse("a certificate AstraGram may have been signed with is gone");
    }
    if new.expires <= current.expires {
        return Err(AppError::new("not_newer", "Apple gave a profile that lasts no longer"));
    }
    Ok(())
}

pub async fn renew(app: &AppHandle, udid: &str, interactive: bool) -> Result<Installed> {
    let state = app.state::<State>();
    let mut slot = state.session.lock().await;
    let email = settings::load(app).email;
    let session = account::session(app, &mut slot, email.as_deref(), interactive).await?;
    let team = session.sideloader.get_team().await?;

    let mut installed = phone::installed(udid)
        .await?
        .into_iter()
        .find(|i| i.team == team.team_id)
        .ok_or_else(|| AppError::new("needs_install", "not installed with this Apple ID"))?;
    let developer = session.sideloader.get_dev_session();
    let app_id = developer
        .list_app_ids(&team, None)
        .await?
        .app_ids
        .into_iter()
        .find(|a| a.identifier == installed.bundle_id)
        .ok_or_else(|| AppError::new("needs_install", "Apple no longer has this App ID"))?;
    let profile = developer.download_team_provisioning_profile(&team, &app_id, None).await?;
    let data = profile.encoded_profile.as_ref().to_vec();

    let new = Profile::parse(&data)?;
    let on_phone = phone::profiles(udid).await?;
    check(&new, phone::current(&on_phone, &installed), &installed, udid)?;
    phone::install_profile(udid, data).await?;

    // Ask the phone, not the file: only what it stored counts.
    let on_phone = phone::profiles(udid).await?;
    let expires = phone::current(&on_phone, &installed).map(|p| p.expires);
    if expires != Some(new.expires) {
        return Err(AppError::new("phone", "the iPhone did not keep the new profile"));
    }
    installed.expires = expires.map(phone::unix);
    remember(app, udid, &installed)?;
    Ok(installed)
}

pub fn remember(app: &AppHandle, udid: &str, installed: &Installed) -> Result<()> {
    settings::update(app, |s| {
        s.udid = Some(udid.to_string());
        s.expires = installed.expires;
    })?;
    let _ = app.emit("changed", ());
    Ok(())
}

fn notify(app: &AppHandle, text: &str) {
    if let Err(e) = app.notification().builder().title("AstraGram Installer").body(text).show() {
        tracing::warn!("notification: {e:?}");
    }
}

/// Failures that repeat until the person does something. Trying again could lock their Apple ID.
fn needs_person(kind: &str) -> bool {
    matches!(kind, "wrong_password" | "account_locked" | "needs_code" | "not_signed_in" | "needs_install" | "underage" | "keychain")
}

#[derive(Default)]
struct Memory {
    retry_at: u64,
    warned_at: u64,
}

async fn tick(app: &AppHandle, memory: &mut Memory, now: u64) {
    let settings = settings::load(app);
    let (true, Some(udid)) = (settings.auto_renew, settings.udid.clone()) else { return };
    let state = app.state::<State>();
    let left = |expires: Option<u64>| expires.map_or(0, |e| e.saturating_sub(now));

    let seen = phone::installed(&udid).await.ok();
    let expires = seen.as_ref().and_then(|apps| apps.iter().filter_map(|a| a.expires).max()).or(settings.expires);
    let paused = *state.paused.lock().unwrap();
    if seen.is_some_and(|apps| !apps.is_empty()) && !paused && left(expires) < RENEW_BEFORE && now >= memory.retry_at {
        match renew(app, &udid, false).await {
            Ok(_) => {
                tracing::info!("renewed in the background");
                *memory = Memory::default();
                return;
            }
            Err(e) => {
                tracing::warn!("background renewal: {} {}", e.kind, e.details);
                memory.retry_at = now + RETRY_AFTER;
                if needs_person(e.kind) {
                    *state.paused.lock().unwrap() = true;
                    memory.warned_at = now;
                    notify(app, words::of(&settings.language).renew_failed);
                    let _ = app.emit("renew-failed", e);
                }
            }
        }
    }
    if expires.is_some() && left(expires) < WARN_BEFORE && now >= memory.warned_at + DAY {
        memory.warned_at = now;
        notify(app, words::of(&settings.language).ends_soon);
    }
}

pub async fn watch(app: AppHandle) {
    let mut memory = Memory::default();
    tokio::time::sleep(Duration::from_secs(30)).await;
    loop {
        tick(&app, &mut memory, phone::unix(SystemTime::now())).await;
        tokio::time::sleep(CHECK_EVERY).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn profile(days: u64, certificate: u8) -> Profile {
        Profile {
            app_id: "ABCDE12345.ph.telegra.Telegraph.ABCDE12345".into(),
            expires: SystemTime::UNIX_EPOCH + Duration::from_secs(days * DAY),
            devices: vec!["phone".into()],
            certificates: vec![vec![certificate]],
        }
    }

    fn installed() -> Installed {
        Installed { bundle_id: "ph.telegra.Telegraph.ABCDE12345".into(), team: "ABCDE12345".into(), build: 1, expires: None }
    }

    fn kind(new: &Profile, current: Option<&Profile>, udid: &str) -> Option<&'static str> {
        check(new, current, &installed(), udid).err().map(|e| e.kind)
    }

    #[test]
    fn a_newer_profile_with_the_same_certificate_is_taken() {
        assert_eq!(kind(&profile(9, 1), Some(&profile(3, 1)), "phone"), None);
    }

    #[test]
    fn a_new_certificate_may_join_but_none_may_be_missing() {
        let with = |days, certificates: &[u8]| Profile { certificates: certificates.iter().map(|c| vec![*c]).collect(), ..profile(days, 0) };
        assert_eq!(kind(&with(9, &[1, 2, 3]), Some(&with(3, &[1, 2])), "phone"), None);
        assert_eq!(kind(&with(9, &[2, 3]), Some(&with(3, &[1, 2])), "phone"), Some("needs_install"));
        assert_eq!(kind(&with(9, &[1]), Some(&with(3, &[])), "phone"), Some("needs_install"));
    }

    #[test]
    fn anything_that_could_stop_astragram_opening_is_refused() {
        assert_eq!(kind(&profile(9, 2), Some(&profile(3, 1)), "phone"), Some("needs_install"));
        assert_eq!(kind(&profile(9, 1), Some(&profile(3, 1)), "other"), Some("needs_install"));
        assert_eq!(kind(&profile(9, 1), None, "phone"), Some("needs_install"));
        assert_eq!(kind(&profile(3, 1), Some(&profile(3, 1)), "phone"), Some("not_newer"));
        let mut other = profile(9, 1);
        other.app_id = "ABCDE12345.other".into();
        assert_eq!(kind(&other, Some(&profile(3, 1)), "phone"), Some("needs_install"));
    }
}
