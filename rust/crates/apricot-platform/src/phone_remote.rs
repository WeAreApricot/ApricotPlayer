//! The remote control for the iPhone app on the home network.
//!
//! The computer advertises itself with Bonjour and answers sealed UDP
//! packets. The pairing code never travels: both sides derive the same key
//! from it, so a packet from anyone else does not open and gets no answer.
//! `ios/ApricotPlayer/Remote` is the other side.

use std::{
    collections::VecDeque,
    io::{self, IoSliceMut},
    net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket},
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, Ordering},
    },
    thread::JoinHandle,
    time::{Duration, Instant},
};

use chacha20poly1305::{
    AeadInPlace, ChaCha20Poly1305, Key, KeyInit, Nonce, Tag, aead::generic_array::GenericArray,
};
use quinn_udp::{RecvMeta, UdpSocketState};
use rand::Rng;
use serde::{Deserialize, Serialize};

use crate::integrations::MediaKeyEvent;

const SERVICE: &str = "_apricot-remote._udp.local.";
/// The port the phone uses when only an address is typed.
pub const PORT: u16 = 48631;
const MAGIC: &[u8; 3] = b"AP2";
/// Each direction has its own label, so an answer never passes for a request.
const FROM_PHONE: &[u8] = b"ApricotPlayer remote v2 phone";
const FROM_COMPUTER: &[u8] = b"ApricotPlayer remote v2 computer";
const SALT: &[u8] = b"ApricotPlayer remote v2";
const ROUNDS: u32 = 100_000;
const NONCE: usize = 12;
const TAG: usize = 16;
/// A command carries the time stamp of an earlier answer. An older one is a
/// late or repeated packet.
const FRESH: Duration = Duration::from_secs(30);
/// Without 0, 1, I and O, which sound or look alike.
const ALPHABET: &[u8; 32] = b"23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
const CODE_LETTERS: usize = 12;

/// What the phone shows.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct NowPlaying {
    pub title: String,
    pub artist: String,
    pub position: f64,
    pub duration: Option<f64>,
    pub paused: bool,
}

/// A new pairing code, 60 random bits as `ABCD-EFGH-JKLM`.
#[must_use]
pub fn new_code() -> String {
    let mut random = rand::rng();
    let mut code = String::with_capacity(CODE_LETTERS + 2);
    for index in 0..CODE_LETTERS {
        if index > 0 && index % 4 == 0 {
            code.push('-');
        }
        code.push(char::from(ALPHABET[random.random_range(0..ALPHABET.len())]));
    }
    code
}

/// This computer's address on the network, for a network where it cannot be
/// found by itself. Asking for a route sends nothing.
#[must_use]
pub fn local_address() -> Option<Ipv4Addr> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    socket.connect((Ipv4Addr::new(192, 0, 2, 1), 9)).ok()?;
    match socket.local_addr().ok()?.ip() {
        IpAddr::V4(address) if at_home(address) => Some(address),
        _ => None,
    }
}

const fn at_home(address: Ipv4Addr) -> bool {
    address.is_private() || address.is_link_local() || address.is_loopback()
}

/// Answers the phone until it is dropped.
pub struct PhoneRemote {
    playing: Arc<Mutex<Option<NowPlaying>>>,
    stop: Arc<AtomicBool>,
    port: u16,
    thread: Option<JoinHandle<()>>,
}

