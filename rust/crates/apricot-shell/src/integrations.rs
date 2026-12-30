//! The media controls form, the remote control for the iPhone app and the
//! shared shell's media controls.

use std::time::{Duration, Instant};

use apricot_app::{Application, integrations::IntegrationSettings};
use apricot_core::TranslationCatalog;
use apricot_platform::{
    audiovault_credentials::{forget_protected, protect_data, unprotect_data},
    integrations::MediaKeyEvent,
    phone_remote::{self, NowPlaying, PhoneRemote},
};

use crate::{FeatureForm, FormField, FormValue, FormValues};

const PHONE_REMOTE_ENTROPY: &[u8] = b"ApricotPlayer iPhone remote v1";

/// Media controls: the system media controls, the media keys and the remote
/// control for the iPhone app.
pub struct IntegrationsForm {
    pub form: FeatureForm,
    before: IntegrationSettings,
    code: String,
}

/// A key or a command from the phone waits this long for a window that keeps
/// the player from acting. Later it would surprise.
const KEY_WAIT: Duration = Duration::from_secs(2);

impl IntegrationsForm {
    #[must_use]
    pub fn new(
        catalog: &TranslationCatalog,
        settings: &IntegrationSettings,
        phone: &PhoneRemoteControl,
    ) -> Self {
        let saved = phone_remote_code(settings);
        // Turning it off and on again makes a new code, so an old phone can
        // be shut out.
        let code = saved.clone().unwrap_or_else(phone_remote::new_code);
        let mut fields = vec![
            FormField::checkbox(
                "media_controls",
                catalog.text(if cfg!(target_os = "macos") {
                    "integrations_media_controls_mac"
                } else {
                    "integrations_media_controls"
                }),
                settings.media_controls,
            ),
            FormField::checkbox(
                "phone_remote",
                catalog.text("integrations_phone_remote"),
                saved.is_some(),
            ),
            FormField::read_only(
                "phone_remote_code",
                catalog.text("integrations_phone_remote_code"),
                code.clone(),
            ),
        ];
        if let Some(address) = phone_remote::local_address() {
            fields.push(FormField::read_only(
                "phone_remote_address",
                catalog.text("integrations_phone_remote_address"),
                match &phone.receiver {
                    Some((_, receiver)) if receiver.port() != phone_remote::PORT => {
                        format!("{address}:{}", receiver.port())
                    }
                    _ => address.to_string(),
                },
            ));
        }
        Self {
            form: FeatureForm::localized(catalog, catalog.text("integrations_settings"), fields),
            before: settings.clone(),
            code,
        }
    }

    /// The settings chosen in the form.
    ///
    /// # Errors
    ///
    /// Returns the system's report when the pairing code cannot be protected.
    pub fn chosen(&self, values: &FormValues) -> Result<IntegrationSettings, String> {
        let checked = |id: &str| {
            values
                .get(id)
                .and_then(FormValue::checked)
                .unwrap_or_default()
        };
        let phone_remote = if !checked("phone_remote") {
            String::new()
        } else if phone_remote_code(&self.before).is_some() {
            self.before.phone_remote.clone()
        } else {
            protect_data(
                self.code.as_bytes(),
                PHONE_REMOTE_ENTROPY,
                "ApricotPlayer iPhone remote",
            )?
        };
        Ok(IntegrationSettings {
            media_controls: checked("media_controls"),
            phone_remote,
        })
    }
}

/// `None` while the remote is off, and with settings of another computer or
/// user, which do not open here.
fn phone_remote_code(settings: &IntegrationSettings) -> Option<String> {
    if settings.phone_remote.is_empty() {
        return None;
    }
    unprotect_data(&settings.phone_remote, PHONE_REMOTE_ENTROPY)
        .and_then(|code| String::from_utf8(code).ok())
        .filter(|code| !code.is_empty())
}

/// The running receiver for the iPhone app; both native interfaces own one.
#[derive(Default)]
pub struct PhoneRemoteControl {
    /// With the protected code it was started for.
    receiver: Option<(String, PhoneRemote)>,
    shown: Option<Instant>,
}

impl PhoneRemoteControl {
    /// Starts or stops the receiver as the settings say. A code that is no
    /// longer in the settings leaves the system's password store too.
    ///
    /// # Errors
    ///
    /// Returns the system's report when it cannot listen on the network.
    pub fn apply(
        &mut self,
        settings: &IntegrationSettings,
        events: impl Fn(MediaKeyEvent) + Send + 'static,
    ) -> Result<(), String> {
        if self
            .receiver
            .as_ref()
            .is_some_and(|(code, _)| *code == settings.phone_remote)
        {
            return Ok(());
        }
        if let Some((replaced, _)) = self.receiver.take() {
            forget_protected(&replaced);
        }
        self.shown = None;
        if let Some(code) = phone_remote_code(settings) {
            let receiver = PhoneRemote::start(&code, events).map_err(|error| error.to_string())?;
            self.receiver = Some((settings.phone_remote.clone(), receiver));
        }
        Ok(())
    }

    /// Tells the phone what plays, a few times a second.
    pub fn refresh(&mut self, application: &Application) {
        if self
            .shown
            .is_none_or(|shown| shown.elapsed() >= Duration::from_millis(250))
        {
            self.show(application);
        }
    }

    /// The same at once, for example after the player closes.
    pub fn show(&mut self, application: &Application) {
        let Some((_, receiver)) = &self.receiver else {
            return;
        };
        self.shown = Some(Instant::now());
        let session = application.player_session();
        receiver.show(
            session
                .current_item()
                .filter(|_| session.is_open())
                .map(|item| {
                    let (position, duration) =
                        apricot_app::playback_features::system_controls_times(application);
                    NowPlaying {
                        title: item.title.clone(),
                        artist: item.channel.clone(),
                        position,
                        duration,
                        paused: session.is_paused(),
                    }
                }),
        );
    }
}

