//! One request of the iPhone app: change the sync settings, run a job of the
//! desktop's engine, or both, on a folder of desktop files. Swift gives a
//! scratch copy of the folder and keeps it only after its uploads succeed.
use crate::{
    Error,
    audiovault_credentials::{Secrets, lend, take},
    drive::{self, Copy, Exchange, File, Remote},
    engine::{self, Decision, Device, Job, State},
    merge::Conflict,
    policy::Category,
};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, BTreeSet},
    path::{Path, PathBuf},
};
use zeroize::Zeroizing;

/// What the phone can show and change. Everything else in Google Drive is
/// passed on untouched, because the engine leaves disabled categories alone.
const SUPPORTED: [Category; 6] = [
    Category::Favorites,
    Category::ListenLater,
    Category::Playlists,
    Category::Bookmarks,
    Category::Positions,
    Category::History,
];

#[derive(Deserialize)]
struct Request {
    root: PathBuf,
    #[serde(default)]
    secrets: BTreeMap<String, Zeroizing<String>>,
    edit: Option<Edit>,
    run: Option<Run>,
}
#[derive(Deserialize)]
struct Edit {
    name: Option<String>,
    categories: Option<BTreeSet<Category>>,
    encrypt: Option<bool>,
    secret: Option<Secret>,
    remote_id: Option<String>,
    /// The daily backup did not reach Google Drive: try again next time.
    #[serde(default)]
    copy_failed: bool,
}
#[derive(Deserialize)]
struct Secret {
    text: Zeroizing<String>,
    recovery: bool,
}
#[derive(Deserialize)]
struct Run {
    job: Step,
    remote: Option<Remote>,
    #[serde(default)]
    backups: Vec<File>,
    outbox: PathBuf,
}
#[derive(Deserialize)]
#[serde(rename_all = "snake_case", tag = "kind")]
enum Step {
    Sync,
    Approve { device: String },
    Resolve { index: usize, key: String, decision: Choice },
}
#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Choice {
    Local,
    Remote,
    Both,
}

#[derive(Default, Serialize)]
struct Answer {
    error: Option<String>,
    message: Option<&'static str>,
    published: Option<PathBuf>,
    copies: Vec<Copy>,
    trash: Vec<String>,
    /// Only those the state still names.
    secrets: Secrets,
    state: Option<Summary>,
}
/// The part of the state the app shows.
#[derive(Serialize)]
struct Summary {
    device: String,
    name: String,
    encrypt: bool,
    /// The name of the recovery key among the secrets.
    code: Option<String>,
    categories: BTreeSet<Category>,
    devices: BTreeMap<String, Device>,
    last: Option<DateTime<Utc>>,
    copied: Option<DateTime<Utc>>,
    conflicts: Vec<Conflict>,
}
impl From<State> for Summary {
    fn from(state: State) -> Self {
        Self {
            device: state.device,
            name: state.name,
            encrypt: state.prefs.encrypt,
            code: state.code,
            categories: state.prefs.enabled,
            devices: state.devices,
            last: state.last,
            copied: state.copied,
            conflicts: state.conflicts,
        }
    }
}

pub fn answer(request: &[u8]) -> Vec<u8> {
    let answer = serde_json::from_slice(request)
        .map_err(Error::from)
        .and_then(perform);
    // The next request on this thread starts without secrets and traffic.
    drop((take(), drive::end()));
    let answer = answer.unwrap_or_else(|error| Answer {
        error: Some(error.to_string()),
        ..Answer::default()
    });
    serde_json::to_vec(&answer).unwrap_or_default()
}

fn perform(request: Request) -> Result<Answer, Error> {
    let root = request.root.as_path();
    lend(request.secrets);
    let mut state = State::load(root)?;
    if let Some(edit) = request.edit {
        change(&mut state, edit)?;
        state.save(root)?;
    }
    let mut answer = Answer::default();
    if let Some(run) = request.run {
        state = self::run(state, root, run, &mut answer)?;
    }
    let named: Vec<_> = [Some(state.password.clone()), state.code.clone()]
        .into_iter()
        .flatten()
        .collect();
    answer.secrets = take();
    answer.secrets.retain(|name, _| named.contains(name));
    answer.state = Some(state.into());
    Ok(answer)
}

fn change(state: &mut State, edit: Edit) -> Result<(), Error> {
    if let Some(name) = edit.name {
        state.name = name;
    }
    if let Some(categories) = edit.categories {
        state.prefs.enabled = categories;
    }
    state.prefs.enabled.retain(|c| SUPPORTED.contains(c));
    if let Some(encrypt) = edit.encrypt {
        state.prefs.encrypt = encrypt;
    }
    if let Some(secret) = edit.secret {
        state.password = engine::protect(&secret.text)?;
        state.recovery = secret.recovery;
    }
    if let Some(id) = edit.remote_id {
        state.remote_id = Some(id);
    }
    if edit.copy_failed {
        state.copied = None;
    }
    Ok(())
}

fn run(state: State, root: &Path, run: Run, answer: &mut Answer) -> Result<State, Error> {
    let job = match run.job {
        Step::Sync => Job::Sync,
        Step::Approve { device } => Job::Approve(device),
        Step::Resolve {
            index,
            key,
            decision,
        } => {
            // The list may be older than the state: never decide another one.
            if state.conflicts.get(index).is_none_or(|c| c.key != key) {
                return Err(Error::Changed);
            }
            let decision = match decision {
                Choice::Local => Decision::Local,
                Choice::Remote => Decision::Remote,
                Choice::Both => Decision::Both,
            };
            Job::Resolve(index, decision)
        }
    };
    drive::begin(Exchange {
        remote: run.remote,
        backups: run.backups,
        outbox: run.outbox,
        ..Exchange::default()
    });
    let outcome = state.run(root, &job)?;
    answer.message = Some(outcome.message);
    let state = outcome.commit(root)?;
    let exchange = drive::end();
    answer.published = exchange.published;
    answer.copies = exchange.copies;
    answer.trash = exchange.trash;
    Ok(state)
}