impl PhoneRemote {
    /// Starts listening; `events` gets what the phone asks for, on another
    /// thread.
    ///
    /// # Errors
    ///
    /// Returns the system's report when no port can be opened.
    pub fn start(code: &str, events: impl Fn(MediaKeyEvent) + Send + 'static) -> io::Result<Self> {
        // The usual port helps when the address is typed on the phone. Another
        // copy of ApricotPlayer may already have it.
        let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, PORT))
            .or_else(|_| UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)))?;
        Self::serve(code, socket, true, events)
    }

    fn serve(
        code: &str,
        socket: UdpSocket,
        advertise: bool,
        events: impl Fn(MediaKeyEvent) + Send + 'static,
    ) -> io::Result<Self> {
        let state = UdpSocketState::new((&socket).into())?;
        // The library makes the socket nonblocking; this thread waits on it.
        socket.set_nonblocking(false)?;
        socket.set_read_timeout(Some(Duration::from_millis(200)))?;
        let port = socket.local_addr()?.port();
        let playing = Arc::new(Mutex::new(None));
        let stop = Arc::new(AtomicBool::new(false));
        let thread = std::thread::Builder::new()
            .name("phone-remote".to_owned())
            .spawn({
                let (code, playing, stop) =
                    (code.to_owned(), Arc::clone(&playing), Arc::clone(&stop));
                move || {
                    #[cfg(target_os = "macos")]
                    let _awake = Awake::new();
                    let name = crate::computer_name();
                    let mut session = Session::new(&derive_key(&code), &name);
                    let service = advertise.then(|| advertise_service(&name, port)).flatten();
                    listen(&socket, &state, &mut session, &playing, &stop, &events);
                    // Waits a moment for the goodbye, so the phone does not
                    // look for a computer that has just left.
                    if let Some(ended) = service.and_then(|service| service.shutdown().ok()) {
                        let _ = ended.recv_timeout(Duration::from_millis(500));
                    }
                }
            })?;
        Ok(Self {
            playing,
            stop,
            port,
            thread: Some(thread),
        })
    }

    /// Another one than [`PORT`] when that was taken.
    #[must_use]
    pub const fn port(&self) -> u16 {
        self.port
    }

    /// What plays now, or nothing.
    pub fn show(&self, now: Option<NowPlaying>) {
        if let Ok(mut playing) = self.playing.lock() {
            *playing = now;
        }
    }
}

impl Drop for PhoneRemote {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(thread) = self.thread.take() {
            // At most one read timeout; the port is free afterwards.
            let _ = thread.join();
        }
    }
}

/// Keeps macOS from slowing the app down in the background, where the phone
/// would wait for its answers. The computer may still go to sleep.
#[cfg(target_os = "macos")]
struct Awake(
    objc2::rc::Retained<objc2::runtime::ProtocolObject<dyn objc2_foundation::NSObjectProtocol>>,
);

#[cfg(target_os = "macos")]
impl Awake {
    fn new() -> Self {
        use objc2_foundation::{NSActivityOptions, NSProcessInfo, NSString};
        Self(
            NSProcessInfo::processInfo().beginActivityWithOptions_reason(
                NSActivityOptions::UserInitiatedAllowingIdleSystemSleep,
                &NSString::from_str("Remote control from the iPhone"),
            ),
        )
    }
}

#[cfg(target_os = "macos")]
impl Drop for Awake {
    #[allow(unsafe_code)] // One call into Foundation.
    fn drop(&mut self) {
        // SAFETY: the activity came from `beginActivityWithOptions_reason`
        // and ends once.
        unsafe { objc2_foundation::NSProcessInfo::processInfo().endActivity(&self.0) };
    }
}

fn listen(
    socket: &UdpSocket,
    state: &UdpSocketState,
    session: &mut Session,
    playing: &Mutex<Option<NowPlaying>>,
    stop: &AtomicBool,
    events: &impl Fn(MediaKeyEvent),
) {
    let mut buffer = vec![0_u8; 65_536];
    while !stop.load(Ordering::Relaxed) {
        let mut received = [RecvMeta::default()];
        let result = state.recv(
            socket.into(),
            &mut [IoSliceMut::new(&mut buffer)],
            &mut received,
        );
        let received = match result {
            Ok(_) => received[0],
            Err(error) => {
                // Windows also reports here that an earlier answer reached
                // nobody. Anything else, such as no network, may pass.
                if !matches!(
                    error.kind(),
                    io::ErrorKind::WouldBlock
                        | io::ErrorKind::TimedOut
                        | io::ErrorKind::ConnectionReset
                ) {
                    std::thread::sleep(Duration::from_millis(100));
                }
                continue;
            }
        };
        if !matches!(received.addr, SocketAddr::V4(sender) if at_home(*sender.ip())) {
            continue;
        }
        // Windows may hand over several packets of one sender together.
        for packet in buffer[..received.len].chunks(received.stride.max(1)) {
            let now = playing.lock().map(|now| now.clone()).unwrap_or_default();
            let Some((answer, event)) = session.answer(packet, Instant::now(), now) else {
                continue;
            };
            if let Some(event) = event {
                events(event);
            }
            // A computer on cable and Wi-Fi has two addresses. The phone only
            // takes an answer from the one it asked.
            if send_from(socket, state, &answer, received.dst_ip, received.addr).is_err() {
                let _ = socket.send_to(&answer, received.addr);
            }
        }
    }
}

