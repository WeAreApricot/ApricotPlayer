//! One replaceable document per durable location. Nothing is indexed implicitly.
use apricot_app::transcript::TranscriptEntry;
use apricot_core::{MediaItem, MediaSource};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
};

use super::Hit;

const LIMIT: usize = 500;
const MAX_DOCUMENT: usize = 32_000_000;

#[derive(Serialize, Deserialize)]
struct Document {
    item: MediaItem,
    lines: Vec<(f64, String)>,
}

// Persist a clean media location, never extractor metadata, cookies or temporary stream URLs.
fn clean(item: &MediaItem) -> Option<MediaItem> {
    if item.has_private_address() || item.is_catalog_stream() || item.is_saved_iptv_reference() {
        return None;
    }
    if let Some(path) = &item.local_path {
        return Path::new(path)
            .is_absolute()
            .then(|| crate::local_file_item(Path::new(path)));
    }
    if !matches!(
        item.source,
        MediaSource::Youtube | MediaSource::Soundcloud | MediaSource::Direct
    ) {
        return None;
    }
    let mut url = item.url.clone()?;
    if !matches!(url.scheme(), "http" | "https")
        || !url.username().is_empty()
        || url.password().is_some()
    {
        return None;
    }
    // A watch URL needs only the public YouTube id. Other URLs may include
    // credentials in a query or signed tokens in their path. Only retain
    // public provider pages for the online index.
    let host = url.host_str()?;
    if host == "youtube.com" || host.ends_with(".youtube.com") || host == "youtu.be" {
        let video = url
            .query_pairs()
            .find(|(k, _)| k == "v")
            .map(|(_, v)| v.into_owned());
        url.set_query(None);
        if let Some(video) = video {
            url.query_pairs_mut().append_pair("v", &video);
        } else if url.path() == "/watch" {
            return None;
        }
    } else if (host == "soundcloud.com" || host.ends_with(".soundcloud.com"))
        && !url.path_segments()?.any(|part| part.starts_with("s-"))
    {
        url.set_query(None);
    } else {
        return None;
    }
    url.set_fragment(None);
    let mut result = MediaItem::from_direct_link(url.as_str())?;
    result.source = item.source;
    result.kind = item.kind;
    if !item.title.contains("://") {
        result.title.clone_from(&item.title);
    }
    result.channel.clone_from(&item.channel);
    result.duration_seconds = item.duration_seconds;
    Some(result)
}

pub(super) fn save(
    root: &Path,
    item: &MediaItem,
    entries: Vec<TranscriptEntry>,
) -> Result<(), String> {
    let item = clean(item).ok_or_else(|| "URL".to_owned())?;
    let key = item.copy_location().ok_or_else(|| "URL".to_owned())?;
    let name = format!("{:x}.json", Sha256::digest(key.as_bytes()));
    let lines: Vec<_> = entries
        .into_iter()
        .filter(|e| e.start.is_finite() && e.start >= 0. && !e.text.trim().is_empty())
        .map(|e| (e.start, e.text))
        .collect();
    if lines.is_empty() {
        return Err("SRT / VTT".to_owned());
    }
    let bytes = serde_json::to_vec(&Document { item, lines }).map_err(|e| e.to_string())?;
    if bytes.len() > MAX_DOCUMENT {
        return Err(format!("{} MB > 32 MB", bytes.len() / 1_000_000));
    }
    apricot_storage::write_bytes_atomic(&root.join(name), &bytes).map_err(|e| e.to_string())
}

fn documents(root: &Path) -> Result<Vec<PathBuf>, String> {
    if !root.try_exists().map_err(|e| e.to_string())? {
        return Ok(Vec::new());
    }
    let mut paths = Vec::new();
    for file in fs::read_dir(root).map_err(|e| e.to_string())? {
        let file = file.map_err(|e| e.to_string())?;
        let path = file.path();
        if path.extension().is_some_and(|s| s == "json")
            && path
                .file_stem()
                .and_then(|s| s.to_str())
                .is_some_and(|s| s.len() == 64 && s.bytes().all(|c| c.is_ascii_hexdigit()))
            && file.file_type().is_ok_and(|t| t.is_file())
        {
            paths.push(path);
        }
    }
    paths.sort_unstable();
    Ok(paths)
}

pub(super) fn clear(root: &Path, cancel: &AtomicBool) -> Result<(), String> {
    for path in documents(root)? {
        if cancel.load(Ordering::Acquire) {
            break;
        }
        fs::remove_file(path).map_err(|e| e.to_string())?;
    }
    Ok(())
}

