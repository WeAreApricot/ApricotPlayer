//! App and component update policy. Local Rust betas explicitly disable remote
//! publication and installation.

pub mod flow;
pub mod package;
pub mod release;
pub mod script;
pub mod version;

pub use flow::{
    AppUpdateCheck, DownloadedUpdate, GithubReleaseFeed, UpdateTransport, YTDLP_INSTALLED_NAME,
    YtdlpUpdate, check_app_update, discard_downloaded_update, download_app_update,
    newest_ytdlp_folder_build, remove_superseded_ytdlp, update_ytdlp_component,
    update_ytdlp_component_from, ytdlp_release_api_url,
};
pub use release::{
    APP_PACKAGE, PackageNames, RUST_BETA_PACKAGE, Release, ReleaseAsset, STABLE_PACKAGE,
    release_changelog_text,
};
pub use version::{
    is_component_version_newer, is_newer_version, migrated_update_settings, parse_version,
    version_is_prerelease,
};

/// Local development builds cannot install remote updates. Public packages
/// explicitly select the stable or beta update policy.
pub const BUILD_CHANNEL: UpdateChannel = if cfg!(feature = "release-stable") {
    UpdateChannel::Stable
} else if cfg!(feature = "release-beta") {
    UpdateChannel::Beta
} else {
    UpdateChannel::LocalOnly
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum UpdateChannel {
    Stable,
    Beta,
    LocalOnly,
}

impl UpdateChannel {
    pub const fn allows_remote_install(self) -> bool {
        !matches!(self, Self::LocalOnly)
    }
}