#[cfg(not(target_os = "macos"))]
fn send_from(
    socket: &UdpSocket,
    state: &UdpSocketState,
    contents: &[u8],
    src_ip: Option<IpAddr>,
    destination: SocketAddr,
) -> io::Result<()> {
    state.try_send(
        socket.into(),
        &quinn_udp::Transmit {
            destination,
            ecn: None,
            contents,
            segment_size: None,
            src_ip,
        },
    )
}

/// `quinn_udp` names the source in a way macOS ignores.
#[cfg(target_os = "macos")]
fn send_from(
    socket: &UdpSocket,
    _: &UdpSocketState,
    contents: &[u8],
    src_ip: Option<IpAddr>,
    destination: SocketAddr,
) -> io::Result<()> {
    use nix::{
        libc::{in_addr, in_pktinfo},
        sys::socket::{ControlMessage, MsgFlags, SockaddrIn, sendmsg},
    };
    use std::os::fd::AsRawFd;
    let (Some(IpAddr::V4(source)), SocketAddr::V4(destination)) = (src_ip, destination) else {
        return Err(io::ErrorKind::InvalidInput.into());
    };
    let source = in_addr {
        s_addr: u32::from_ne_bytes(source.octets()),
    };
    let source = in_pktinfo {
        ipi_ifindex: 0,
        ipi_spec_dst: source,
        ipi_addr: source,
    };
    sendmsg(
        socket.as_raw_fd(),
        &[io::IoSlice::new(contents)],
        &[ControlMessage::Ipv4PacketInfo(&source)],
        MsgFlags::empty(),
        Some(&SockaddrIn::from(destination)),
    )?;
    Ok(())
}

/// Bonjour, so the phone needs no address. Without it the typed address
/// still works.
fn advertise_service(name: &str, port: u16) -> Option<mdns_sd::ServiceDaemon> {
    let daemon = mdns_sd::ServiceDaemon::new().ok()?;
    // The socket is IPv4. On loopback, a phone simulator on the same computer
    // got an address it could not connect to.
    for unused in [mdns_sd::IfKind::IPv6, mdns_sd::IfKind::LoopbackV4] {
        let _ = daemon.disable_interface(unused);
    }
    let name = shortened(&name.replace('.', " "), 60);
    let host = format!("apricot-{:08x}.local.", rand::rng().random::<u32>());
    let service = mdns_sd::ServiceInfo::new(
        SERVICE,
        if name.is_empty() {
            "ApricotPlayer"
        } else {
            &name
        },
        &host,
        "",
        port,
        None,
    )
    .ok()?
    .enable_addr_auto();
    if daemon.register(service).is_err() {
        let _ = daemon.shutdown();
        return None;
    }
    Some(daemon)
}

fn derive_key(code: &str) -> [u8; 32] {
    let letters: String = code
        .chars()
        .filter(char::is_ascii_alphanumeric)
        .map(|letter| letter.to_ascii_uppercase())
        .collect();
    pbkdf2::pbkdf2_hmac_array::<sha2::Sha256, 32>(letters.as_bytes(), SALT, ROUNDS)
}

#[derive(Deserialize)]
struct Request {
    id: String,
    /// The time stamp of the last answer.
    #[serde(default)]
    stamp: String,
    command: String,
    #[serde(default)]
    seconds: f64,
}

#[derive(Serialize)]
struct Answer<'a> {
    id: &'a str,
    stamp: String,
    accepted: bool,
    computer: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    playing: Option<Playing>,
}

