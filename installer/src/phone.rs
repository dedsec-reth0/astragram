//! Talks to the iPhone over the cable or Wi-Fi.

use std::time::{Duration, SystemTime};

use apple_codesign_quick::ProvisioningProfile;
use idevice::{
    IdeviceService,
    installation_proxy::InstallationProxyClient,
    lockdown::LockdownClient,
    misagent::MisagentClient,
    provider::UsbmuxdProvider,
    usbmuxd::{Connection, UsbmuxdAddr, UsbmuxdConnection, UsbmuxdDevice},
};
use serde::Serialize;

use crate::errors::{AppError, Result};

const LABEL: &str = "AstraGram Installer";
const APP_ID: &str = "ph.telegra.Telegraph.";
const WIRELESS: &str = "com.apple.mobile.wireless_lockdown";
/// A phone that went away over Wi-Fi does not answer at all.
const ANSWER: Duration = Duration::from_secs(10);

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Phone {
    pub udid: String,
    pub name: String,
    pub version: String,
    pub wifi: bool,
}

/// AstraGram as it is on the phone now.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Installed {
    pub bundle_id: String,
    pub team: String,
    pub build: u64,
    /// Seconds since 1970, none when the phone has no profile for it.
    pub expires: Option<u64>,
}

/// The parts of a provisioning profile that decide whether AstraGram opens with it.
#[derive(Debug, Clone)]
pub struct Profile {
    pub app_id: String,
    pub expires: SystemTime,
    pub devices: Vec<String>,
    pub certificates: Vec<Vec<u8>>,
}

impl Profile {
    pub fn parse(data: &[u8]) -> Result<Self> {
        let profile = ProvisioningProfile::parse(data).map_err(|e| AppError::new("developer", format!("{e:?}")))?;
        let plist = profile.plist();
        let expires = plist
            .get("ExpirationDate")
            .and_then(|v| v.as_date())
            .ok_or_else(|| AppError::new("developer", "a profile without a date"))?;
        let app_id = profile.entitlements().get("application-identifier").and_then(|v| v.as_string());
        let devices = plist.get("ProvisionedDevices").and_then(|v| v.as_array());
        let certificates = plist.get("DeveloperCertificates").and_then(|v| v.as_array());
        Ok(Self {
            app_id: app_id.unwrap_or_default().to_string(),
            expires: expires.into(),
            devices: devices.into_iter().flatten().filter_map(|v| v.as_string().map(str::to_string)).collect(),
            certificates: certificates.into_iter().flatten().filter_map(|v| v.as_data().map(<[u8]>::to_vec)).collect(),
        })
    }
}

/// "ph.telegra.Telegraph.ABCDE12345" belongs to team ABCDE12345. AltStore, Xcode and this program all name it so.
pub fn team_of(bundle_id: &str) -> Option<&str> {
    let team = bundle_id.strip_prefix(APP_ID)?;
    (team.len() == 10 && team.bytes().all(|b| b.is_ascii_uppercase() || b.is_ascii_digit())).then_some(team)
}

async fn answer<T>(future: impl Future<Output = std::result::Result<T, idevice::IdeviceError>>) -> Result<T> {
    match tokio::time::timeout(ANSWER, future).await {
        Ok(result) => Ok(result?),
        Err(_) => Err(AppError::new("phone", "the iPhone did not answer")),
    }
}

async fn usbmuxd() -> Result<UsbmuxdConnection> {
    UsbmuxdConnection::default().await.map_err(|e| AppError::new("usbmuxd", format!("{e:?}")))
}

fn provider_for(device: &UsbmuxdDevice) -> Result<UsbmuxdProvider> {
    let address = UsbmuxdAddr::from_env_var().map_err(|e| AppError::new("usbmuxd", e))?;
    Ok(device.to_provider(address, LABEL))
}

fn is_cable(device: &UsbmuxdDevice) -> bool {
    matches!(device.connection_type, Connection::Usb)
}

/// The cable is faster and steadier, so it wins when the phone is reachable both ways.
async fn devices() -> Result<Vec<UsbmuxdDevice>> {
    let mut devices = usbmuxd().await?.get_devices().await.map_err(|e| AppError::new("usbmuxd", format!("{e:?}")))?;
    devices.sort_by_key(|d| !is_cable(d));
    let mut seen = std::collections::HashSet::new();
    devices.retain(|d| seen.insert(d.udid.clone()));
    Ok(devices)
}

pub async fn provider(udid: &str) -> Result<UsbmuxdProvider> {
    let device = devices().await?.into_iter().find(|d| d.udid == udid);
    provider_for(&device.ok_or_else(|| AppError::new("no_phone", "not connected"))?)
}

async fn describe(device: UsbmuxdDevice) -> Option<Phone> {
    let provider = provider_for(&device).ok()?;
    let (name, version) = answer(async {
        let mut lockdown = LockdownClient::connect(&provider).await?;
        Ok((lockdown.get_value(Some("DeviceName"), None).await?, lockdown.get_value(Some("ProductVersion"), None).await?))
    })
    .await
    .ok()?;
    Some(Phone {
        name: name.as_string()?.to_string(),
        version: version.as_string()?.to_string(),
        wifi: !is_cable(&device),
        udid: device.udid,
    })
}

