//! Spoken feedback for Python actions that the Rust beta cannot perform yet.
//!
//! Python announces unavailable actions through the player status and speech
//! and never opens a window for them, so an action without a Rust route is
//! announced as not available in this beta.

use apricot_core::{MediaItem, TranslationCatalog, action::action_by_id};

/// Spoken text for a Python feature that the Rust beta cannot perform yet.
pub fn unavailable_feature_message(catalog: &TranslationCatalog, feature: &str) -> String {
    catalog
        .text("rust_feature_unavailable")
        .replace("{feature}", feature)
}

/// Announcement for an action without a Rust route, or `None` where Python
/// stays silent in the same situation.
pub fn unavailable_action_message(
    catalog: &TranslationCatalog,
    action_id: &str,
    _current_item: Option<&MediaItem>,
) -> Option<String> {
    Some(unavailable_feature_message(
        catalog,
        catalog.text(feature_label_key(action_id)),
    ))
}

/// Prefers the short feature name Python shows on the matching button or menu
/// item over the longer shortcut description.
fn feature_label_key(action_id: &str) -> &str {
    match action_id {
        "player_equalizer" => "equalizer",
        "open_audiovault" => "audiovault",
        "open_channel" => "open_channel",
        _ => action_by_id(action_id).map_or(action_id, |action| action.label_key),
    }
}