pub(super) fn search(
    root: &Path,
    query: &str,
    cancel: &AtomicBool,
) -> Result<(Vec<Hit>, usize), String> {
    let needle = query
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase();
    let mut hits = Vec::new();
    let mut skipped = 0;
    if needle.is_empty() {
        return Ok((hits, skipped));
    }
    for path in documents(root)? {
        if cancel.load(Ordering::Acquire) || hits.len() >= LIMIT {
            break;
        }
        if !fs::metadata(&path).is_ok_and(|m| m.len() <= MAX_DOCUMENT as u64) {
            skipped += 1;
            continue;
        }
        let Ok(document) = apricot_storage::read_json::<Document>(&path) else {
            skipped += 1;
            continue;
        };
        let Some(item) = clean(&document.item) else {
            skipped += 1;
            continue;
        };
        let mut text = String::new();
        let mut starts = Vec::with_capacity(document.lines.len());
        // A spoken phrase can straddle two or more subtitle cues.
        for (_, line) in &document.lines {
            starts.push(text.len());
            text.push_str(&line.to_lowercase());
            text.push(' ');
        }
        let mut previous = None;
        for (at, _) in text.match_indices(&needle) {
            if hits.len() >= LIMIT || cancel.load(Ordering::Acquire) {
                break;
            }
            let index = starts
                .partition_point(|start| *start <= at)
                .saturating_sub(1);
            if previous == Some(index) {
                continue;
            }
            previous = Some(index);
            let seconds = document.lines[index].0;
            if !seconds.is_finite() || seconds < 0. {
                continue;
            }
            let end = starts.partition_point(|start| *start < at + needle.len());
            let left = index.saturating_sub(1);
            let right = (end + 1).min(document.lines.len());
            let mut context = document.lines[left..right]
                .iter()
                .map(|(_, s)| s.as_str())
                .collect::<Vec<_>>()
                .join(" ");
            if context.len() > 800 {
                let from = text.ceil_char_boundary(at.saturating_sub(90));
                let to = text.floor_char_boundary((at + needle.len() + 140).min(text.len()));
                context = format!("…{}…", &text[from..to]);
            }
            hits.push(Hit {
                item: item.clone(),
                seconds,
                context,
            });
        }
    }
    hits.sort_by(|a, b| {
        a.item
            .title
            .cmp(&b.item.title)
            .then_with(|| a.seconds.total_cmp(&b.seconds))
    });
    Ok((hits, skipped))
}

#[cfg(test)]
mod tests {
    use super::*;
    use apricot_app::transcript::parse_transcript;
    const SRT: &str = "00:00:02,200 --> 00:00:04,000\nUvod\n\n00:00:04,100 --> 00:00:09,000\nStandardni\n\n00:00:09,500 --> 00:00:12,000\nodklon znaša pet.\n";

    #[test]
    fn search_across_files_and_cue_boundary_preserves_start_and_context() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for name in ["B.mp3", "A.m4a", "A.m4a"] {
            save(
                root,
                &crate::local_file_item(&root.join(name)),
                parse_transcript(SRT),
            )
            .unwrap();
        }
        let cancel = AtomicBool::new(false);
        let (hits, skipped) = search(root, " Standardni  ODKLON ", &cancel).unwrap();
        assert_eq!((hits.len(), skipped), (2, 0));
        assert_eq!(hits[0].item.title, "A");
        assert!((hits[0].seconds - 4.1).abs() < 0.001);
        assert!(hits[0].context.contains("Uvod Standardni odklon"));
        assert_eq!(search(root, "ZNAŠA", &cancel).unwrap().0.len(), 2);
        let untouched = root.join("other.json");
        fs::write(&untouched, "{}").unwrap();
        clear(root, &cancel).unwrap();
        assert!(untouched.exists());
        assert!(search(root, "odklon", &cancel).unwrap().0.is_empty());
    }
    #[test]
    fn online_index_strips_ephemeral_and_private_data() {
        let mut item =
            MediaItem::from_direct_link("https://www.youtube.com/watch?v=vid&token=secret")
                .unwrap();
        item.stream_url = item.url.clone();
        item.metadata.insert("http_headers".into(), "secret".into());
        let copy = clean(&item).unwrap();
        assert_eq!(
            copy.copy_location().as_deref(),
            Some("https://www.youtube.com/watch?v=vid")
        );
        assert!(!serde_json::to_string(&copy).unwrap().contains("secret"));
        item.metadata
            .insert("apricot_private_address".into(), true.into());
        assert!(clean(&item).is_none());
    }
}
