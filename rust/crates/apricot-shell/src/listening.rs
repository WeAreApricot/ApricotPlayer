//! Shared keyboard-driven listening browser. Each search owns its workers and
//! receives into fixed source groups, never replacing the focused list.
use crate::{
    FeatureForm, FormField,
    listening_smart::{self, AccountLibrary, SmartLists, SmartRows, SpotifyLibrary},
    quick_preview::ListPreview,
    sources::{RowRefresh, SourceAction, SourceBrowser, SourceSelection, SourcesUi},
};
use apricot_app::{
    Application,
    listening::{self, Preferences, Rule},
};
use apricot_core::{MediaItem, MediaSource, SongOrder, TranslationCatalog};
use apricot_media::{YoutubeSearchKind, YoutubeSessionConfig};
use apricot_platform::{
    YoutubeSearchService, YoutubeSearchServiceUpdate,
    radio::{RadioCategory, RadioClient, RadioFilters, RadioRequest},
};
use apricot_playback::PlaybackRuntime;
use std::{
    cell::RefCell,
    collections::{HashMap, HashSet},
    path::PathBuf,
    rc::Rc,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, TryRecvError},
    },
    thread,
    time::{Duration, Instant},
};

/// The groups by position: listen later, podcast episodes and local files.
const INBOX: usize = 2;
const EPISODES: usize = 4;
const FILES: usize = 5;

type Rows = Vec<MediaItem>;
pub enum Selection {
    Play(Rows, usize, Option<f64>),
    Transcripts,
}

/// How the list of a smart playlist was left.
enum Picked {
    Play(Selection),
    Sort(SongOrder),
}