/// The shared shell's media controls (macOS). Media key events
/// wait in a queue that the playback poll empties.
#[derive(Default)]
pub(crate) struct IntegrationState {
    #[cfg(any(windows, target_os = "macos"))]
    media_controls: Option<apricot_platform::integrations::SystemMediaControls>,
    keys: std::sync::Arc<std::sync::Mutex<std::collections::VecDeque<(Instant, MediaKeyEvent)>>>,
    pub(crate) phone: PhoneRemoteControl,
}

impl crate::Shell {
    /// Starts or stops the media controls as the settings say.
    ///
    /// # Errors
    ///
    /// Returns the system's report when the remote control for the iPhone
    /// app cannot listen on the network.
    pub fn apply_integrations(&mut self) -> Result<(), String> {
        let settings = IntegrationSettings::from_settings(self.application.settings());
        let keys = std::sync::Arc::clone(&self.integrations.keys);
        let queue = move |event| {
            if let Ok(mut keys) = keys.lock() {
                keys.push_back((Instant::now(), event));
            }
        };
        #[cfg(any(windows, target_os = "macos"))]
        if !settings.media_controls {
            self.integrations.media_controls = None;
        } else if self.integrations.media_controls.is_none() {
            self.integrations.media_controls =
                apricot_platform::integrations::SystemMediaControls::new(None, queue.clone()).ok();
        }
        let phone = self.integrations.phone.apply(&settings, queue);
        self.update_integrations();
        phone
    }

    /// What the media controls show for the player.
    pub(crate) fn update_integrations(&mut self) {
        let session = self.application.player_session();
        let item = session.current_item().cloned();
        let paused = session.is_paused();
        let (position, duration) =
            apricot_app::playback_features::system_controls_times(&self.application);
        #[cfg(any(windows, target_os = "macos"))]
        if let Some(controls) = self.integrations.media_controls.as_mut() {
            match &item {
                Some(item) => {
                    controls.now_playing(&item.title, &item.channel, duration);
                    controls.playback(!paused, Some(position));
                }
                None => controls.stopped(),
            }
        }
        self.integrations.phone.show(&self.application);
    }

    /// The player closed: nothing plays any more.
    pub(crate) fn integrations_player_closed(&mut self) {
        #[cfg(any(windows, target_os = "macos"))]
        if let Some(controls) = self.integrations.media_controls.as_mut() {
            controls.stopped();
        }
    }

    /// Media keys pressed since the last playback poll.
    pub(crate) fn run_media_keys(&mut self, ui: &mut dyn crate::ShellUi) {
        use apricot_platform::integrations::MediaKeyEvent as Key;
        let keys: Vec<_> = self
            .integrations
            .keys
            .lock()
            .map(|mut keys| keys.drain(..).collect())
            .unwrap_or_default();
        for (pressed, key) in keys {
            if pressed.elapsed() > KEY_WAIT || !self.application.player_session().is_open() {
                continue;
            }
            let paused = self.application.player_session().is_paused();
            let action = match key {
                Key::Toggle => Some("player_play_pause"),
                Key::Play if paused => Some("player_play_pause"),
                Key::Pause | Key::Stop if !paused => Some("player_play_pause"),
                Key::Next => Some("player_next"),
                Key::Previous => Some("player_previous"),
                // The step the system asks for (a headset's 15 seconds),
                // not the player's own (review 2.1).
                Key::SeekBy(seconds) if seconds.is_finite() && seconds != 0.0 => {
                    self.seek_player(ui, seconds);
                    None
                }
                // The position slider of the system's controls; silent, as a
                // slider is (review 2.1).
                Key::SetPosition(seconds) if seconds.is_finite() => {
                    let seconds = apricot_app::playback_features::system_seek_target(
                        &self.application,
                        seconds,
                    );
                    self.application.remember_seek(false);
                    let _ = self.execute_player_command(
                        ui,
                        apricot_playback::PlaybackCommand::SeekAbsolute {
                            seconds,
                            exact: true,
                        },
                    );
                    None
                }
                _ => None,
            };
            if let Some(action) = action
                && self.application.player_session().is_open()
            {
                self.activate_action(ui, action);
            }
        }
    }

    /// Integrations from Settings or its own shortcut, saved at once.
    pub(crate) fn edit_integrations(&mut self, ui: &mut dyn crate::ShellUi) {
        let catalog = self.catalog();
        let settings = IntegrationSettings::from_settings(self.application.settings());
        let form = IntegrationsForm::new(&catalog, &settings, &self.integrations.phone);
        let Some(values) = ui.feature_form(&form.form) else {
            return;
        };
        let settings = match form.chosen(&values) {
            Ok(settings) => settings,
            Err(error) => {
                ui.show_error(&phone_remote_failed(&catalog, &error));
                return;
            }
        };
        self.application.set_feature_settings(
            apricot_app::integrations::INTEGRATIONS_KEY,
            serde_json::json!(settings),
        );
        match self.application.save_settings() {
            Ok(()) => ui.set_status(catalog.text("integrations_saved"), true),
            Err(error) => ui.show_error(
                &catalog
                    .text("settings_save_failed")
                    .replace("{error}", &error.to_string()),
            ),
        }
        if let Err(error) = self.apply_integrations() {
            ui.show_error(&phone_remote_failed(&catalog, &error));
        }
    }
}

/// The sentence shown when the remote control cannot be turned on.
#[must_use]
pub fn phone_remote_failed(catalog: &TranslationCatalog, error: &str) -> String {
    catalog
        .text("integrations_phone_remote_failed")
        .replace("{error}", error)
}