pub async fn list() -> Result<Vec<Phone>> {
    let phones = devices().await?.into_iter().map(describe);
    Ok(futures::future::join_all(phones).await.into_iter().flatten().collect())
}

/// Makes sure this computer is trusted. Shows "Trust This Computer?" on the phone if it is not, and waits.
pub async fn ensure_trusted(udid: &str) -> Result<()> {
    let provider = provider(udid).await?;
    let mut usbmuxd = usbmuxd().await?;
    if let Ok(record) = usbmuxd.get_pair_record(udid).await {
        let mut lockdown = answer(LockdownClient::connect(&provider)).await?;
        if answer(lockdown.start_session(&record)).await.is_ok() {
            return Ok(());
        }
    }
    let buid = answer(usbmuxd.get_buid()).await?;
    let mut lockdown = answer(LockdownClient::connect(&provider)).await?;
    let host = uuid::Uuid::new_v4().to_string().to_uppercase();
    let pairing = lockdown.pair(host, buid, Some(LABEL));
    let mut record = tokio::time::timeout(Duration::from_secs(120), pairing)
        .await
        .map_err(|_| AppError::new("trust_pending", "no answer to the trust prompt"))??;
    record.udid = Some(udid.to_string());
    let bytes = record.serialize()?;
    answer(usbmuxd.save_pair_record(udid, bytes)).await
}

/// Lets the computer reach the phone without the cable, the same switch as "Show this iPhone when on Wi-Fi" in Finder.
pub async fn allow_wifi(udid: &str) -> Result<()> {
    let provider = provider(udid).await?;
    let record = answer(usbmuxd().await?.get_pair_record(udid)).await?;
    answer(async {
        let mut lockdown = LockdownClient::connect(&provider).await?;
        lockdown.start_session(&record).await?;
        lockdown.set_value("EnableWifiConnections", true.into(), Some(WIRELESS)).await
    })
    .await
}

pub async fn profiles(udid: &str) -> Result<Vec<Profile>> {
    let provider = provider(udid).await?;
    let raw = answer(async { MisagentClient::connect(&provider).await?.copy_all().await }).await?;
    Ok(raw.iter().filter_map(|data| Profile::parse(data).ok()).collect())
}

/// The profile AstraGram opens with now: the one that lasts longest.
pub fn current<'a>(profiles: &'a [Profile], installed: &Installed) -> Option<&'a Profile> {
    let app_id = format!("{}.{}", installed.team, installed.bundle_id);
    profiles.iter().filter(|p| p.app_id == app_id).max_by_key(|p| p.expires)
}

pub fn unix(time: SystemTime) -> u64 {
    time.duration_since(SystemTime::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

pub async fn installed(udid: &str) -> Result<Vec<Installed>> {
    let provider = provider(udid).await?;
    let apps = answer(async { InstallationProxyClient::connect(&provider).await?.get_apps(Some("User"), None).await }).await?;
    let mut found: Vec<Installed> = apps
        .into_iter()
        .filter_map(|(bundle_id, info)| {
            let team = team_of(&bundle_id)?.to_string();
            let build = info.as_dictionary()?.get("CFBundleVersion")?.as_string()?.parse().unwrap_or(0);
            Some(Installed { bundle_id, team, build, expires: None })
        })
        .collect();
    if !found.is_empty() {
        let profiles = profiles(udid).await?;
        for app in &mut found {
            app.expires = current(&profiles, app).map(|p| unix(p.expires));
        }
    }
    Ok(found)
}

pub async fn install_profile(udid: &str, data: Vec<u8>) -> Result<()> {
    let provider = provider(udid).await?;
    answer(async { MisagentClient::connect(&provider).await?.install(data).await }).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn team_comes_from_the_bundle_id() {
        assert_eq!(team_of("ph.telegra.Telegraph.ABCDE12345"), Some("ABCDE12345"));
        assert_eq!(team_of("ph.telegra.Telegraph"), None);
        assert_eq!(team_of("ph.telegra.Telegraph.watchkitapp"), None);
    }

    #[test]
    fn the_longest_profile_of_this_app_is_the_current_one() {
        let profile = |app_id: &str, days: u64| Profile {
            app_id: app_id.into(),
            expires: SystemTime::UNIX_EPOCH + Duration::from_secs(days * 86400),
            devices: vec![],
            certificates: vec![],
        };
        let app = Installed { bundle_id: "a.ABCDE12345".into(), team: "ABCDE12345".into(), build: 1, expires: None };
        let all = [profile("ABCDE12345.a.ABCDE12345", 3), profile("ABCDE12345.a.ABCDE12345", 5), profile("ABCDE12345.b", 9)];
        assert_eq!(unix(current(&all, &app).unwrap().expires), 5 * 86400);
    }
}