#[derive(Serialize)]
struct Playing {
    title: String,
    artist: String,
    position: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    duration: Option<f64>,
    paused: bool,
}

/// One run of the receiver: its key and the commands it has carried out.
struct Session {
    cipher: ChaCha20Poly1305,
    computer: String,
    started: Instant,
    run: u64,
    done: VecDeque<(Instant, String)>,
}

impl Session {
    fn new(key: &[u8; 32], computer: &str) -> Self {
        Self {
            cipher: ChaCha20Poly1305::new(Key::from_slice(key)),
            computer: shortened(computer, 100),
            started: Instant::now(),
            run: rand::rng().random(),
            done: VecDeque::new(),
        }
    }

    /// The sealed answer and what the player should do. `None` for a packet
    /// that was not sealed with this code.
    fn answer(
        &mut self,
        packet: &[u8],
        now: Instant,
        playing: Option<NowPlaying>,
    ) -> Option<(Vec<u8>, Option<MediaKeyEvent>)> {
        let request: Request =
            serde_json::from_slice(&open(&self.cipher, FROM_PHONE, packet)?).ok()?;
        if request.id.len() > 64 {
            return None;
        }
        let event = request.event();
        let mut accepted = request.command == "status";
        let mut run = None;
        if event.is_some() && self.is_fresh(&request.stamp, now) {
            accepted = true;
            while self
                .done
                .front()
                .is_some_and(|(at, _)| now.duration_since(*at) > FRESH * 2)
            {
                self.done.pop_front();
            }
            // The phone sends a command again when the answer got lost. It
            // runs once.
            if !self.done.iter().any(|(_, id)| *id == request.id) {
                self.done.push_back((now, request.id.clone()));
                run = event;
            }
        }
        let answer = serde_json::to_vec(&Answer {
            id: &request.id,
            stamp: format!("{:016x}-{}", self.run, self.seconds(now)),
            accepted,
            computer: &self.computer,
            playing: playing.map(|playing| Playing {
                title: shortened(&playing.title, 500),
                artist: shortened(&playing.artist, 200),
                position: finite(playing.position),
                duration: playing
                    .duration
                    .filter(|duration| duration.is_finite() && *duration > 0.0),
                paused: playing.paused,
            }),
        })
        .ok()?;
        Some((seal(&self.cipher, FROM_COMPUTER, answer)?, run))
    }

    fn seconds(&self, now: Instant) -> u64 {
        now.duration_since(self.started).as_secs()
    }

    fn is_fresh(&self, stamp: &str, now: Instant) -> bool {
        let Some((run, seconds)) = stamp.split_once('-') else {
            return false;
        };
        run == format!("{:016x}", self.run)
            && seconds.parse::<u64>().is_ok_and(|seconds| {
                self.seconds(now)
                    .checked_sub(seconds)
                    .is_some_and(|age| age <= FRESH.as_secs())
            })
    }
}

impl Request {
    fn event(&self) -> Option<MediaKeyEvent> {
        let seconds = finite(self.seconds).clamp(-86_400.0, 8_640_000.0);
        Some(match self.command.as_str() {
            "play" => MediaKeyEvent::Play,
            "pause" => MediaKeyEvent::Pause,
            "next" => MediaKeyEvent::Next,
            "previous" => MediaKeyEvent::Previous,
            "seek_by" => MediaKeyEvent::SeekBy(seconds),
            "seek_to" => MediaKeyEvent::SetPosition(seconds.max(0.0)),
            _ => return None,
        })
    }
}

fn finite(value: f64) -> f64 {
    if value.is_finite() { value } else { 0.0 }
}

/// At most `bytes` long, so an answer fits into one packet.
fn shortened(text: &str, bytes: usize) -> String {
    let mut end = text.len().min(bytes);
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    text[..end].to_owned()
}

