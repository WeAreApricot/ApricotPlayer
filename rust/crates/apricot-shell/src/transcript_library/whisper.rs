//! Opt-in whisper.cpp transcription. Processes never receive a stream URL.
use super::Dialogs;
use crate::{FeatureForm, FormField, FormValue};
use apricot_app::transcript::{TranscriptEntry, local_transcript};
use apricot_core::TranslationCatalog;
use serde::{Deserialize, Serialize};
use std::{
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
};

#[derive(Default, Serialize, Deserialize)]
pub(super) struct Setup {
    engine: PathBuf,
    model: PathBuf,
}

impl Setup {
    fn valid(&self) -> bool {
        self.engine.is_absolute()
            && self.model.is_absolute()
            && self.engine.file_name().is_some_and(|s| {
                s.eq_ignore_ascii_case(if cfg!(windows) {
                    "whisper-cli.exe"
                } else {
                    "whisper-cli"
                })
            })
            && self
                .model
                .extension()
                .is_some_and(|s| s.eq_ignore_ascii_case("bin"))
            && self.engine.is_file()
            && self.model.is_file()
    }

    pub(super) fn configure(
        root: &Path,
        ui: &mut dyn Dialogs,
        catalog: &TranslationCatalog,
    ) -> Option<Self> {
        let config = root.join("whisper.json");
        let existing: Self = apricot_storage::read_json(&config).unwrap_or_default();
        let mut form = FeatureForm::localized(
            catalog,
            catalog.text("speech_index_offline"),
            vec![
                FormField::file(
                    "engine",
                    if cfg!(windows) {
                        "whisper.cpp — whisper-cli.exe"
                    } else {
                        "whisper.cpp — whisper-cli"
                    },
                    existing.engine.to_string_lossy(),
                    if cfg!(windows) { &["exe"] } else { &[] },
                    catalog.text("browse"),
                ),
                FormField::file(
                    "model",
                    "GGML — ggml-*.bin",
                    existing.model.to_string_lossy(),
                    &["bin"],
                    catalog.text("browse"),
                ),
            ],
        );
        form.submit = catalog.text("speech_index_run").into();
        let values = ui.form(&form)?;
        let path = |key: &str| {
            PathBuf::from(
                values
                    .get(key)
                    .and_then(FormValue::text)
                    .unwrap_or_default()
                    .trim()
                    .trim_matches('"'),
            )
        };
        let chosen = Self {
            engine: path("engine"),
            model: path("model"),
        };
        if !chosen.valid() {
            ui.error(
                &catalog
                    .text("form_invalid_value")
                    .replace("{field}", "whisper-cli / ggml-*.bin"),
            );
            return None;
        }
        if let Err(error) = apricot_storage::write_json_atomic(&config, &chosen) {
            ui.error(&error.to_string());
            return None;
        }
        Some(chosen)
    }

    pub(super) fn transcribe(
        &self,
        root: &Path,
        ffmpeg: &Path,
        media: &Path,
        cancel: &AtomicBool,
    ) -> Result<Vec<TranscriptEntry>, String> {
        if !media.is_absolute()
            || !media.is_file()
            || !self.valid()
            || cancel.load(Ordering::Acquire)
        {
            return Err(media.display().to_string());
        }
        // Keep only one mono WAV at a time. TempDir cleans on success, error or cancellation.
        let work = tempfile::Builder::new()
            .prefix("speech-")
            .tempdir_in(root)
            .map_err(|e| e.to_string())?;
        let wav = work.path().join("input.wav");
        let out = work.path().join("captions");
        apricot_platform::run_ffmpeg_conversion_cancellable(
            ffmpeg,
            &[
                "-nostdin".into(),
                "-loglevel".into(),
                "error".into(),
                "-protocol_whitelist".into(),
                "file".into(),
                "-i".into(),
                media.as_os_str().to_owned(),
                "-map".into(),
                "0:a:0".into(),
                "-vn".into(),
                "-ar".into(),
                "16000".into(),
                "-ac".into(),
                "1".into(),
                "-c:a".into(),
                "pcm_s16le".into(),
                wav.as_os_str().to_owned(),
            ],
            cancel,
        )?;
        if cancel.load(Ordering::Acquire) {
            return Err(String::new());
        }
        apricot_platform::run_ffmpeg_conversion_cancellable(
            &self.engine,
            &[
                "-m".into(),
                self.model.as_os_str().to_owned(),
                "-l".into(),
                "auto".into(),
                "-f".into(),
                wav.into_os_string(),
                "-osrt".into(),
                "-of".into(),
                out.as_os_str().to_owned(),
                "-np".into(),
            ],
            cancel,
        )
        .map_err(|e| format!("whisper-cli: {}", e.replace("FFmpeg", "whisper-cli")))?;
        Ok(local_transcript(&out, ""))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A real whisper.cpp run on a spoken recording, up to the search hit.
    #[test]
    #[ignore = "requires APRICOT_TEST_WHISPER, _MODEL, _SPEECH, _WORD and APRICOT_TEST_FFMPEG"]
    fn real_whisper_makes_a_recording_searchable() {
        let path = |name: &str| PathBuf::from(std::env::var_os(name).expect(name));
        let setup = Setup {
            engine: path("APRICOT_TEST_WHISPER"),
            model: path("APRICOT_TEST_WHISPER_MODEL"),
        };
        let media = path("APRICOT_TEST_WHISPER_SPEECH");
        let root = tempfile::tempdir().unwrap();
        let cancel = AtomicBool::new(false);
        let lines = setup
            .transcribe(root.path(), &path("APRICOT_TEST_FFMPEG"), &media, &cancel)
            .expect("transcript");
        super::super::index::save(root.path(), &crate::local_file_item(&media), lines).unwrap();
        let word = std::env::var("APRICOT_TEST_WHISPER_WORD").expect("word");
        let (hits, _) = super::super::index::search(root.path(), &word, &cancel).unwrap();
        assert!(!hits.is_empty(), "{word} not found");
        // Only the index is left: no recording, no captions.
        assert_eq!(std::fs::read_dir(root.path()).unwrap().count(), 1);
    }
}
