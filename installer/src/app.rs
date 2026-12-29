//! The window, the tray icon and the commands the page calls.

use std::sync::Mutex;

use isideload::{auth::apple_account::TwoFactorCallbackResponse, dev::devices::DevicesApi, sideload::install};
use serde::Serialize;
use tauri::{
    AppHandle, Emitter, Manager, WindowEvent,
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
};
use tauri_plugin_autostart::ManagerExt;
use tauri_plugin_opener::OpenerExt;
use tokio::sync::oneshot;

use crate::{
    account::{self, Session},
    errors::{AppError, Result},
    phone::{self, Installed, Phone},
    release, renew,
    settings::{self, Settings},
    secrets, words,
};

#[derive(Default)]
pub struct State {
    /// Held for a whole sign-in, install or renewal, so that two never run at once.
    pub session: tokio::sync::Mutex<Option<Session>>,
    pub code: Mutex<Option<oneshot::Sender<TwoFactorCallbackResponse>>>,
    pub certificates: Mutex<Option<oneshot::Sender<Option<Vec<String>>>>>,
    /// Background renewal waits for the person.
    pub paused: Mutex<bool>,
}

#[derive(Clone, Serialize)]
struct Step {
    name: &'static str,
    percent: Option<u8>,
}

fn step(app: &AppHandle, name: &'static str, percent: Option<u8>) {
    let _ = app.emit("step", Step { name, percent });
}

#[tauri::command]
fn get_settings(app: AppHandle) -> Settings {
    settings::load(&app)
}

#[tauri::command]
fn set_language(app: AppHandle, language: String) -> Result<()> {
    settings::update(&app, |s| s.language = language).map(|_| ())
}

#[tauri::command]
async fn list_phones() -> Result<Vec<Phone>> {
    phone::list().await
}

#[tauri::command]
async fn inspect_phone(udid: String) -> Result<Vec<Installed>> {
    phone::installed(&udid).await
}

#[derive(Serialize)]
struct Latest {
    title: String,
    build: u64,
}

#[tauri::command]
async fn latest_release() -> Result<Latest> {
    release::latest().await.map(|r| Latest { title: r.title, build: r.build })
}

fn set_autostart(app: &AppHandle, on: bool) -> Result<()> {
    let autostart = app.autolaunch();
    if autostart.is_enabled().unwrap_or(false) == on {
        return Ok(());
    }
    let result = if on { autostart.enable() } else { autostart.disable() };
    result.map_err(|e| AppError::new("files", e))
}

#[tauri::command]
async fn sign_in(app: AppHandle, state: tauri::State<'_, State>, email: String, password: String, auto_renew: bool) -> Result<()> {
    let email = email.trim().to_lowercase();
    let mut slot = state.session.lock().await;
    *slot = Some(account::sign_in(&app, &email, &password, true).await?);
    // Apple has already let the person in. A keychain that refuses costs only the automatic renewal.
    let saved = if auto_renew { secrets::save_password(&app, &email, &password) } else { secrets::forget_password(&app, &email) };
    let auto_renew = auto_renew && saved.is_ok();
    settings::update(&app, |s| {
        let key = secrets::key_name(&email);
        if !s.keys.contains(&key) {
            s.keys.push(key);
        }
        s.email = Some(email);
        s.auto_renew = auto_renew;
    })?;
    *state.paused.lock().unwrap() = false;
    set_autostart(&app, auto_renew)?;
    saved
}

#[tauri::command]
async fn sign_out(app: AppHandle, state: tauri::State<'_, State>) -> Result<()> {
    let mut slot = state.session.lock().await;
    if let Some(email) = settings::load(&app).email {
        secrets::forget_password(&app, &email)?;
    }
    *slot = None;
    settings::update(&app, |s| {
        s.email = None;
        s.auto_renew = false;
    })?;
    set_autostart(&app, false)
}

/// Everything but the language. The iPhone and the certificate at Apple are left alone.
#[tauri::command]
async fn erase(app: AppHandle, state: tauri::State<'_, State>) -> Result<()> {
    let mut slot = state.session.lock().await;
    set_autostart(&app, false)?;
    secrets::erase(&app)?;
    *slot = None;
    Ok(())
}

#[tauri::command]
fn answer_code(state: tauri::State<'_, State>, answer: TwoFactorCallbackResponse) {
    if let Some(sender) = state.code.lock().unwrap().take() {
        let _ = sender.send(answer);
    }
}

#[tauri::command]
fn answer_certificates(state: tauri::State<'_, State>, serials: Option<Vec<String>>) {
    if let Some(sender) = state.certificates.lock().unwrap().take() {
        let _ = sender.send(serials);
    }
}

/// The cable is needed once: iOS trusts a new computer only over it. Later installs and renewals go over Wi-Fi.
async fn allow_wifi(udid: &str) {
    if let Err(e) = phone::allow_wifi(udid).await {
        tracing::warn!("Wi-Fi was not turned on: {}", e.details);
    }
}