fn seal(cipher: &ChaCha20Poly1305, label: &[u8], mut data: Vec<u8>) -> Option<Vec<u8>> {
    let nonce: [u8; NONCE] = rand::rng().random();
    let tag = cipher
        .encrypt_in_place_detached(Nonce::from_slice(&nonce), label, &mut data)
        .ok()?;
    let mut packet = Vec::with_capacity(MAGIC.len() + NONCE + data.len() + TAG);
    packet.extend_from_slice(MAGIC);
    packet.extend_from_slice(&nonce);
    packet.extend_from_slice(&data);
    packet.extend_from_slice(&tag);
    Some(packet)
}

fn open(cipher: &ChaCha20Poly1305, label: &[u8], packet: &[u8]) -> Option<Vec<u8>> {
    let sealed = packet.strip_prefix(MAGIC)?;
    if sealed.len() < NONCE + TAG {
        return None;
    }
    let (nonce, rest) = sealed.split_at(NONCE);
    let (data, tag) = rest.split_at(rest.len() - TAG);
    let mut data = data.to_vec();
    let tag: &Tag = GenericArray::from_slice(tag);
    cipher
        .decrypt_in_place_detached(Nonce::from_slice(nonce), label, &mut data, tag)
        .ok()?;
    Some(data)
}

#[cfg(test)]
mod tests {
    use super::*;

    const KEY: [u8; 32] = [7; 32];

    fn ask(session: &mut Session, body: &serde_json::Value, now: Instant) -> Reply {
        let cipher = ChaCha20Poly1305::new(Key::from_slice(&KEY));
        let packet = seal(&cipher, FROM_PHONE, body.to_string().into_bytes()).unwrap();
        let playing = NowPlaying {
            title: "Song".to_owned(),
            position: 3.0,
            ..NowPlaying::default()
        };
        let (answer, event) = session.answer(&packet, now, Some(playing)).unwrap();
        let body = open(&cipher, FROM_COMPUTER, &answer).unwrap();
        // An answer sent back is not a request.
        assert!(session.answer(&answer, now, None).is_none());
        (serde_json::from_slice(&body).unwrap(), event)
    }

    type Reply = (serde_json::Value, Option<MediaKeyEvent>);

    #[test]
    fn a_command_runs_once_and_only_while_its_stamp_is_fresh() {
        let mut session = Session::new(&KEY, "Desk");
        let now = Instant::now();
        let status = serde_json::json!({"id": "a", "command": "status"});
        let (answer, event) = ask(&mut session, &status, now);
        assert_eq!(event, None);
        assert_eq!(answer["playing"]["title"], "Song");
        assert_eq!(answer["computer"], "Desk");
        let stamp = answer["stamp"].clone();

        let seek =
            serde_json::json!({"id": "b", "stamp": stamp, "command": "seek_by", "seconds": -10});
        assert_eq!(
            ask(&mut session, &seek, now).1,
            Some(MediaKeyEvent::SeekBy(-10.0))
        );
        // Sent again after a lost answer.
        let (answer, event) = ask(&mut session, &seek, now + Duration::from_secs(3));
        assert_eq!((answer["accepted"].as_bool(), event), (Some(true), None));

        // Recorded and sent again later, or meant for an earlier run.
        let late = now + Duration::from_secs(90);
        let (answer, event) = ask(&mut session, &seek, late);
        assert_eq!((answer["accepted"].as_bool(), event), (Some(false), None));
        let other = serde_json::json!({"id": "c", "stamp": "0-0", "command": "pause"});
        assert_eq!(ask(&mut session, &other, now).1, None);
    }

    #[test]
    fn another_code_gets_no_answer() {
        let mut session = Session::new(&KEY, "");
        let other = ChaCha20Poly1305::new(Key::from_slice(&[8; 32]));
        let packet = seal(
            &other,
            FROM_PHONE,
            br#"{"id":"a","command":"status"}"#.to_vec(),
        )
        .unwrap();
        assert!(session.answer(&packet, Instant::now(), None).is_none());
        for junk in [&b""[..], b"AP2", b"AP2 too short"] {
            assert!(session.answer(junk, Instant::now(), None).is_none());
        }
    }

