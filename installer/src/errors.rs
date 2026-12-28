//! Every failure reaches the page as a `kind`, which the page turns into plain words, and the raw `details`.

use idevice::IdeviceError;
use isideload::SideloadError;
use rootcause::Report;
use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct AppError {
    pub kind: &'static str,
    pub details: String,
}

pub type Result<T> = std::result::Result<T, AppError>;

impl AppError {
    pub fn new(kind: &'static str, details: impl ToString) -> Self {
        Self { kind, details: details.to_string() }
    }
}

pub fn auth_kind(code: i64) -> &'static str {
    match code {
        // Wrong password, as opposed to -20970, which Apple also answers to a correct one.
        -22406 | -20101 => "wrong_password",
        -20209 => "account_locked",
        -29004 => "anisette_state",
        -20970 => "apple_refused",
        _ => "auth",
    }
}

fn device_kind(error: &IdeviceError) -> &'static str {
    match error {
        IdeviceError::PasswordProtected => "phone_locked",
        IdeviceError::UserDeniedPairing => "trust_denied",
        IdeviceError::PairingDialogResponsePending => "trust_pending",
        IdeviceError::ApplicationVerificationFailed(text) if text.contains("maximum number of installed apps") => "max_apps",
        IdeviceError::ApplicationVerificationFailed(_) => "verification",
        _ => "phone",
    }
}

impl From<IdeviceError> for AppError {
    fn from(error: IdeviceError) -> Self {
        Self::new(device_kind(&error), format!("{error:?}"))
    }
}

impl From<Report> for AppError {
    fn from(report: Report) -> Self {
        let details = report.to_string();
        for cause in report.iter_reports() {
            if cause.downcast_current_context::<keyring::Error>().is_some() {
                return Self::new("keychain", details);
            }
            match cause.downcast_current_context::<SideloadError>() {
                Some(SideloadError::AuthWithMessage(code, _)) => return Self::new(auth_kind(*code), details),
                Some(SideloadError::DeveloperError(1102, _)) => return Self::new("underage", details),
                Some(SideloadError::DeveloperError(7460, _)) => return Self::new("max_certs", details),
                Some(SideloadError::DeveloperError(..)) => return Self::new("developer", details),
                Some(SideloadError::IdeviceError(error)) => return Self::new(device_kind(error), details),
                _ => {}
            }
        }
        Self::new(text_kind(&details), details)
    }
}

/// Failures the library reports only as text.
fn text_kind(details: &str) -> &'static str {
    if details.contains("Not enough available app IDs") {
        "max_app_ids"
    } else if details.contains("No 2FA") {
        "needs_code"
    } else if details.contains("anisette") {
        "anisette"
    } else if details.contains("503") {
        "apple_busy"
    } else if details.contains("error sending request") {
        "network"
    } else {
        "other"
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_wrong_password_is_told_apart_from_apples_refusal() {
        assert_eq!(auth_kind(-22406), "wrong_password");
        assert_eq!(auth_kind(-20970), "apple_refused");
        assert_eq!(auth_kind(-1), "auth");
    }

    #[test]
    fn text_failures() {
        assert_eq!(text_kind("x Not enough available app IDs y"), "max_app_ids");
        assert_eq!(text_kind("Failed to get anisette headers"), "anisette");
        assert_eq!(text_kind("HTTP status server error (503 Service"), "apple_busy");
        assert_eq!(text_kind("No 2FA code provided, aborting"), "needs_code");
        assert_eq!(text_kind("boom"), "other");
    }

    #[test]
    fn a_report_keeps_its_cause() {
        let report: Report = SideloadError::AuthWithMessage(-22406, "no".into()).into();
        assert_eq!(AppError::from(report).kind, "wrong_password");
    }
}
