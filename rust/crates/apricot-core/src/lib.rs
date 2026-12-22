//! Platform-neutral product contract for `ApricotPlayer` 2.0.

pub mod action;
pub mod audio;
pub mod locale;
pub mod media;
pub mod menu;
pub mod navigation;
pub mod screen;
pub mod setting;
pub mod settings_layout;
pub mod shortcut;
pub mod song_order;
pub mod spotify;
pub mod youtube_session;

pub use action::{ActionDefinition, ActionId, ActionScope, PYTHON_BASELINE_ACTIONS, RepeatPolicy};
pub use audio::{EqualizerBand, FactoryEqualizerPreset};
pub use locale::{
    LanguageDefinition, TranslationCatalog, set_short_announcements, short_announcements,
};
pub use media::{
    MediaId, MediaItem, MediaKind, MediaSource, PRIVATE_ADDRESS_KEYS, SAVED_IPTV_SCHEME,
    iptv_reference_id, url_carries_login,
};
pub use menu::{CUSTOMIZABLE_MAIN_MENU, MainMenuDefinition, PERMANENT_MAIN_MENU_IDS};
pub use navigation::{FocusId, NavigationStack, Route, RouteFrame};
pub use screen::{PrimaryControlRole, SCREENS, ScreenDefinition, ScreenKind};
pub use setting::SettingId;
pub use settings_layout::{
    INTERNAL_SETTINGS, SETTINGS_SECTIONS, SettingsSection, SettingsSectionDefinition,
};
pub use song_order::{SongFacts, SongOrder, sort_songs};
pub use spotify::{
    CapabilityState, SpotifyCapability, SpotifyEntityKind, SpotifyEpochs, SpotifyRef, SpotifyStamp,
};