    /// `DesktopRemoteTests.swift` checks the same value.
    #[test]
    fn the_phone_derives_the_same_key() {
        let expected = [
            0x70, 0xa6, 0x04, 0x62, 0x7e, 0xe8, 0x34, 0x6b, 0xa8, 0x90, 0x83, 0x4a, 0x97, 0xf0,
            0x09, 0x99, 0x5a, 0x2c, 0xcd, 0xb1, 0x10, 0x4e, 0x7c, 0xa6, 0x82, 0x1e, 0x5c, 0xc1,
            0xbc, 0x23, 0x11, 0x9a,
        ];
        assert_eq!(derive_key("abcd-EFGH jkmn"), expected);
    }

    #[test]
    fn long_titles_fit_into_one_packet() {
        let mut session = Session::new(&KEY, &"\u{17e}".repeat(500));
        let cipher = ChaCha20Poly1305::new(Key::from_slice(&KEY));
        let packet = seal(
            &cipher,
            FROM_PHONE,
            br#"{"id":"a","command":"status"}"#.to_vec(),
        )
        .unwrap();
        let playing = NowPlaying {
            title: "\u{65e5}".repeat(2000),
            artist: "\u{65e5}".repeat(2000),
            ..NowPlaying::default()
        };
        let (answer, _) = session
            .answer(&packet, Instant::now(), Some(playing))
            .unwrap();
        assert!(answer.len() < 1200, "{}", answer.len());
    }

    #[test]
    fn the_receiver_answers_over_the_network_and_stops() {
        let socket = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let address = socket.local_addr().unwrap();
        let (sender, events) = std::sync::mpsc::channel();
        let remote = PhoneRemote::serve("ABCD", socket, false, move |event| {
            let _ = sender.send(event);
        })
        .unwrap();
        remote.show(None);
        let cipher = ChaCha20Poly1305::new(Key::from_slice(&derive_key("ABCD")));
        let phone = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        phone
            .set_read_timeout(Some(Duration::from_secs(20)))
            .unwrap();
        let ask = |body: serde_json::Value| -> serde_json::Value {
            let packet = seal(&cipher, FROM_PHONE, body.to_string().into_bytes()).unwrap();
            phone.send_to(&packet, address).unwrap();
            let mut buffer = [0; 2048];
            let length = phone.recv(&mut buffer).unwrap();
            serde_json::from_slice(&open(&cipher, FROM_COMPUTER, &buffer[..length]).unwrap())
                .unwrap()
        };
        let status = ask(serde_json::json!({"id": "1", "command": "status"}));
        assert!(status.get("playing").is_none());
        let done =
            ask(serde_json::json!({"id": "2", "stamp": status["stamp"], "command": "pause"}));
        assert_eq!(done["accepted"], true);
        assert_eq!(
            events.recv_timeout(Duration::from_secs(5)),
            Ok(MediaKeyEvent::Pause)
        );
        drop(remote);
        assert!(UdpSocket::bind(address).is_ok());
    }

    #[test]
    fn the_answer_comes_from_the_address_that_was_asked() {
        let Some(asked) = local_address() else {
            return;
        };
        let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).unwrap();
        let port = socket.local_addr().unwrap().port();
        let remote = PhoneRemote::serve("ABCD", socket, false, |_| {}).unwrap();
        let cipher = ChaCha20Poly1305::new(Key::from_slice(&derive_key("ABCD")));
        // macOS would answer a loopback address from the loopback address.
        // Windows does not let that one reach the network address at all.
        let phone = UdpSocket::bind(if cfg!(windows) {
            (asked, 0)
        } else {
            (Ipv4Addr::LOCALHOST, 0)
        })
        .unwrap();
        phone
            .set_read_timeout(Some(Duration::from_secs(20)))
            .unwrap();
        let status = br#"{"id":"a","command":"status"}"#.to_vec();
        let packet = seal(&cipher, FROM_PHONE, status).unwrap();
        phone.send_to(&packet, (asked, port)).unwrap();
        let (_, sender) = phone.recv_from(&mut [0; 2048]).unwrap();
        assert_eq!(sender, SocketAddr::from((asked, port)));
        drop(remote);
    }
}
