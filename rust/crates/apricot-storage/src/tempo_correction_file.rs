//! The tempos the user chose with "Incorrect tempo" in a list sorted by tempo
//! (2.3 beta 10). They count before everything that is measured.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::{Mutex, PoisonError},
};

use crate::{JsonFileError, read_json, read_json_to_change, write_json_atomic};

/// Beats per minute by song: the URI of a Spotify song, or the location of
/// another item.
pub type TempoCorrections = HashMap<String, f64>;

/// Two lists may keep a tempo at the same time.
static CHANGES: Mutex<()> = Mutex::new(());

#[derive(Clone, Debug)]
pub struct TempoCorrectionFile {
    path: PathBuf,
}

impl TempoCorrectionFile {
    #[must_use]
    pub fn new(app_data: &Path) -> Self {
        Self {
            path: app_data.join("tempo-corrections.json"),
        }
    }

    /// All chosen tempos; none when the file cannot be read.
    #[must_use]
    pub fn load(&self) -> TempoCorrections {
        read_json(&self.path).unwrap_or_default()
    }

    /// Keeps `tempo` for `song`.
    ///
    /// # Errors
    ///
    /// Returns [`JsonFileError`] when the file cannot be read or written. A
    /// file that is only locked is never replaced by an empty one.
    pub fn keep(&self, song: &str, tempo: f64) -> Result<(), JsonFileError> {
        let _changes = CHANGES.lock().unwrap_or_else(PoisonError::into_inner);
        let mut tempos: TempoCorrections = read_json_to_change(&self.path)?;
        tempos.insert(song.to_owned(), tempo);
        write_json_atomic(&self.path, &tempos)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chosen_tempos_are_kept_between_runs() {
        let folder = tempfile::tempdir().unwrap();
        let file = TempoCorrectionFile::new(folder.path());
        assert!(file.load().is_empty());
        file.keep("a", 87.0).unwrap();
        file.keep("b", 120.5).unwrap();
        file.keep("a", 174.0).unwrap();
        let again = TempoCorrectionFile::new(folder.path());
        assert_eq!(
            again.load(),
            TempoCorrections::from([("a".into(), 174.0), ("b".into(), 120.5)])
        );
        // A damaged file does not stop the next choice and is not lost.
        let path = folder.path().join("tempo-corrections.json");
        std::fs::write(&path, b"{").unwrap();
        file.keep("c", 90.0).unwrap();
        assert_eq!(file.load(), TempoCorrections::from([("c".into(), 90.0)]));
        assert!(path.with_extension("json.corrupt").exists());
    }
}
