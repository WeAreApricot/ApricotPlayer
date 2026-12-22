//! Packs the final texts of every language, so the program neither carries
//! nor parses the JSON files.

use std::{env, fs, io::Write as _, path::Path};

#[path = "locale_source.rs"]
mod locale_source;

fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rerun-if-changed=locale_source.rs");
    println!("cargo::rerun-if-changed={}", locale_source::RUST_STRINGS);
    println!("cargo::rerun-if-changed={}", locale_source::PYTHON_LOCALES);

    let output = env::var("OUT_DIR").expect("OUT_DIR");
    let macos = env::var("CARGO_CFG_TARGET_OS").is_ok_and(|system| system == "macos");
    let platform = if macos { "macos" } else { "windows" };
    let strings = locale_source::rust_only_strings();
    let mut english = String::new();
    let mut lookup = String::from(
        "/// The packed texts of a language; English for an unknown one.\n\
         fn packed_locale(code: &str) -> &'static [u8] {\n    match code {\n",
    );
    for entry in fs::read_dir(locale_source::PYTHON_LOCALES).expect("the locales folder") {
        let path = entry.expect("a locale").path();
        if path.extension().is_none_or(|extension| extension != "json") {
            continue;
        }
        let code = path
            .file_stem()
            .and_then(|name| name.to_str())
            .expect("a language code");
        let mut packed =
            flate2::write::DeflateEncoder::new(Vec::new(), flate2::Compression::best());
        for (key, text) in locale_source::combined_locale(code, &strings, platform) {
            assert!(!key.contains('\0') && !text.contains('\0'), "{code}/{key}");
            write!(packed, "{key}\0{text}\0").expect("packed text");
        }
        let packed = packed.finish().expect("packed locale");
        fs::write(Path::new(&output).join(format!("{code}.locale")), packed)
            .expect("written locale");
        let arm = |pattern: &str| {
            format!(
                "        {pattern} => include_bytes!(concat!(env!(\"OUT_DIR\"), \"/{code}.locale\")),\n"
            )
        };
        if code == "en" {
            english = arm("_");
        } else {
            lookup.push_str(&arm(&format!("{code:?}")));
        }
    }
    lookup.push_str(&english); // The catch-all arm comes last.
    lookup.push_str("    }\n}\n");
    fs::write(Path::new(&output).join("packed_locales.rs"), lookup).expect("locale lookup");
}