pub struct Listening {
    catalog: TranslationCatalog,
    dir: PathBuf,
    prefs: Preferences,
    groups: Vec<(&'static str, Rows)>,
    positions: HashMap<String, f64>,
    proxy: String,
    config: YoutubeSessionConfig,
    spotify: Option<Arc<apricot_spotify::SpotifyService>>,
    /// Measures the tempo of songs for smart playlists.
    ffmpeg: Option<PathBuf>,
    local: Option<Job>,
    /// The files of the open folder, kept when the chosen folders change.
    opened_files: Rows,
    shortcuts: [(&'static str, String); 2],
    preview: ListPreview,
}

pub(crate) struct Job<T = Rows> {
    result: Receiver<Result<T, String>>,
    cancel: Arc<AtomicBool>,
    ready: Option<Result<T, String>>,
}
impl<T> Drop for Job<T> {
    fn drop(&mut self) {
        self.cancel.store(true, Ordering::Release);
    }
}
impl<T: Send + 'static> Job<T> {
    pub(crate) fn new(result: Receiver<Result<T, String>>) -> Self {
        Self {
            result,
            cancel: Arc::default(),
            ready: None,
        }
    }
    pub(crate) fn spawn(
        work: impl FnOnce(&AtomicBool) -> Result<T, String> + Send + 'static,
    ) -> Self {
        let (tx, rx) = mpsc::channel();
        let job = Self::new(rx);
        let cancel = job.cancel.clone();
        thread::spawn(move || {
            let _ = tx.send(work(&cancel));
        });
        job
    }
    pub(crate) fn get(&mut self) -> Option<&Result<T, String>> {
        if self.ready.is_none() {
            self.ready = match self.result.try_recv() {
                Ok(r) => Some(r),
                Err(TryRecvError::Disconnected) => Some(Err(String::new())),
                Err(TryRecvError::Empty) => None,
            };
        }
        self.ready.as_ref()
    }
    /// The answer, once it came.
    pub(crate) fn take(mut self) -> Option<Result<T, String>> {
        self.ready.take()
    }
}
impl Job {
    fn online(config: YoutubeSessionConfig, query: String, kind: YoutubeSearchKind) -> Self {
        Self::spawn(move |cancel| {
            let path = crate::youtube::components_directory().ok_or_else(String::new)?;
            let mut service = YoutubeSearchService::default();
            service
                .start(&path, config, 1, query, kind, 25)
                .map_err(|e| e.to_string())?;
            let start = Instant::now();
            while !cancel.load(Ordering::Acquire) && start.elapsed() < Duration::from_secs(60) {
                match service.poll().map_err(|e| e.to_string())? {
                    Some(YoutubeSearchServiceUpdate::Results { items, .. }) => return Ok(items),
                    Some(YoutubeSearchServiceUpdate::Failed { message, .. }) => {
                        return Err(message);
                    }
                    _ => thread::sleep(Duration::from_millis(40)),
                }
            }
            service.cancel();
            Err(String::new())
        })
    }
}

fn deduplicate(items: &mut Rows) {
    let mut seen = HashSet::new();
    items.retain(|i| i.is_playable() && listening::identity(i).is_some_and(|k| seen.insert(k)));
}
/// Where an item's saved position is kept, however its file was found.
fn position_key(item: &MediaItem) -> Option<String> {
    item.copy_location().map(|k| listening::plain_location(&k))
}
fn matches_query(item: &MediaItem, q: &str) -> bool {
    let hay = format!(
        "{} {} {} {}",
        item.title,
        item.channel,
        item.local_path.as_deref().unwrap_or_default(),
        item.metadata
            .get("album")
            .and_then(|v| v.as_str())
            .unwrap_or_default()
    )
    .to_lowercase();
    q.split_whitespace().all(|word| hay.contains(word))
}

/// The local files that no longer exist. A drive or share that is away does
/// not hold up the list: what is not known in time stays listed.
fn gone_files(keys: &[String]) -> HashSet<String> {
    let paths: Vec<_> = keys
        .iter()
        .filter(|key| std::path::Path::new(key).is_absolute())
        .cloned()
        .collect();
    let mut left = paths.len();
    let (sender, receiver) = mpsc::channel();
    thread::spawn(move || {
        // Shares last: a slow one must not hide the answers of the others.
        let (shares, files): (Vec<_>, Vec<_>) =
            paths.into_iter().partition(|key| key.starts_with(r"\\"));
        for key in files.into_iter().chain(shares) {
            let exists = std::path::Path::new(&key).is_file();
            if sender.send((key, exists)).is_err() {
                return;
            }
        }
    });
    let deadline = Instant::now() + Duration::from_millis(200);
    let mut gone = HashSet::new();
    while left > 0
        && let Ok((key, exists)) =
            receiver.recv_timeout(deadline.saturating_duration_since(Instant::now()))
    {
        left -= 1;
        if !exists {
            gone.insert(key);
        }
    }
    gone
}

/// Spotify music starts at its beginning, so it is never unfinished
/// (`Application::playback_resume_position`).
fn resumes(item: &MediaItem) -> bool {
    item.source != MediaSource::Spotify
        || item.metadata.get("kind").and_then(|kind| kind.as_str()) == Some("spotify_episode")
}

/// One universal search. The groups stay in place while their answers come:
/// only their labels change.
struct Search {
    query: String,
    names: Vec<String>,
    found: Vec<Rows>,
    files: Rows,
    /// The folders to include, while they are read.
    scan: Option<Job>,
    scan_error: Option<String>,
    jobs: Vec<Job>,
    loading: String,
    failed: String,
}

impl Search {
    fn matching(items: &[MediaItem], query: &str) -> Rows {
        items
            .iter()
            .filter(|item| matches_query(item, query))
            .cloned()
            .collect()
    }

    fn take_files(&mut self) {
        if let Some(reply) = self.scan.as_mut().and_then(Job::get) {
            match reply {
                Ok(items) => {
                    self.files.extend(items.iter().cloned());
                    deduplicate(&mut self.files);
                    self.found[FILES] = Self::matching(&self.files, &self.query);
                }
                Err(error) => self.scan_error = Some(error.clone()),
            }
            self.scan = None;
        }
    }

    /// Takes the answers that came and labels every group with how much it
    /// found, so empty ones can be passed.
    fn labels(&mut self) -> Vec<String> {
        self.take_files();
        let local = self.found.iter().enumerate().map(|(index, items)| {
            if index == FILES && self.scan.is_some() {
                self.loading.clone()
            } else if index == FILES && self.scan_error.is_some() {
                format!("{}, {}", items.len(), self.failed)
            } else {
                items.len().to_string()
            }
        });
        let online = self.jobs.iter_mut().map(|job| match job.get() {
            Some(Ok(items)) => items.len().to_string(),
            Some(Err(_)) => self.failed.clone(),
            None => self.loading.clone(),
        });
        self.names
            .iter()
            .zip(local.chain(online))
            .map(|(name, state)| format!("{name}, {state}"))
            .collect()
    }

    /// The rows of a group, or what to say instead of opening it.
    fn open(&mut self, group: usize) -> Result<Rows, (String, bool)> {
        self.take_files();
        let Some(items) = self.found.get(group) else {
            let index = group - self.found.len();
            return match self.jobs.get_mut(index).and_then(Job::get) {
                Some(Ok(items)) => Ok(items.clone()),
                Some(Err(_)) => Err((format!("{}: {}", self.names[group], self.failed), true)),
                None => Err((self.loading.clone(), false)),
            };
        };
        if group == FILES {
            if self.scan.is_some() {
                return Err((self.loading.clone(), false));
            }
            if let Some(error) = &self.scan_error {
                return Err((format!("{} {error}", self.failed), true));
            }
        }
        Ok(items.clone())
    }
}

/// The item of a copied link. A Spotify album or playlist is no single item
/// to listen to later.
fn link_item(text: &str) -> Option<MediaItem> {
    use apricot_core::{SpotifyRef, spotify::SpotifyEntityKind};
    let text = text.trim();
    let Some(reference) = SpotifyRef::parse(text) else {
        // A login in the address would be kept as plain text.
        return MediaItem::from_direct_link(text).filter(|item| {
            item.url
                .as_ref()
                .is_some_and(|url| url.username().is_empty() && url.password().is_none())
        });
    };
    matches!(
        reference.kind,
        SpotifyEntityKind::Track | SpotifyEntityKind::Episode
    )
    .then(|| {
        apricot_spotify::SpotifyTrack {
            uri: reference.to_uri(),
            // The plain address, without what else the link carried.
            title: reference.to_url().unwrap_or_else(|| reference.to_uri()),
            artists: String::new(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 0,
        }
        .media_item()
    })
}

/// Saves a copied link and looks up its name in the background, so the list
/// does not read out an address.
pub fn save_link(
    dir: &std::path::Path,
    c: &TranslationCatalog,
    text: Option<&str>,
    config: YoutubeSessionConfig,
    spotify: Option<&apricot_spotify::SpotifyService>,
) -> String {
    let item = text.and_then(link_item);
    let (added, message) = keep(dir, c, item.as_ref());
    if let Some(item) = item.filter(|_| added) {
        let dir = dir.to_owned();
        let track = spotify
            .filter(|_| item.source == MediaSource::Spotify)
            .map(|service| service.describe(&item.id.0));
        thread::spawn(move || {
            let found = if let Some(track) = track {
                track.recv().ok().map(|track| track.media_item())
            } else if item.starts_through_resolver() {
                crate::quick_preview::resolve(item.clone(), Some(config), &AtomicBool::new(false))
            } else {
                None
            };
            if let Some(found) = found {
                let _ = listening::name_inbox_item(&dir, &item, &found);
            }
        });
    }
    message
}

pub fn save(dir: &std::path::Path, c: &TranslationCatalog, item: Option<&MediaItem>) -> String {
    keep(dir, c, item).1
}

fn keep(dir: &std::path::Path, c: &TranslationCatalog, item: Option<&MediaItem>) -> (bool, String) {
    let Some(item) = item.filter(|i| i.is_playable() && !i.has_private_address()) else {
        return (false, c.text("listen_invalid").into());
    };
    match listening::change_inbox(dir, item, true) {
        Ok(true) => (true, c.text("listen_added").into()),
        Ok(false) => (false, c.text("listen_duplicate").into()),
        Err(e) => (false, format!("{} {e}", c.text("listen_error"))),
    }
}

impl Listening {
    /// # Errors
    ///
    /// Returns a message when a saved list cannot be read; it stays as it is.
    pub fn new(
        app: &Application,
        config: YoutubeSessionConfig,
        spotify: Option<Arc<apricot_spotify::SpotifyService>>,
        playback: Option<&PlaybackRuntime>,
    ) -> Result<Self, String> {
        let dir = app.app_data_folder();
        let prefs = Preferences::load(&dir)?;
        let catalog = apricot_app::embedded_catalog(&app.settings().language);
        let mut positions = HashMap::new();
        if app.settings().resume_playback {
            for (key, v) in app.saved_positions() {
                if let Some(t) = v
                    .as_f64()
                    .or_else(|| v.as_str()?.parse().ok())
                    .filter(|t| t.is_finite() && *t >= 5.0)
                {
                    positions.insert(listening::plain_location(key), t);
                }
            }
        }
        let mut groups = vec![
            ("history", app.history().to_vec()),
            ("favorites", app.favorites().to_vec()),
            ("listen_inbox", listening::inbox_items(&dir)?),
            (
                "playlists",
                app.user_playlists()
                    .iter()
                    .flat_map(|p| p.items.iter().cloned())
                    .collect(),
            ),
            (
                "rss_feeds",
                app.rss_feeds()
                    .iter()
                    .flat_map(|f| f.items.iter().cloned())
                    .collect(),
            ),
            ("listen_files", app.local_folder_session().items().to_vec()),
        ];
        for (_, items) in &mut groups {
            deduplicate(items);
        }
        let shortcut = |id: &str, default: &str| {
            app.settings()
                .keyboard_shortcuts
                .get(id)
                .cloned()
                .unwrap_or_else(|| default.into())
        };
        let shortcuts = [
            ("later", shortcut("listen_later", "Ctrl+Alt+Shift+7")),
            ("quick_preview", shortcut("quick_preview", "F8")),
        ];
        let preview = ListPreview::new(app, playback, config.clone(), spotify.clone());
        let opened_files = groups[FILES].1.clone();
        let mut this = Self {
            dir,
            prefs,
            catalog,
            groups,
            positions,
            proxy: app.settings().proxy.clone(),
            config,
            spotify,
            ffmpeg: apricot_platform::ffmpeg_executable(
                &app.settings().ffmpeg_location,
                crate::player_tools::application_directory().as_deref(),
            ),
            local: None,
            opened_files,
            shortcuts,
            preview,
        };
        this.scan();
        Ok(this)
    }

    fn scan(&mut self) {
        let folders = self.prefs.folders.clone();
        self.local = (!folders.is_empty()).then(|| {
            Job::spawn(move |cancel| {
                let mut rows = Vec::new();
                let mut failed = None;
                for path in folders {
                    if cancel.load(Ordering::Acquire) {
                        break;
                    }
                    // One unplugged drive must not hide the other folders.
                    match apricot_platform::local_media::scan_local_media_folder_with_cancel(
                        &path, cancel,
                    ) {
                        Ok(items) => rows.extend(items),
                        Err(error) => failed = Some(format!("{}: {error}", path.display())),
                    }
                }
                match failed {
                    Some(error) if rows.is_empty() => Err(error),
                    _ => Ok(rows),
                }
            })
        });
    }

    fn update_files(&mut self, ui: &mut dyn SourcesUi) -> bool {
        if let Some(job) = self.local.as_mut() {
            let Some(result) = job.get() else {
                return false;
            };
            match result {
                Ok(items) => {
                    self.groups[FILES].1.extend(items.iter().cloned());
                    deduplicate(&mut self.groups[FILES].1);
                }
                Err(e) => ui.error(&format!("{} {e}", self.catalog.text("listen_error"))),
            }
            self.local = None;
        }
        true
    }

    fn t<'a>(&'a self, key: &'a str) -> &'a str {
        self.catalog.text(key)
    }
    fn choose(
        &self,
        ui: &mut dyn SourcesUi,
        title: &str,
        rows: Vec<String>,
        selected: usize,
        actions: &[(&'static str, &str)],
        preview: Option<ListPreview>,
    ) -> Option<SourceSelection> {
        self.choose_live(ui, title, rows, selected, actions, preview, None)
    }
    #[allow(clippy::too_many_arguments)] // One list with its options.
    fn choose_live(
        &self,
        ui: &mut dyn SourcesUi,
        title: &str,
        rows: Vec<String>,
        selected: usize,
        actions: &[(&'static str, &str)],
        preview: Option<ListPreview>,
        refresh: Option<RowRefresh>,
    ) -> Option<SourceSelection> {
        let browser = self.list(title, rows, selected, actions, preview, refresh);
        self.browse(ui, &browser)
    }
    fn browse(&self, ui: &mut dyn SourcesUi, browser: &SourceBrowser) -> Option<SourceSelection> {
        if browser.rows.is_empty() {
            ui.status(self.t("listen_empty"), true);
            return None;
        }
        ui.browse(browser)
    }
    fn list(
        &self,
        title: &str,
        rows: Vec<String>,
        selected: usize,
        actions: &[(&'static str, &str)],
        preview: Option<ListPreview>,
        refresh: Option<RowRefresh>,
    ) -> SourceBrowser {
        SourceBrowser {
            title: self.t("listening").into(),
            list_name: title.into(),
            prompt: self.t("sources_browser_prompt").into(),
            rows,
            selected,
            actions: actions
                .iter()
                .map(|(id, label)| SourceAction {
                    id,
                    label: self.t(label).into(),
                    shortcut: self
                        .shortcuts
                        .iter()
                        .find(|(action, _)| action == id)
                        .map(|(_, shortcut)| shortcut.clone())
                        .unwrap_or_default(),
                    row_labels: Vec::new(),
                    choices: Vec::new(),
                    chosen: None,
                })
                .collect(),
            actions_button: self.t("sources_actions").into(),
            back_button: self.t("sources_back").into(),
            preview,
            refresh,
        }
    }
    /// The saved items after a change made in these lists.
    fn reload_inbox(&mut self) {
        if let Ok(items) = listening::inbox_items(&self.dir) {
            self.groups[INBOX].1 = items;
        }
    }
    /// The songs of a smart playlist, to play or to sort.
    fn smart_songs(
        &mut self,
        ui: &mut dyn SourcesUi,
        name: &str,
        rows: &mut SmartRows,
        order: SongOrder,
    ) -> Option<Picked> {
        let title = apricot_app::spotify::sorted_title(&self.catalog, name, order);
        let mut index = 0;
        loop {
            let labels = rows.items.iter().map(|item| {
                listening_smart::row_label(item, rows.tempo(item), &rows.liked, &self.catalog)
            });
            let labels = labels.collect();
            self.preview.set_items(&rows.items);
            let mut actions = vec![
                ("play", "play"),
                ("later", "shortcut_listen_later"),
                ("quick_preview", "shortcut_quick_preview"),
                ("sort", "song_order"),
            ];
            if order.by_tempo() {
                actions.push(("wrong_tempo", "song_tempo_wrong"));
            }
            let preview = Some(self.preview.clone());
            let mut browser = self.list(&title, labels, index, &actions, preview, None);
            for action in browser
                .actions
                .iter_mut()
                .filter(|action| action.id == "sort")
            {
                action.choices = apricot_app::spotify::song_order_labels(&self.catalog);
                action.chosen = SongOrder::ALL.iter().position(|other| *other == order);
            }
            let choice = self.browse(ui, &browser)?;
            index = choice.index;
            let chosen = choice.action.strip_prefix("sort:");
            if let Some(chosen) = chosen.and_then(|index| index.parse::<usize>().ok()) {
                if let Some(chosen) = SongOrder::ALL.get(chosen).copied()
                    && chosen != order
                    && self.measuring_agreed(ui, chosen, &rows.items)
                {
                    return Some(Picked::Sort(chosen));
                }
                continue;
            }
            match choice.action.as_str() {
                "wrong_tempo" => {
                    let chosen = apricot_storage::TempoCorrectionFile::new(&self.dir);
                    let spotify = self.spotify.as_deref();
                    match rows.correct_tempo(index, order, spotify, &chosen) {
                        Ok(Some((tempo, row))) => {
                            index = row;
                            let text = apricot_app::spotify::tempo_changed_message(
                                &self.catalog,
                                tempo,
                                row,
                                rows.items.len(),
                            );
                            ui.status(&text, true);
                        }
                        Ok(None) => ui.status(self.t("bpm_not_available"), true),
                        Err(error) => ui.error(&error.to_string()),
                    }
                }
                "later" => {
                    let item = rows.items.get(index);
                    ui.status(&save(&self.dir, &self.catalog, item), true);
                    self.reload_inbox();
                }
                _ => {
                    return Some(Picked::Play(Selection::Play(
                        rows.items.clone(),
                        index,
                        None,
                    )));
                }
            }
        }
    }

    /// Asks before very many Spotify songs are measured for the first time.
    fn measuring_agreed(
        &self,
        ui: &mut dyn SourcesUi,
        order: SongOrder,
        items: &[MediaItem],
    ) -> bool {
        let library = self.spotify_library().filter(|_| order.by_tempo());
        let songs = listening_smart::spotify_songs(items);
        library
            .and_then(|service| service.measuring_cost_of(&songs))
            .is_none_or(|cost| {
                ui.ask_yes_no(&apricot_app::spotify::measuring_question(
                    &self.catalog,
                    cost,
                ))
            })
    }

    fn rows(
        &mut self,
        ui: &mut dyn SourcesUi,
        title: &str,
        mut items: Rows,
        inbox: bool,
        resume: bool,
    ) -> Option<Selection> {
        let mut index = 0;
        loop {
            let labels = items
                .iter()
                .map(|i| {
                    let mut label = i.title.clone();
                    if !i.channel.is_empty() {
                        label.push_str(", ");
                        label.push_str(&i.channel);
                    }
                    if resume && let Some(t) = position_key(i).and_then(|k| self.positions.get(&k))
                    {
                        label.push_str(", ");
                        label.push_str(&self.progress(*t, i.duration_seconds));
                    }
                    label
                })
                .collect();
            let action = if inbox {
                ("remove", "remove")
            } else {
                ("later", "shortcut_listen_later")
            };
            self.preview.set_items(&items);
            let choice = self.choose(
                ui,
                title,
                labels,
                index,
                &[
                    ("play", "play"),
                    action,
                    ("quick_preview", "shortcut_quick_preview"),
                ],
                Some(self.preview.clone()),
            )?;
            index = choice.index;
            let item = items.get(index)?;
            match choice.action.as_str() {
                "remove" => match listening::change_inbox(&self.dir, item, false) {
                    Ok(_) => {
                        self.reload_inbox();
                        items.remove(index);
                        index = index.min(items.len().saturating_sub(1));
                    }
                    Err(e) => ui.error(&e),
                },
                "later" => {
                    ui.status(&save(&self.dir, &self.catalog, Some(item)), true);
                    self.reload_inbox();
                }
                _ => {
                    let start = if resume {
                        position_key(item).and_then(|k| self.positions.get(&k).copied())
                    } else {
                        None
                    };
                    return Some(Selection::Play(items, index, start));
                }
            }
        }
    }

    /// How far an unfinished item is: "63%, Remaining 24:10".
    fn progress(&self, at: f64, total: Option<f64>) -> String {
        if let Some(total) = total.filter(|total| *total > at) {
            let left = self
                .t("time_remaining_status")
                .replace("{time}", &crate::format_duration(total - at));
            format!("{:.0}%, {left}", 100.0 * at / total)
        } else {
            self.t("time_elapsed_status")
                .replace("{time}", &crate::format_duration(at))
        }
    }

    fn unfinished(&self) -> Rows {
        let mut result = Vec::new();
        let mut missing = self.positions.clone();
        for (_, items) in &self.groups {
            for i in items {
                if position_key(i).is_some_and(|key| missing.remove(&key).is_some()) && resumes(i) {
                    result.push(i.clone());
                }
            }
        }
        // Positions may sync independently of history. Recover local files and
        // public links when no matching collection is available on this device.
        let mut missing: Vec<_> = missing.into_keys().collect();
        missing.sort_unstable();
        let gone = gone_files(&missing);
        for key in &missing {
            let path = std::path::Path::new(key);
            if path.is_absolute() {
                if !gone.contains(key) {
                    result.push(crate::local_file_item(path));
                }
            } else if key.contains("open.spotify.com") {
                // Spotify needs its own item, not a web link.
            } else if let Some(i) =
                MediaItem::from_direct_link(key).filter(|i| !i.has_private_address())
            {
                result.push(i);
            }
        }
        result
    }

    pub fn open(&mut self, ui: &mut dyn SourcesUi, search: bool) -> Option<Selection> {
        if search {
            return self.search(ui);
        }
        let mut selected = 0;
        loop {
            self.update_files(ui);
            let keys = [
                "shortcut_universal_search",
                "listen_continue",
                "listen_inbox",
                "listen_smart",
                "speech_index_title",
                "listen_folders",
                "listen_auto",
            ];
            let mut rows: Vec<_> = keys.iter().map(|k| self.t(k).to_string()).collect();
            rows[6] = self.auto_remove_label();
            selected = self
                .choose(
                    ui,
                    self.t("listen_lists"),
                    rows,
                    selected,
                    &[("open", "open")],
                    None,
                )?
                .index;
            let pick = match selected {
                0 => self.search(ui),
                1 => {
                    let title = self.t(keys[1]).to_owned();
                    self.rows(ui, &title, self.unfinished(), false, true)
                }
                2 => match listening::inbox_items(&self.dir) {
                    Ok(items) => {
                        let title = self.t(keys[2]).to_owned();
                        self.rows(ui, &title, items, true, false)
                    }
                    Err(e) => {
                        ui.error(&e);
                        None
                    }
                },
                3 => self.smart(ui),
                4 => Some(Selection::Transcripts),
                5 => {
                    self.folders(ui);
                    None
                }
                6 => {
                    let mut p = self.prefs.clone();
                    p.remove_finished = !p.remove_finished;
                    self.persist(ui, p);
                    ui.status(&self.auto_remove_label(), true);
                    None
                }
                _ => None,
            };
            if pick.is_some() {
                return pick;
            }
        }
    }

    fn auto_remove_label(&self) -> String {
        let state = if self.prefs.remove_finished {
            "yes"
        } else {
            "no"
        };
        format!("{}: {}", self.t("listen_auto"), self.t(state))
    }

    fn persist(&mut self, ui: &mut dyn SourcesUi, prefs: Preferences) {
        match prefs.save(&self.dir) {
            Ok(()) => self.prefs = prefs,
            Err(e) => ui.error(&e),
        }
    }
    fn folders(&mut self, ui: &mut dyn SourcesUi) {
        loop {
            let mut rows = vec![self.t("playlist_editor_add_folder").to_owned()];
            rows.extend(self.prefs.folders.iter().map(|p| p.display().to_string()));
            let Some(ch) = self.choose(
                ui,
                self.t("listen_folders"),
                rows,
                0,
                &[("open", "open")],
                None,
            ) else {
                return;
            };
            let mut prefs = self.prefs.clone();
            if ch.index == 0 {
                let Some(dir) = ui.choose_folder(self.t("playlist_editor_add_folder")) else {
                    continue;
                };
                if !prefs.folders.contains(&dir) {
                    prefs.folders.push(dir);
                }
            } else if ui.ask_yes_no(self.t("listen_forget_folder")) {
                prefs.folders.remove(ch.index - 1);
            } else {
                continue;
            }
            self.persist(ui, prefs);
            self.groups[FILES].1.clone_from(&self.opened_files);
            self.scan();
        }
    }

    /// Asks for a new smart playlist. After a mistake the form comes back as
    /// it was, with the focus in the field to correct.
    fn new_rule(
        &self,
        ui: &mut dyn SourcesUi,
        rules: &[String],
        defaults: &[Rule],
    ) -> Option<(String, Rule)> {
        // The days and the BPM range are the user's here.
        let mut rule_names = rules.to_vec();
        rule_names[0] = self.t("listen_rule_old").into();
        rule_names[4] = self.t("listen_rule_tempo").into();
        let mut form = FeatureForm::localized(
            &self.catalog,
            self.t("listen_new"),
            vec![
                FormField::text("name", self.t("playlist_name"), ""),
                FormField::choice("rule", self.t("listen_rule"), rule_names, 0),
                FormField::number("days", self.t("listen_days"), 180.0, 1.0, 36500.0),
                FormField::number("lo", "BPM min", 120.0, 1.0, 500.0),
                FormField::number("hi", "BPM max", 130.0, 1.0, 500.0),
            ],
        );
        loop {
            let values = ui.form(&form)?;
            let name = values["name"].text()?.trim();
            let mut rule = defaults.get(values["rule"].choice()?)?.clone();
            let taken = |(other, _): &(String, Rule)| other.eq_ignore_ascii_case(name);
            let wrong = if name.is_empty() || self.prefs.rules.iter().any(taken) {
                Some(("name", self.t("listen_name_error")))
            } else {
                match &mut rule {
                    Rule::Tempo(lo, hi) => {
                        *lo = values["lo"].number()?;
                        *hi = values["hi"].number()?;
                        (*lo > *hi).then_some(("lo", "BPM min > BPM max"))
                    }
                    Rule::NotPlayed(days) => {
                        *days = values["days"].number()?;
                        None
                    }
                    _ => None,
                }
            };
            let Some((field, message)) = wrong else {
                return Some((name.into(), rule));
            };
            ui.error(message);
            form.keep(&values, field);
        }
    }

    /// The items of the smart playlist in `row`, or `None` while its songs
    /// from Spotify load.
    fn smart_rows(
        &self,
        ui: &mut dyn SourcesUi,
        rule: Rule,
        order: SongOrder,
        lists: &mut SmartLists,
        row: usize,
    ) -> Option<SmartRows> {
        let items = if matches!(rule, Rule::UnplayedEpisodes) {
            self.groups[EPISODES].1.clone()
        } else {
            self.groups
                .iter()
                .flat_map(|(_, items)| items.iter().cloned())
                .collect()
        };
        let now = crate::unix_timestamp();
        let uses_library = rule.uses_library();
        let mut items = if uses_library {
            items
        } else {
            rule.select(items, now)
        };
        // Without the library only the marks "liked" come from Spotify.
        let library = self
            .spotify_library()
            .filter(|_| uses_library || listening_smart::has_spotify_songs(&items));
        let chosen = apricot_storage::TempoCorrectionFile::new(&self.dir).load();
        if library.is_none() {
            if matches!(rule, Rule::Tempo(..)) {
                listening_smart::use_chosen_tempos(&mut items, &chosen);
            }
            let items = if uses_library {
                rule.select(items, now)
            } else {
                items
            };
            let rows = SmartRows::own(items, None);
            if order == SongOrder::Original {
                return Some(rows);
            }
            return self.sorted_rows(ui, rows, order, lists, row);
        }
        self.load_rows(
            ui,
            order,
            library,
            lists,
            row,
            move |library, cancel| match library {
                Some(library) if uses_library => {
                    listening_smart::select(&rule, items, &chosen, library, now, cancel)
                }
                library => SmartRows::own(items, library.and_then(|l| l.liked(cancel).ok())),
            },
        )
    }

    /// The same songs in another order, or `None` while they are measured.
    fn sorted_rows(
        &self,
        ui: &mut dyn SourcesUi,
        rows: SmartRows,
        order: SongOrder,
        lists: &mut SmartLists,
        row: usize,
    ) -> Option<SmartRows> {
        let library = self.spotify_library();
        self.load_rows(ui, order, library, lists, row, move |_, _| rows)
    }

    /// Runs `songs` and the sorting on a worker.
    fn load_rows(
        &self,
        ui: &mut dyn SourcesUi,
        order: SongOrder,
        library: Option<Arc<apricot_spotify::SpotifyService>>,
        lists: &mut SmartLists,
        row: usize,
        songs: impl FnOnce(Option<&dyn SpotifyLibrary>, &AtomicBool) -> SmartRows + Send + 'static,
    ) -> Option<SmartRows> {
        let asked_again = lists.is_loading(row);
        let progress = lists.progress(row);
        let ffmpeg = self.ffmpeg.clone();
        let chosen = apricot_storage::TempoCorrectionFile::new(&self.dir).load();
        let opened = lists.open(row, || {
            Job::spawn(move |cancel| {
                let library = library.map(|service| AccountLibrary {
                    service,
                    ffmpeg: ffmpeg.clone(),
                    progress: Arc::clone(&progress),
                });
                let library = library.as_ref().map(|l| l as &dyn SpotifyLibrary);
                let rows = songs(library, cancel);
                Ok(listening_smart::sort(
                    rows,
                    order,
                    &chosen,
                    library,
                    ffmpeg.as_deref(),
                    &progress,
                    cancel,
                ))
            })
        });
        let Some(opened) = opened else {
            // The first time the row itself changes and says so.
            ui.status(&lists.loading_text(row), asked_again);
            return None;
        };
        if !opened.complete {
            ui.status(&format!("Spotify: {}", self.t("listen_error")), true);
        }
        Some(opened)
    }

    fn smart(&mut self, ui: &mut dyn SourcesUi) -> Option<Selection> {
        let keys = [
            "listen_old",
            "listen_top",
            "listen_downloads",
            "listen_unplayed",
            "listen_tempo",
            "listen_random",
        ];
        let defaults = [
            Rule::NotPlayed(180.0),
            Rule::TopMonth,
            Rule::Downloads,
            Rule::UnplayedEpisodes,
            Rule::Tempo(120.0, 130.0),
            Rule::Surprise,
        ];
        // Ready by the time a playlist is chosen.
        let _liked = self
            .spotify_library()
            .map(|library| Job::spawn(move |cancel| library.liked_uris(cancel)));
        let mut selected = 0;
        let lists = Rc::new(RefCell::new(SmartLists::new(
            self.t("sources_loading").into(),
            self.t("listen_error").into(),
        )));
        loop {
            let mut rows: Vec<_> = keys.iter().map(|k| self.t(k).to_string()).collect();
            rows.push(self.t("listen_new").into());
            rows.extend(self.prefs.rules.iter().map(|(name, _)| name.clone()));
            lists.borrow_mut().set_names(rows.clone());
            let labels = lists.borrow_mut().labels();
            let live = Rc::clone(&lists);
            let choice = self.choose_live(
                ui,
                self.t("listen_smart"),
                labels,
                selected,
                &[("open", "open"), ("remove", "remove")],
                None,
                Some(RowRefresh::new(move || live.borrow_mut().labels())),
            )?;
            selected = choice.index;
            if choice.action == "remove" {
                if selected > 6 && ui.ask_yes_no(self.t("listen_delete")) {
                    let mut prefs = self.prefs.clone();
                    let (name, _) = prefs.rules.remove(selected - 7);
                    prefs.orders.remove(&name);
                    lists.borrow_mut().clear();
                    self.persist(ui, prefs);
                    selected = 0;
                }
                continue;
            }
            if selected == 6 {
                if let Some(rule) = self.new_rule(ui, &rows[..6], &defaults) {
                    let mut prefs = self.prefs.clone();
                    prefs.rules.push(rule);
                    self.persist(ui, prefs);
                    selected = self.prefs.rules.len() + 6;
                }
                continue;
            }
            let rule = if selected < 6 {
                defaults[selected].clone()
            } else {
                self.prefs.rules.get(selected - 7)?.1.clone()
            };
            // Episodes never come from the folders.
            if rule != Rule::UnplayedEpisodes && !self.update_files(ui) {
                ui.status(self.t("sources_loading"), true);
                continue;
            }
            let key = keys
                .get(selected)
                .map_or(rows[selected].as_str(), |key| key);
            let mut order = self.prefs.orders.get(key).copied().unwrap_or_default();
            let mut opened =
                self.smart_rows(ui, rule.clone(), order, &mut lists.borrow_mut(), selected);
            while let Some(mut songs) = opened {
                match self.smart_songs(ui, &rows[selected], &mut songs, order) {
                    Some(Picked::Play(play)) => return Some(play),
                    Some(Picked::Sort(other)) => order = other,
                    None => break,
                }
                let mut prefs = self.prefs.clone();
                let mut lists = lists.borrow_mut();
                opened = if order == SongOrder::Original {
                    prefs.orders.remove(key);
                    self.smart_rows(ui, rule.clone(), order, &mut lists, selected)
                } else {
                    prefs.orders.insert(key.to_owned(), order);
                    self.sorted_rows(ui, songs, order, &mut lists, selected)
                };
                self.persist(ui, prefs);
            }
        }
    }

    /// The Spotify account, if there is one to read.
    fn spotify_library(&self) -> Option<Arc<apricot_spotify::SpotifyService>> {
        self.spotify
            .as_ref()
            .filter(|service| !service.accounts().accounts.is_empty())
            .cloned()
    }

    /// The online searches of one query, each on its own thread.
    fn online_jobs(&self, q: &str) -> Vec<(String, Job)> {
        let mut jobs = Vec::new();
        jobs.push((
            "YouTube".to_owned(),
            Job::online(self.config.clone(), q.to_owned(), YoutubeSearchKind::Video),
        ));
        jobs.push((
            "SoundCloud".to_owned(),
            Job::online(
                self.config.clone(),
                q.to_owned(),
                YoutubeSearchKind::SoundcloudTrack,
            ),
        ));
        // Without an account there is nothing to wait for.
        if let Some(s) = self.spotify_library() {
            jobs.push((
                "Spotify".to_owned(),
                Job::new(s.listening_search(q.to_owned())),
            ));
        }
        let proxy = self.proxy.clone();
        let query = q.to_owned();
        jobs.push((
            self.t("radio").to_owned(),
            Job::spawn(move |_| {
                let client = RadioClient::new((!proxy.is_empty()).then_some(proxy.as_str()))
                    .map_err(|e| format!("{e:?}"))?;
                let page = client
                    .stations(&RadioRequest {
                        category: RadioCategory::default(),
                        search: query,
                        global_filters: RadioFilters::default(),
                        local_filters: RadioFilters::default(),
                        offset: 0,
                    })
                    .map_err(|e| format!("{e:?}"))?;
                Ok(page
                    .stations
                    .iter()
                    .filter_map(apricot_platform::radio::Station::media)
                    .collect())
            }),
        ));
        jobs
    }

    fn search(&mut self, ui: &mut dyn SourcesUi) -> Option<Selection> {
        let title = self.t("shortcut_universal_search").to_owned();
        let mut form = FeatureForm::localized(
            &self.catalog,
            &title,
            vec![
                FormField::text("query", self.t("search_query"), ""),
                FormField::checkbox("online", self.t("listen_online"), true),
            ],
        );
        form.submit = self.t("search").into();
        let values = ui.form(&form)?;
        let q = values["query"].text()?.trim().to_owned();
        if q.is_empty() {
            ui.error(self.t("enter_query"));
            return None;
        }
        let jobs = if values["online"].checked()? {
            self.online_jobs(&q)
        } else {
            Vec::new()
        };
        let query = q.to_lowercase();
        let (online, jobs): (Vec<_>, Vec<_>) = jobs.into_iter().unzip();
        let search = Rc::new(RefCell::new(Search {
            names: self
                .groups
                .iter()
                .map(|(key, _)| self.t(key).to_owned())
                .chain(online)
                .collect(),
            found: self
                .groups
                .iter()
                .map(|(_, items)| Search::matching(items, &query))
                .collect(),
            query,
            files: self.groups[FILES].1.clone(),
            scan: self.local.take(),
            scan_error: None,
            jobs,
            loading: self.t("sources_loading").into(),
            failed: self.t("listen_error").into(),
        }));
        let pick = self.search_groups(ui, &format!("{title} – {q}"), &search);
        // The other lists use the files this search read, or wait for them.
        let mut search = search.borrow_mut();
        self.groups[FILES].1 = std::mem::take(&mut search.files);
        let failed = search.scan_error.take().map(|error| {
            let mut job = Job::new(mpsc::channel().1);
            job.ready = Some(Err(error));
            job
        });
        self.local = search.scan.take().or(failed);
        pick
    }

    fn search_groups(
        &mut self,
        ui: &mut dyn SourcesUi,
        title: &str,
        search: &Rc<RefCell<Search>>,
    ) -> Option<Selection> {
        let mut selected = 0;
        loop {
            let labels = search.borrow_mut().labels();
            let live = Rc::clone(search);
            selected = self
                .choose_live(
                    ui,
                    title,
                    labels,
                    selected,
                    &[("open", "open")],
                    None,
                    Some(RowRefresh::new(move || live.borrow_mut().labels())),
                )?
                .index;
            let opened = search.borrow_mut().open(selected);
            let items = match opened {
                Ok(items) => items,
                Err((message, true)) => {
                    ui.error(&message);
                    continue;
                }
                Err((message, false)) => {
                    ui.status(&message, true);
                    continue;
                }
            };
            let name = search.borrow().names[selected].clone();
            if let Some(play) = self.rows(ui, &name, items, false, false) {
                return Some(play);
            }
            let mut search = search.borrow_mut();
            search.found[INBOX] = Search::matching(&self.groups[INBOX].1, &search.query);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn search_combines_terms_and_ignores_case() {
        let mut i = crate::local_file_item(std::path::Path::new("Pink Floyd/Time.mp3"));
        i.channel = "Live".into();
        assert!(matches_query(&i, "time pink live"));
        assert!(!matches_query(&i, "time pink studio"));
    }
    #[test]
    fn copied_links_become_playable_items() {
        let track = link_item(" https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=x ")
            .expect("track");
        assert_eq!(track.source, MediaSource::Spotify);
        let secret = link_item("https://me:secret@open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC");
        assert!(secret.is_none_or(|item| !format!("{item:?}").contains("secret")));
        assert!(link_item("https://open.spotify.com/album/4uLU6hMCjMI75M1A2tKUQC").is_none());
        assert!(link_item("https://example.org/a.mp3").is_some());
        assert!(link_item("C:/music/a.mp3").is_none());
        assert!(link_item("https://me:secret@example.org/a.mp3").is_none());
        assert!(link_item("hello").is_none());
    }
    #[test]
    fn group_labels_change_when_their_answers_come() {
        let mut found = crate::local_file_item(std::path::Path::new("C:/music/Time.mp3"));
        found.title = "Time".into();
        let (files, scan) = mpsc::channel();
        let (web, online) = mpsc::channel();
        let search = Rc::new(RefCell::new(Search {
            query: "time".into(),
            names: ["a", "b", "c", "d", "e", "Files", "Web"]
                .map(String::from)
                .into(),
            found: vec![Rows::new(); 6],
            files: Rows::new(),
            scan: Some(Job::new(scan)),
            scan_error: None,
            jobs: vec![Job::new(online)],
            loading: "Loading".into(),
            failed: "Error".into(),
        }));
        let mut rows = search.borrow_mut().labels();
        assert_eq!(rows[4..], ["e, 0", "Files, Loading", "Web, Loading"]);
        assert!(matches!(search.borrow_mut().open(FILES), Err((_, false))));
        let live = Rc::clone(&search);
        let refresh = RowRefresh::new(move || live.borrow_mut().labels());
        assert!(refresh.changes(&mut rows).is_empty());
        files.send(Ok(vec![found])).unwrap();
        assert_eq!(refresh.changes(&mut rows), [(FILES, "Files, 1".to_owned())]);
        web.send(Err("offline".into())).unwrap();
        assert_eq!(refresh.changes(&mut rows), [(6, "Web, Error".to_owned())]);
        // One Enter opens the files that came while the list was open.
        assert_eq!(search.borrow_mut().open(FILES).unwrap().len(), 1);
        assert!(matches!(search.borrow_mut().open(6), Err((_, true))));
    }
    #[test]
    fn every_label_exists_in_the_catalog() {
        let catalog = apricot_app::embedded_catalog("en");
        let source = include_str!("listening.rs");
        let code = source.split("#[cfg(test)]").next().unwrap_or_default();
        let mut checked = 0;
        for part in code.split('"').skip(1).step_by(2) {
            if ["listen_", "shortcut_", "sources_", "speech_"]
                .iter()
                .any(|prefix| part.starts_with(prefix))
                && part != "listen_later"
            {
                assert_ne!(catalog.text(part), part, "{part} has no text");
                checked += 1;
            }
        }
        assert!(checked > 30, "{checked}");
        for (id, _) in apricot_app::global_shortcuts::GLOBAL_ACTIONS {
            let key = format!("shortcut_{id}");
            assert_ne!(catalog.text(&key), key);
        }
    }
    /// Answers the lists in order and keeps what they showed.
    #[derive(Default)]
    struct Scripted {
        answers: std::collections::VecDeque<Option<(usize, &'static str)>>,
        shown: Vec<(String, Vec<String>, bool)>,
        query: &'static str,
        said: Vec<String>,
        /// What the user enters in each new smart playlist form.
        entered: std::collections::VecDeque<Vec<(&'static str, crate::FormValue)>>,
        forms: Vec<FeatureForm>,
    }
    impl SourcesUi for Scripted {
        fn browse(&mut self, browser: &SourceBrowser) -> Option<SourceSelection> {
            self.shown.push((
                browser.list_name.clone(),
                browser.rows.clone(),
                browser.preview.is_some(),
            ));
            let (index, action) = self.answers.pop_front().flatten()?;
            Some(SourceSelection {
                index,
                action: action.into(),
            })
        }
        fn form(&mut self, form: &FeatureForm) -> Option<crate::FormValues> {
            if form.fields[0].id == "name" {
                self.forms.push(form.clone());
                let mut raw: crate::FormValues = form
                    .fields
                    .iter()
                    .map(|field| {
                        let value = match &field.kind {
                            crate::FormFieldKind::Text { value, .. } => {
                                crate::FormValue::Text(value.clone())
                            }
                            crate::FormFieldKind::Number { value, .. } => {
                                crate::FormValue::Number(*value)
                            }
                            crate::FormFieldKind::Choice { selected, .. } => {
                                crate::FormValue::Choice(*selected)
                            }
                            other => panic!("{other:?}"),
                        };
                        (field.id.clone(), value)
                    })
                    .collect();
                for (id, value) in self.entered.pop_front()? {
                    raw.insert(id.into(), value);
                }
                return form.validate(&raw).ok();
            }
            Some(crate::FormValues::from([
                (
                    "query".into(),
                    crate::FormValue::Text(self.query.to_owned()),
                ),
                ("online".into(), crate::FormValue::Checkbox(false)),
            ]))
        }
        fn status(&mut self, message: &str, _: bool) {
            self.said.push(message.into());
        }
        fn error(&mut self, message: &str) {
            self.said.push(message.into());
        }
        fn play(&mut self, _: MediaItem) {}
        fn choose_file(&mut self, _: &str) -> Option<PathBuf> {
            None
        }
        fn choose_folder(&mut self, _: &str) -> Option<PathBuf> {
            None
        }
        fn copy(&mut self, _: &str) -> bool {
            false
        }
        fn cue(&mut self, _: bool) {}
        fn ask_yes_no(&mut self, _: &str) -> bool {
            true
        }
    }

    fn application(root: &std::path::Path) -> Application {
        use apricot_storage::{MediaListFile, SettingsDocument, SettingsPaths};
        let settings = apricot_app::SettingsController::load(
            SettingsPaths::for_app_data(root, &root.join("legacy")),
            SettingsDocument::default(),
        );
        let mut app = Application::new(settings, apricot_app::MainMenuAvailability::default());
        let file = |name: &str| MediaListFile::new(root.join(name));
        app.configure_media_collections(
            file("favorites.json"),
            &file("none.json"),
            file("history.json"),
            &file("none.json"),
        );
        app
    }

    #[test]
    fn search_counts_every_group_and_plays_the_chosen_row() {
        let root = tempfile::tempdir().unwrap();
        let mut app = application(root.path());
        for name in ["Time", "Money", "Echoes"] {
            let mut item =
                MediaItem::from_direct_link(&format!("https://example.org/{name}")).expect("item");
            item.title = name.into();
            item.channel = "Pink Floyd".into();
            app.record_history(item, "played", 1.0).expect("history");
        }
        let mut ui = Scripted {
            query: "floyd o",
            ..Scripted::default()
        };
        // History, save Money for later, then play Echoes.
        ui.answers
            .extend([Some((0, "open")), Some((1, "later")), Some((0, "play"))]);
        let mut listening =
            Listening::new(&app, YoutubeSessionConfig::default(), None, None).expect("lists");
        let Some(Selection::Play(items, index, start)) = listening.open(&mut ui, true) else {
            panic!("{:?}", ui.shown);
        };
        assert_eq!(ui.shown[0].1[..2], ["History, 3", "Favorites, 0"]);
        assert!(!ui.shown[0].2 && ui.shown[1].2, "only rows have a preview");
        assert_eq!(ui.shown[1].1[1], "Money, Pink Floyd");
        assert_eq!(ui.said, ["Saved for later."]);
        assert_eq!((items[index].title.as_str(), start), ("Echoes", None));
        let saved = listening::inbox_items(root.path()).unwrap();
        assert_eq!(saved[0].title, "Money");
    }

    #[test]
    fn a_rejected_smart_playlist_keeps_its_form_and_goes_to_the_wrong_field() {
        use crate::FormValue::{Choice, Number, Text};
        let root = tempfile::tempdir().unwrap();
        let app = application(root.path());
        let mut ui = Scripted::default();
        ui.answers.extend([Some((3, "open")), Some((6, "open"))]);
        ui.entered.extend([
            vec![
                ("rule", Choice(4)),
                ("lo", Number(150.0)),
                ("hi", Number(140.0)),
            ],
            vec![("name", Text("Fast".into()))],
            vec![("lo", Number(135.0))],
        ]);
        let mut listening =
            Listening::new(&app, YoutubeSessionConfig::default(), None, None).expect("lists");
        assert!(listening.open(&mut ui, false).is_none());
        // No name, then a range that ends before it starts.
        assert_eq!(ui.said.len(), 2, "{:?}", ui.said);
        let focus: Vec<_> = ui.forms.iter().map(|form| form.initial_focus).collect();
        assert_eq!(focus, [0, 0, 3]);
        assert_eq!(
            ui.forms[1].fields[1].kind,
            crate::FormFieldKind::Choice {
                options: match &ui.forms[0].fields[1].kind {
                    crate::FormFieldKind::Choice { options, .. } => options.clone(),
                    other => panic!("{other:?}"),
                },
                selected: 4
            }
        );
        let saved = Preferences::load(root.path()).unwrap().rules;
        assert_eq!(saved, [("Fast".to_owned(), Rule::Tempo(135.0, 140.0))]);
        assert_eq!(ui.shown[2].1.last().unwrap(), "Fast");
    }

    #[test]
    fn a_smart_playlist_keeps_its_order_and_a_corrected_song_moves() {
        let root = tempfile::tempdir().unwrap();
        let mut app = application(root.path());
        let chosen = apricot_storage::TempoCorrectionFile::new(root.path());
        for (name, tempo) in [("Fast", 174.0), ("Middle", 128.0), ("Slow", 100.0)] {
            let mut item =
                MediaItem::from_direct_link(&format!("https://example.org/{name}.mp3")).unwrap();
            item.title = name.into();
            chosen
                .keep(&listening::identity(&item).unwrap(), tempo)
                .unwrap();
            app.record_history(item, "played", crate::unix_timestamp())
                .unwrap();
        }
        let slowest = SongOrder::ALL
            .iter()
            .position(|order| *order == SongOrder::SlowestFirst)
            .unwrap();
        // Smart playlists, most played this month, and its order.
        let open = [Some((3, "open")), Some((1, "open"))];
        let mut ui = Scripted::default();
        ui.answers.extend(open);
        let sort: &str = Box::leak(format!("sort:{slowest}").into_boxed_str());
        ui.answers.push_back(Some((0, sort)));
        let mut listening =
            Listening::new(&app, YoutubeSessionConfig::default(), None, None).expect("lists");
        assert!(listening.open(&mut ui, false).is_none());
        assert_eq!(
            Preferences::load(root.path()).unwrap().orders["listen_top"],
            SongOrder::SlowestFirst
        );
        // The songs load on a worker and may need another try.
        let mut ui = Scripted::default();
        for _ in 0..200 {
            ui = Scripted::default();
            ui.answers.push_back(Some((3, "open")));
            ui.answers.push_back(Some((1, "open")));
            ui.answers.push_back(Some((2, "wrong_tempo")));
            assert!(listening.open(&mut ui, false).is_none());
            if ui
                .shown
                .iter()
                .any(|(_, rows, _)| rows[0].ends_with(" BPM"))
            {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        let songs: Vec<_> = ui
            .shown
            .iter()
            .filter(|(_, rows, _)| rows[0].ends_with(" BPM"))
            .map(|(_, rows, _)| rows.clone())
            .collect();
        assert_eq!(songs.len(), 2, "{:?} {:?}", ui.shown, ui.said);
        assert_eq!(
            songs[0],
            ["Slow, 100 BPM", "Middle, 128 BPM", "Fast, 174 BPM"]
        );
        assert_eq!(
            songs[1],
            ["Fast, 87 BPM", "Slow, 100 BPM", "Middle, 128 BPM"]
        );
        assert_eq!(
            ui.said.last().unwrap(),
            "New tempo: 87 BPM, position 1 of 3"
        );
        // Escape in the songs goes back to the smart playlists.
        assert_eq!(ui.shown[ui.shown.len() - 2].0, "Smart playlists");
        assert!(
            chosen
                .load()
                .values()
                .any(|tempo| (tempo - 87.0).abs() < 0.01)
        );
    }

    #[test]
    fn unfinished_items_tell_how_much_is_left_and_skip_spotify_music() {
        let root = tempfile::tempdir().unwrap();
        let mut song = link_item("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC").unwrap();
        song.title = "Song".into();
        let mut show = MediaItem::from_direct_link("https://example.org/show.mp3").unwrap();
        show.title = "Show".into();
        show.duration_seconds = Some(200.0);
        let gone = root.path().join("gone.mp3");
        std::fs::write(
            root.path().join("playback_positions.json"),
            serde_json::json!({
                song.copy_location().unwrap(): 60.0,
                show.copy_location().unwrap(): 50.0,
                gone.to_string_lossy(): 70.0,
            })
            .to_string(),
        )
        .unwrap();
        let mut app = application(root.path());
        let file =
            apricot_storage::PlaybackPositionFile::new(root.path().join("playback_positions.json"));
        app.configure_playback_positions(file.clone(), &file);
        for item in [show, song] {
            app.record_history(item, "played", 1.0).unwrap();
        }
        let mut ui = Scripted::default();
        ui.answers.extend([Some((1, "open")), Some((0, "play"))]);
        let mut listening =
            Listening::new(&app, YoutubeSessionConfig::default(), None, None).expect("lists");
        let Some(Selection::Play(items, 0, start)) = listening.open(&mut ui, false) else {
            panic!("{:?}", ui.shown);
        };
        assert_eq!((items.len(), start), (1, Some(50.0)));
        assert!(
            ui.shown[1].1[0].starts_with("Show, 25%, "),
            "{:?}",
            ui.shown
        );
    }

    #[test]
    fn cancelled_search_drops_its_own_receiver() {
        let (tx, rx) = mpsc::channel();
        let mut job: Job = Job::new(rx);
        assert!(job.get().is_none());
        let cancel = job.cancel.clone();
        drop(job);
        assert!(cancel.load(Ordering::Acquire));
        assert!(tx.send(Ok(vec![])).is_err());
    }
}