/// Installs or updates. The bundle ID and the App Group depend only on the Apple ID, so chats installed by AltStore or
/// Xcode with the same one stay. With another one a second, empty AstraGram would appear, hence `allow_second`.
/// Nothing is replaced before the person has said yes: `confirmed`.
#[tauri::command]
async fn install_app(app: AppHandle, state: tauri::State<'_, State>, udid: String, allow_second: bool, confirmed: bool) -> Result<Installed> {
    step(&app, "trust", None);
    phone::ensure_trusted(&udid).await?;
    allow_wifi(&udid).await;
    let before = phone::installed(&udid).await?;
    if !confirmed && !before.is_empty() {
        return Err(AppError::new("confirm_update", "AstraGram is already on the iPhone"));
    }

    step(&app, "sign_in", None);
    let mut slot = state.session.lock().await;
    let settings = settings::load(&app);
    let session = account::session(&app, &mut slot, settings.email.as_deref(), true).await?;
    let team = session.sideloader.get_team().await?;
    if !allow_second && !before.is_empty() && before.iter().all(|i| i.team != team.team_id) {
        return Err(AppError::new("other_team", "installed with another Apple ID"));
    }

    step(&app, "download", Some(0));
    let release = release::latest().await?;
    let ipa = release::download(&app, &release, |percent| step(&app, "download", Some(percent))).await?;

    step(&app, "sign", None);
    let name = phone::list().await?.into_iter().find(|p| p.udid == udid).map_or("iPhone".to_string(), |p| p.name);
    session.sideloader.get_dev_session().ensure_device_registered(&team, &name, &udid, None).await?;
    let no_progress = None::<fn(f32) -> std::future::Ready<()>>;
    let (signed, _) = session.sideloader.sign_app(ipa, Some(team.clone()), no_progress, None, Some(&udid)).await?;

    step(&app, "install", Some(0));
    let provider = phone::provider(&udid).await?;
    let installing = install::install_app(&provider, &signed, |percent| step(&app, "install", Some(percent.min(100) as u8))).await;
    let _ = tokio::fs::remove_dir_all(&signed).await;
    installing?;
    drop(slot);

    let after = phone::installed(&udid).await?.into_iter().find(|i| i.team == team.team_id);
    let after = after.ok_or_else(|| AppError::new("phone", "the iPhone does not list AstraGram after the install"))?;
    *state.paused.lock().unwrap() = false;
    settings::update(&app, |s| s.installed_build = Some(after.build))?;
    renew::remember(&app, &udid, &after)?;
    Ok(after)
}

#[tauri::command]
async fn renew_now(app: AppHandle, state: tauri::State<'_, State>, udid: String) -> Result<Installed> {
    let installed = renew::renew(&app, &udid, true).await?;
    *state.paused.lock().unwrap() = false;
    Ok(installed)
}

#[tauri::command]
fn open_link(app: AppHandle, name: String) -> Result<()> {
    let url = match name.as_str() {
        "itunes" => "https://apple.co/ms",
        "unlock" => "https://iforgot.apple.com/",
        "channel" => "https://t.me/astragram_news",
        "code" => "https://github.com/dedsec-reth0/astragram/tree/claude/desktop-installer/installer",
        "privacy" => "https://dedsec-reth0.github.io/astragram/privacy/",
        _ => return Err(AppError::new("other", "unknown link")),
    };
    app.opener().open_url(url, None::<&str>).map_err(|e| AppError::new("other", e))
}

fn show(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}

fn start_logging(app: &AppHandle) {
    let Ok(dir) = app.path().app_log_dir() else { return };
    let appender = tracing_appender::rolling::Builder::new()
        .rotation(tracing_appender::rolling::Rotation::DAILY)
        .filename_prefix("installer")
        .filename_suffix("log")
        .max_log_files(5)
        .build(dir);
    if let Ok(appender) = appender {
        // The libraries log requests in detail at DEBUG, which has no place in a file people send for support.
        let _ = tracing_subscriber::fmt().with_ansi(false).with_max_level(tracing::Level::INFO).with_writer(Mutex::new(appender)).try_init();
    }
}

fn tray(app: &AppHandle) -> tauri::Result<()> {
    let words = words::of(&settings::load(app).language);
    let (open, quit) = (words.open, words.quit);
    let open = MenuItem::with_id(app, "open", open, true, None::<&str>)?;
    let quit = MenuItem::with_id(app, "quit", quit, true, None::<&str>)?;
    let mut tray = TrayIconBuilder::new()
        .tooltip("AstraGram Installer")
        .menu(&Menu::with_items(app, &[&open, &quit])?)
        .show_menu_on_left_click(cfg!(target_os = "macos"))
        .on_menu_event(|app, event| match event.id.as_ref() {
            "open" => show(app),
            "quit" => app.exit(0),
            _ => {}
        })
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, .. } = event
                && !cfg!(target_os = "macos")
            {
                show(tray.app_handle());
            }
        });
    if let Some(icon) = app.default_window_icon() {
        tray = tray.icon(icon.clone());
    }
    tray.build(app)?;
    Ok(())
}

pub fn run() {
    let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
    let _ = isideload::init();
    let app = tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| show(app)))
        .plugin(tauri_plugin_autostart::init(tauri_plugin_autostart::MacosLauncher::LaunchAgent, Some(vec!["--hidden"])))
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_opener::init())
        .manage(State::default())
        .setup(|app| {
            start_logging(app.handle());
            if let Err(e) = secrets::at_start(app.handle()) {
                tracing::warn!("saved password: {} {}", e.kind, e.details);
            }
            tray(app.handle())?;
            if !std::env::args().any(|a| a == "--hidden") {
                show(app.handle());
            }
            tauri::async_runtime::spawn(renew::watch(app.handle().clone()));
            Ok(())
        })
        .on_window_event(|window, event| {
            // Closing the window must not stop the renewal. The tray icon quits for real.
            if let WindowEvent::CloseRequested { api, .. } = event
                && settings::load(window.app_handle()).auto_renew
            {
                api.prevent_close();
                let _ = window.hide();
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_settings,
            set_language,
            list_phones,
            inspect_phone,
            latest_release,
            sign_in,
            sign_out,
            erase,
            answer_code,
            answer_certificates,
            install_app,
            renew_now,
            open_link,
        ])
        .build(tauri::generate_context!())
        .expect("the program could not start");
    app.run(|_app, _event| {
        #[cfg(target_os = "macos")]
        if let tauri::RunEvent::Reopen { .. } = _event {
            show(_app);
        }
    });
}
