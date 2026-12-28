//! Finds the newest AstraGram release on GitHub and downloads its IPA.

use std::{path::PathBuf, time::Duration};

use futures::StreamExt;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use tauri::{AppHandle, Manager};
use tokio::io::AsyncWriteExt;

use crate::errors::{AppError, Result};

const RELEASES: &str = "https://api.github.com/repos/dedsec-reth0/astragram/releases?per_page=30";

#[derive(Debug, Clone, Deserialize)]
struct Asset {
    name: String,
    size: u64,
    digest: Option<String>,
    browser_download_url: String,
}

#[derive(Debug, Clone, Deserialize)]
struct GithubRelease {
    tag_name: String,
    name: Option<String>,
    draft: bool,
    prerelease: bool,
    assets: Vec<Asset>,
}

#[derive(Debug, Clone)]
pub struct Release {
    pub title: String,
    pub build: u64,
    asset: Asset,
}

/// "AstraGram-13.5-103882.ipa" is 103882. The "-full" one has extensions, which a free Apple ID has too few App IDs for.
fn ipa_build(name: &str) -> Option<u64> {
    let build = name.strip_prefix("AstraGram-")?.strip_suffix(".ipa")?.rsplit_once('-')?.1;
    build.parse().ok()
}

/// The repository also publishes betas, the AltStore source and this installer as releases.
fn newest(releases: Vec<GithubRelease>) -> Option<Release> {
    releases
        .into_iter()
        .filter(|r| !r.draft && !r.prerelease && r.tag_name.starts_with('v'))
        .filter_map(|r| {
            let title = r.name.unwrap_or(r.tag_name);
            let (build, asset) = r.assets.into_iter().find_map(|a| Some((ipa_build(&a.name)?, a)))?;
            Some(Release { title, build, asset })
        })
        .max_by_key(|r| r.build)
}

fn client() -> Result<reqwest::Client> {
    reqwest::Client::builder()
        .user_agent("astragram-installer")
        .connect_timeout(Duration::from_secs(20))
        .read_timeout(Duration::from_secs(60))
        .build()
        .map_err(|e| AppError::new("network", format!("{e:?}")))
}

pub async fn latest() -> Result<Release> {
    let network = |e: reqwest::Error| AppError::new("network", format!("{e:?}"));
    let releases = client()?.get(RELEASES).send().await.map_err(network)?;
    let releases = releases.error_for_status().map_err(network)?.json().await.map_err(network)?;
    newest(releases).ok_or_else(|| AppError::new("network", "no release with an IPA"))
}

pub async fn download(app: &AppHandle, release: &Release, progress: impl Fn(u8)) -> Result<PathBuf> {
    let files = |e: std::io::Error| AppError::new("files", e);
    let network = |e: reqwest::Error| AppError::new("network", format!("{e:?}"));
    // Without a checksum there is nothing to tell a damaged or swapped file by.
    let expected = release
        .asset
        .digest
        .as_deref()
        .and_then(|d| d.strip_prefix("sha256:"))
        .ok_or_else(|| AppError::new("checksum", "GitHub gave no sha256"))?;

    let dir = app.path().app_cache_dir().map_err(|e| AppError::new("files", e))?.join("ipa");
    tokio::fs::create_dir_all(&dir).await.map_err(files)?;
    let path = dir.join(&release.asset.name);
    if let Ok(bytes) = tokio::fs::read(&path).await
        && hex::encode(Sha256::digest(&bytes)) == expected
    {
        progress(100);
        return Ok(path);
    }

    // Older versions would only take up space.
    let mut old = tokio::fs::read_dir(&dir).await.map_err(files)?;
    while let Some(entry) = old.next_entry().await.map_err(files)? {
        let _ = tokio::fs::remove_file(entry.path()).await;
    }

    let response = client()?.get(&release.asset.browser_download_url).send().await.map_err(network)?;
    let mut stream = response.error_for_status().map_err(network)?.bytes_stream();
    let partial = dir.join("download.part");
    let mut file = tokio::fs::File::create(&partial).await.map_err(files)?;
    let mut hasher = Sha256::new();
    let mut done = 0u64;
    let mut shown = 0u8;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(network)?;
        file.write_all(&chunk).await.map_err(files)?;
        hasher.update(&chunk);
        done += chunk.len() as u64;
        let percent = (done * 100 / release.asset.size.max(1)).min(100) as u8;
        if percent != shown {
            shown = percent;
            progress(percent);
        }
    }
    file.flush().await.map_err(files)?;
    drop(file);
    let actual = hex::encode(hasher.finalize());
    if actual != expected {
        let _ = tokio::fs::remove_file(&partial).await;
        return Err(AppError::new("checksum", format!("expected {expected}, got {actual}")));
    }
    tokio::fs::rename(&partial, &path).await.map_err(files)?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn release(tag: &str, prerelease: bool, names: &[&str]) -> GithubRelease {
        let assets = names
            .iter()
            .map(|n| Asset { name: n.to_string(), size: 1, digest: None, browser_download_url: String::new() })
            .collect();
        GithubRelease { tag_name: tag.into(), name: None, draft: false, prerelease, assets }
    }

    #[test]
    fn only_the_plain_ipa_counts() {
        assert_eq!(ipa_build("AstraGram-13.5-103882.ipa"), Some(103882));
        assert_eq!(ipa_build("AstraGram-13.5-103882-full.ipa"), None);
        assert_eq!(ipa_build("source.json"), None);
    }

    #[test]
    fn newest_skips_betas_and_other_releases() {
        let found = newest(vec![
            release("installer-0.1.0", true, &["AstraGram-Installer.dmg"]),
            release("beta-13.5-103999", true, &["AstraGram-13.5-103999.ipa"]),
            release("v13.5-103879", false, &["AstraGram-13.5-103879.ipa"]),
            release("v13.5-103882", false, &["AstraGram-13.5-103882-full.ipa", "AstraGram-13.5-103882.ipa"]),
        ])
        .unwrap();
        assert_eq!(found.build, 103882);
        assert_eq!(found.asset.name, "AstraGram-13.5-103882.ipa");
    }
}
