//! The errors of apricot-sync's `lib.rs`. That file also opens the network,
//! which on iPhone belongs to Swift, so it cannot be shared as a whole. The
//! texts are the keys Swift receives.
use crate::{oauth, vault};

#[derive(thiserror::Error, Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    #[error("drive_sign_in")]
    Login,
    #[error("drive_forbidden")]
    Forbidden,
    #[error("drive_concurrent")]
    Concurrent,
    #[error("drive_offline")]
    Offline,
    #[error("drive_invalid")]
    Invalid,
    #[error("drive_locked")]
    Locked,
    #[error("drive_local_error")]
    Local,
    #[error("drive_no_client")]
    Configuration,
    #[error("drive_untrusted")]
    Untrusted,
    #[error("drive_changed")]
    Changed,
    #[error("drive_replaced")]
    Replaced,
    #[error("drive_backup_locked")]
    BackupLocked,
    #[error("drive_backup_plain")]
    Unencrypted,
}
impl From<oauth::Error> for Error {
    fn from(_: oauth::Error) -> Self {
        Self::Login
    }
}
impl From<vault::Error> for Error {
    fn from(_: vault::Error) -> Self {
        Self::Locked
    }
}
impl From<serde_json::Error> for Error {
    fn from(_: serde_json::Error) -> Self {
        Self::Invalid
    }
}
impl From<std::io::Error> for Error {
    fn from(_: std::io::Error) -> Self {
        Self::Local
    }
}
