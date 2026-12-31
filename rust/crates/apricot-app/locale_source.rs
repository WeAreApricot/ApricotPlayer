//! Combines the shared locales with the Rust-only texts. `build.rs` runs this
//! once per build; the tests compare its result with the embedded texts.

use std::{collections::BTreeMap, fs, path::PathBuf};

/// Texts that only the Rust port needs, keyed by text key and then language
/// code. They never replace a text from the Python locales.
pub type RustOnlyStrings = BTreeMap<String, BTreeMap<String, String>>;

pub const RUST_STRINGS: &str = "locales/rust_strings.json";
pub const PYTHON_LOCALES: &str = "../../../apricot/locales";

fn read(path: &str) -> String {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(path);
    fs::read_to_string(&path).unwrap_or_else(|error| panic!("{}: {error}", path.display()))
}

pub fn rust_only_strings() -> RustOnlyStrings {
    serde_json::from_str(&read(RUST_STRINGS)).expect("the Rust-only strings must be valid")
}

pub fn python_locale(code: &str) -> BTreeMap<String, String> {
    let mut locale: BTreeMap<String, String> =
        serde_json::from_str(&read(&format!("{PYTHON_LOCALES}/{code}.json")))
            .expect("a locale must be a valid string map");
    for text in locale.values_mut() {
        // Some were converted twice.
        for _ in 0..3 {
            let Some(repaired) = repair_mojibake(text) else {
                break;
            };
            *text = repaired;
        }
    }
    locale
}

/// Some texts of the shared locales were saved as UTF-8 read as Windows-1250,
/// so NVDA read `SploĹˇno` for `Splošno` (beta 8). Such a text turns back
/// into valid UTF-8 when written in Windows-1250; a correct text with
/// accented letters does not, because its bytes are not UTF-8.
pub fn repair_mojibake(text: &str) -> Option<String> {
    if text.is_ascii() {
        return None;
    }
    let (bytes, _, unmappable) = encoding_rs::WINDOWS_1250.encode(text);
    if unmappable {
        return None;
    }
    std::str::from_utf8(&bytes)
        .ok()
        .filter(|repaired| *repaired != text)
        .map(str::to_owned)
}

/// Every text of one language on `platform` (`macos` or `windows`).
pub fn combined_locale(
    code: &str,
    strings: &RustOnlyStrings,
    platform: &str,
) -> BTreeMap<String, String> {
    let mut locale = python_locale(code);
    for (key, translations) in strings {
        let Some(text) = translations.get(code) else {
            continue;
        };
        match key.split_once('@') {
            None => {
                locale.entry(key.clone()).or_insert_with(|| text.clone());
            }
            // A platform's own wording replaces the shared text there, for
            // example "menu bar" instead of "system tray" on macOS. A fix
            // corrects a Python text in the languages it lists, for example
            // Slovenian without its letters č, š and ž (2.1.1).
            Some((base, suffix)) if suffix == platform || suffix == "fix" => {
                locale.insert(base.to_owned(), text.clone());
            }
            Some(_) => {}
        }
    }
    locale
}
