//! Opt-in local transcript search, shared by both native windows.
//! Workers own filesystem, subtitle and speech work. A timer only reports
//! completion. It never opens a window or moves the user's selection.
mod index;
mod whisper;

use crate::{ChoiceDialog, FeatureForm, FormValues, Shell, ShellUi};
use apricot_app::{
    Application,
    transcript::{TranscriptEntry, local_transcript},
};
use apricot_core::{MediaItem, TranslationCatalog};
use std::{
    path::{Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, TryRecvError},
    },
    thread::JoinHandle,
    time::Duration,
};

pub trait Dialogs {
    fn choose(&mut self, dialog: &ChoiceDialog) -> Option<usize>;
    fn form(&mut self, form: &FeatureForm) -> Option<FormValues>;
    fn folder(&mut self, title: &str) -> Option<PathBuf>;
    fn file(&mut self, title: &str) -> Option<PathBuf>;
    fn confirm(&mut self, message: &str) -> bool;
    fn status(&mut self, text: &str);
    fn error(&mut self, text: &str);
}

pub struct Environment {
    root: PathBuf,
    catalog: TranslationCatalog,
    languages: String,
    ffmpeg: String,
    current: Option<(MediaItem, Vec<TranscriptEntry>)>,
}

impl Environment {
    pub fn new(app: &Application) -> Self {
        let session = app.player_session();
        let current = session
            .transcript()
            .filter(|t| !t.entries.is_empty())
            .and_then(|t| {
                session
                    .current_item()
                    .map(|item| (item.clone(), t.entries.clone()))
            });
        Self {
            root: app.app_data_folder().join("transcripts-v1"),
            catalog: apricot_app::embedded_catalog(&app.settings().language),
            languages: app.settings().subtitle_languages.clone(),
            ffmpeg: app.settings().ffmpeg_location.clone(),
            current,
        }
    }
}

struct Hit {
    item: MediaItem,
    seconds: f64,
    context: String,
}

enum Outcome {
    Found(Vec<Hit>, usize),
    Imported(usize, usize, Option<String>),
    Cleared,
}
type ResultWork = Result<Outcome, String>;

struct Job {
    cancel: Arc<AtomicBool>,
    receiver: Receiver<ResultWork>,
    worker: JoinHandle<()>,
}

#[derive(Default)]
pub struct Library {
    job: Option<Job>,
    query: String,
    hits: Vec<Hit>,
    selected: usize,
    last_notice: String,
}

impl Drop for Library {
    fn drop(&mut self) {
        if let Some(job) = self.job.take() {
            job.cancel.store(true, Ordering::Release);
            // Give the cancellable child process time to exit and drop the scratch WAV.
            if job.receiver.recv_timeout(Duration::from_secs(2)).is_ok() {
                let _ = job.worker.join();
            }
        }
    }
}

enum Input {
    Folder(PathBuf),
    File(PathBuf),
}

fn import(
    root: &Path,
    input: Input,
    languages: &str,
    engine: Option<&(whisper::Setup, PathBuf)>,
    cancel: &AtomicBool,
) -> ResultWork {
    let tracks = match input {
        Input::Folder(folder) => {
            apricot_platform::scan_local_media_folder_with_cancel(&folder, cancel)
                .map_err(|e| e.to_string())?
        }
        Input::File(file) => vec![crate::local_file_item(&file)],
    };
    let mut count = 0;
    let mut last_error = None;
    for item in &tracks {
        if cancel.load(Ordering::Acquire) {
            break;
        }
        let Some(media) = item.local_path.as_deref().map(Path::new) else {
            continue;
        };
        let lines = local_transcript(media, languages);
        // Prefer human captions over transcription when a sidecar is available.
        let result = if lines.is_empty() {
            let Some((setup, ffmpeg)) = engine else {
                continue;
            };
            setup.transcribe(root, ffmpeg, media, cancel)
        } else {
            Ok(lines)
        };
        if cancel.load(Ordering::Acquire) {
            break;
        }
        match result.and_then(|entries| index::save(root, item, entries)) {
            Ok(()) => count += 1,
            Err(e) => last_error = Some(format!("{} — {e}", item.title)),
        }
    }
    Ok(Outcome::Imported(count, tracks.len() - count, last_error))
}

fn dialog(
    c: &TranslationCatalog,
    prompt: &str,
    choices: Vec<String>,
    ok: &str,
    initial: usize,
) -> ChoiceDialog {
    ChoiceDialog {
        title: c.text("speech_index_title").to_owned(),
        prompt: prompt.to_owned(),
        list_name: prompt.to_owned(),
        choices,
        initial,
        ok: c.text(ok).to_owned(),
        cancel: c.text("cancel").to_owned(),
    }
}

impl Library {
    pub fn running(&self) -> bool {
        self.job.is_some()
    }
    fn start(&mut self, work: impl FnOnce(&AtomicBool) -> ResultWork + Send + 'static) {
        let cancel = Arc::new(AtomicBool::new(false));
        let flag = cancel.clone();
        let (sender, receiver) = mpsc::channel();
        let worker = std::thread::spawn(move || {
            let _ = sender.send(work(&flag));
        });
        self.job = Some(Job {
            cancel,
            receiver,
            worker,
        });
        self.hits.clear();
        self.selected = 0;
        self.last_notice.clear();
    }

    /// The window's regular one-second background poll.
    pub fn poll(&mut self, c: &TranslationCatalog) -> Option<String> {
        self.receive(c, false)
    }

    fn receive(&mut self, c: &TranslationCatalog, fast_search: bool) -> Option<String> {
        let job = self.job.as_ref()?;
        let result = if fast_search {
            job.receiver
                .recv_timeout(Duration::from_millis(60))
                .map_err(|err| match err {
                    mpsc::RecvTimeoutError::Disconnected => TryRecvError::Disconnected,
                    mpsc::RecvTimeoutError::Timeout => TryRecvError::Empty,
                })
        } else {
            job.receiver.try_recv()
        };
        let result = match result {
            Err(TryRecvError::Empty) => return None,
            Err(TryRecvError::Disconnected) => Err(c.text("download_state_failed").to_owned()),
            Ok(result) => result,
        };
        let cancelled = job.cancel.load(Ordering::Acquire);
        self.job = None;
        let notice = if cancelled {
            c.text("download_state_cancelled").to_owned()
        } else {
            match result {
                Err(e) => c.text("transcript_failed").replace("{error}", &e),
                Ok(Outcome::Cleared) => format!("{}: 0", c.text("speech_index_title")),
                Ok(Outcome::Found(hits, skipped)) => {
                    self.hits = hits;
                    let mut summary = if self.hits.is_empty() {
                        c.text("transcript_no_search_results").to_owned()
                    } else {
                        format!("{}: {}", c.text("result_list"), self.hits.len())
                    };
                    if skipped > 0 {
                        summary =
                            format!("{summary}. {}: {skipped}", c.text("download_state_failed"));
                    }
                    summary
                }
                Ok(Outcome::Imported(count, skipped, detail)) => {
                    let mut notice = c
                        .text("speech_index_count")
                        .replace("{count}", &count.to_string())
                        .replace("{skipped}", &skipped.to_string());
                    if let Some(e) = detail {
                        notice = format!("{notice} {e}");
                    }
                    notice
                }
            }
        };
        self.last_notice.clone_from(&notice);
        Some(notice)
    }

    fn results(
        &mut self,
        c: &TranslationCatalog,
        ui: &mut dyn Dialogs,
    ) -> Option<(MediaItem, f64)> {
        let choices = self
            .hits
            .iter()
            .map(|hit| {
                format!(
                    "{} — {}. {}",
                    hit.item.title,
                    crate::format_duration(hit.seconds),
                    hit.context
                )
            })
            .collect();
        let prompt = format!("{} — {}", self.query, self.last_notice);
        let row = ui.choose(&dialog(c, &prompt, choices, "play", self.selected))?;
        let hit = self.hits.get(row)?;
        self.selected = row;
        Some((hit.item.clone(), hit.seconds))
    }

    /// Open an explicit dialog, returning a standalone player target only on Enter.
    #[allow(clippy::too_many_lines)] // One branch per command of the list.
    pub fn open(&mut self, env: Environment, ui: &mut dyn Dialogs) -> Option<(MediaItem, f64)> {
        let c = &env.catalog;
        let _ = self.poll(c);
        if let Some(job) = &self.job {
            if ui.confirm(c.text("speech_index_cancel")) {
                job.cancel.store(true, Ordering::Release);
            }
            return None;
        }
        let title = c.text("speech_index_title");
        let prompt = if self.last_notice.is_empty() {
            title
        } else {
            &self.last_notice
        };
        let run = c.text("speech_index_run");
        let folder = c.text("spotify_kind_folder");
        let mut choices = vec![
            c.text("search").to_owned(),
            format!("{} — SRT / VTT ({folder})", c.text("import")),
            c.text("speech_index_current").to_owned(),
            format!("{run} — {}", c.text("local_media")),
            format!("{run} — {folder}"),
            c.text("speech_index_clear").to_owned(),
        ];
        let initial = if self.hits.is_empty() {
            0
        } else {
            choices.push(format!("{} — {}", c.text("result_list"), self.query));
            choices.len() - 1
        };
        let row = ui.choose(&dialog(c, prompt, choices, "open", initial))?;
        let root = env.root;
        match row {
            0 => {
                let mut form = FeatureForm::localized(
                    c,
                    title,
                    vec![crate::FormField::text(
                        "query",
                        c.text("transcript_search"),
                        &self.query,
                    )],
                );
                form.submit = c.text("search").into();
                let values = ui.form(&form)?;
                self.query = values.get("query")?.text()?.trim().into();
                if self.query.is_empty() {
                    return None;
                }
                let query = self.query.clone();
                self.start(move |cancel| {
                    index::search(&root, &query, cancel).map(|(hits, n)| Outcome::Found(hits, n))
                });
                if let Some(message) = self.receive(c, true) {
                    if self.hits.is_empty() {
                        ui.status(&message);
                        return None;
                    }
                    return self.results(c, ui);
                }
            }
            1 | 3 | 4 => {
                let input = if row == 3 {
                    Input::File(ui.file(c.text("select_media_file"))?)
                } else {
                    Input::Folder(ui.folder(if row == 1 { title } else { run })?)
                };
                let engine = if row == 1 {
                    None
                } else {
                    let Some(ffmpeg) = apricot_platform::ffmpeg_executable(
                        &env.ffmpeg,
                        crate::player_tools::application_directory().as_deref(),
                    ) else {
                        ui.error(c.text("recording_needs_ffmpeg"));
                        return None;
                    };
                    Some((whisper::Setup::configure(&root, ui, c)?, ffmpeg))
                };
                self.start(move |cancel| {
                    import(&root, input, &env.languages, engine.as_ref(), cancel)
                });
            }
            2 => {
                let Some((item, entries)) = env.current else {
                    ui.error(c.text("no_transcript_available"));
                    return None;
                };
                self.start(move |_| {
                    index::save(&root, &item, entries).map(|()| Outcome::Imported(1, 0, None))
                });
            }
            5 => {
                if !ui.confirm(&format!("{}?", c.text("speech_index_clear"))) {
                    return None;
                }
                self.query.clear();
                self.start(move |cancel| index::clear(&root, cancel).map(|()| Outcome::Cleared));
            }
            6 => return self.results(c, ui),
            _ => return None,
        }
        ui.status(c.text("speech_index_busy"));
        None
    }
}

struct Native<'a> {
    ui: &'a mut dyn ShellUi,
    catalog: &'a TranslationCatalog,
}

impl Dialogs for Native<'_> {
    fn choose(&mut self, d: &ChoiceDialog) -> Option<usize> {
        self.ui.choose(d)
    }
    fn form(&mut self, f: &FeatureForm) -> Option<FormValues> {
        self.ui.feature_form(f)
    }
    fn folder(&mut self, t: &str) -> Option<PathBuf> {
        self.ui.choose_folder(t)
    }
    fn file(&mut self, t: &str) -> Option<PathBuf> {
        self.ui
            .choose_open_file(t, apricot_platform::MEDIA_EXTENSIONS)
    }
    fn confirm(&mut self, m: &str) -> bool {
        self.ui
            .ask_yes_no(m, self.catalog.text("yes"), self.catalog.text("no"))
    }
    fn status(&mut self, t: &str) {
        self.ui.set_status(t, true);
    }
    fn error(&mut self, t: &str) {
        self.ui.show_error(t);
    }
}

impl Shell {
    pub(crate) fn open_transcript_library(&mut self, ui: &mut dyn ShellUi) {
        let env = Environment::new(&self.application);
        let catalog = self.catalog();
        let mut native = Native {
            ui,
            catalog: &catalog,
        };
        if let Some((item, seconds)) = self.transcript_library.open(env, &mut native) {
            self.start_media_item_at(ui, item, seconds);
        }
    }

    pub fn transcript_library_tick(&mut self, ui: &mut dyn ShellUi) {
        if self.transcript_library.job.is_some()
            && let Some(message) = self.transcript_library.poll(&self.catalog())
        {
            ui.set_status(&message, true);
        }
    }
}
