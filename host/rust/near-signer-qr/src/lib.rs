//! The computer's side of NEAR Signer's camera transfer: a request becomes a loop of QR codes
//! for the phone's camera, and the phone's answer, one QR code (or its typed text; a loop of
//! codes for an answer too long for one), becomes a signature or a public key. The wire format
//! is in the near-signer repository's README, "Camera transfer (QR codes)"; the Swift core and
//! `host/optical/` (JavaScript) implement the same bytes.
//!
//! A recovery phrase holds two trees of keys at the same paths: ed25519 (SLIP-10, as a Ledger
//! derives) and ML-DSA-65 (post-quantum, NEP-649). A request names the tree with its
//! [`Request::key_type`] (bit `0x40` of the instruction byte), and the answer is typed by its
//! length ([`Response::key_type`]). [`account_id`] gives the account an ML-DSA-65 key controls,
//! its universal account id (NEP-655), as [`public_key_text`] gives the key's text form.
//!
//! [`terminal::run`] does the whole exchange in a terminal. The pieces are public for tools
//! that draw the codes themselves.

use std::collections::{HashMap, HashSet};
use std::fmt;

/// Every request code starts with it.
pub const FRAME_PREFIX: &str = "NS1:";
/// Every code of a multi-code answer starts with it; the frames are otherwise the request's.
pub const RESPONSE_FRAME_PREFIX: &str = "NSR1:";
/// The fragment size the phone uses for a multi-code answer.
pub const RESPONSE_FRAGMENT_SIZE: usize = 300;
/// The most bytes one frame carries.
pub const MAX_FRAGMENT_SIZE: usize = 1200;
pub const ED25519_PUBLIC_KEY_LENGTH: usize = 32;
pub const ED25519_SIGNATURE_LENGTH: usize = 64;
pub const ML_DSA_65_PUBLIC_KEY_LENGTH: usize = 1952;
pub const ML_DSA_65_SIGNATURE_LENGTH: usize = 3309;
/// What NEAR hashes with the raw ML-DSA-65 key to get the handle the chain stores.
pub const ML_DSA_65_HANDLE_DOMAIN: &[u8] = b"near:ml-dsa-65-pubkey-hash:v1";
/// The Bluetooth payload limit plus the instruction and path in front of it.
pub const MAX_MESSAGE_LENGTH: usize = 1_600_021;
const MAX_FRAGMENT_COUNT: usize = 65_535;
const HEADER_LENGTH: usize = 19;
const FRAME_TYPE: u8 = 0x01;
const RESPONSE_TYPE: u8 = 0x02;
const PATH_LEVELS: usize = 5;
const HARDENED: u32 = 0x8000_0000;
/// Set on the instruction byte when the payload is sent compressed (raw DEFLATE after a u32
/// length).
const COMPRESSED_FLAG: u8 = 0x80;
/// Set on the instruction byte when the request is for the phrase's ML-DSA-65 tree (NEP-649);
/// without it, the ed25519 tree. The Bluetooth APDUs carry the same bit in P1.
const ML_DSA_65_FLAG: u8 = 0x40;
/// The most a payload may inflate to: the Bluetooth limit.
const MAX_PAYLOAD_LENGTH: usize = 1_600_000;
/// Payloads shorter than this are never worth compressing.
const COMPRESS_FROM: usize = 64;

/// Base45 (RFC 9285): two bytes become three characters of the QR alphanumeric set, the densest
/// text a QR code holds. The request frames use it.
pub mod base45 {
    const ALPHABET: &[u8; 45] = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:";

    fn value(character: u8) -> Option<usize> {
        ALPHABET.iter().position(|&c| c == character)
    }

    pub fn encode(bytes: &[u8]) -> String {
        let mut text = String::with_capacity(bytes.len().div_ceil(2) * 3);
        let (pairs, rest) = bytes.as_chunks::<2>();
        for pair in pairs {
            let value = usize::from(u16::from_be_bytes(*pair));
            text.push(ALPHABET[value % 45] as char);
            text.push(ALPHABET[value / 45 % 45] as char);
            text.push(ALPHABET[value / 45 / 45] as char);
        }
        if let [last] = rest {
            let value = usize::from(*last);
            text.push(ALPHABET[value % 45] as char);
            text.push(ALPHABET[value / 45] as char);
        }
        text
    }

    /// None for characters outside the alphabet, a length of 3n + 1, or a group above 65 535
    /// (255 for the final pair).
    pub fn decode(text: &str) -> Option<Vec<u8>> {
        let characters = text.as_bytes();
        if characters.len() % 3 == 1 {
            return None;
        }
        let mut bytes = Vec::with_capacity(characters.len() / 3 * 2 + 1);
        let mut index = 0;
        while index < characters.len() {
            let c = value(characters[index])?;
            let d = value(characters[index + 1])?;
            if characters.len() - index >= 3 {
                let e = value(characters[index + 2])?;
                let value = c + d * 45 + e * 45 * 45;
                if value > 0xFFFF {
                    return None;
                }
                bytes.push((value >> 8) as u8);
                bytes.push((value & 0xFF) as u8);
                index += 3;
            } else {
                let value = c + d * 45;
                if value > 0xFF {
                    return None;
                }
                bytes.push(value as u8);
                index += 2;
            }
        }
        Some(bytes)
    }
}

/// Crockford's base32: the response is shown in it, because a person may have to type it.
/// Encoding is uppercase without padding; decoding forgives case, spaces, hyphens, and the
/// look-alikes `I`, `L` (1) and `O` (0).
pub mod base32 {
    const ALPHABET: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";

    fn value(character: u8) -> Option<u32> {
        match character.to_ascii_uppercase() {
            b'I' | b'L' => Some(1),
            b'O' => Some(0),
            c => ALPHABET.iter().position(|&a| a == c).map(|v| v as u32),
        }
    }

    pub fn encode(bytes: &[u8]) -> String {
        let mut text = String::with_capacity((bytes.len() * 8).div_ceil(5));
        let mut buffer: u32 = 0;
        let mut bits = 0;
        for &byte in bytes {
            buffer = buffer << 8 | u32::from(byte);
            bits += 8;
            while bits >= 5 {
                bits -= 5;
                text.push(ALPHABET[(buffer >> bits & 0x1F) as usize] as char);
            }
            buffer &= (1 << bits) - 1;
        }
        if bits > 0 {
            text.push(ALPHABET[(buffer << (5 - bits) & 0x1F) as usize] as char);
        }
        text
    }

    /// None for any other character, or when the characters don't end on a byte boundary with
    /// zero padding bits (a typo in the last character).
    pub fn decode(text: &str) -> Option<Vec<u8>> {
        let mut bytes = Vec::with_capacity(text.len() * 5 / 8);
        let mut buffer: u32 = 0;
        let mut bits = 0;
        for &character in text.as_bytes() {
            if character == b' ' || character == b'-' {
                continue;
            }
            buffer = buffer << 5 | value(character)?;
            bits += 5;
            if bits >= 8 {
                bits -= 8;
                bytes.push((buffer >> bits & 0xFF) as u8);
            }
            buffer &= (1 << bits) - 1;
        }
        if bits >= 5 || buffer != 0 {
            return None;
        }
        Some(bytes)
    }
}

/// Base58 (the Bitcoin alphabet NEAR uses for keys and hashes).
pub mod base58 {
    const ALPHABET: &[u8; 58] = b"123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";

    pub fn encode(bytes: &[u8]) -> String {
        let mut digits: Vec<u8> = Vec::new();
        for &byte in bytes {
            let mut carry = u32::from(byte);
            for digit in digits.iter_mut() {
                carry += u32::from(*digit) << 8;
                *digit = (carry % 58) as u8;
                carry /= 58;
            }
            while carry > 0 {
                digits.push((carry % 58) as u8);
                carry /= 58;
            }
        }
        let zeros = bytes.iter().take_while(|&&b| b == 0).count();
        let mut text = String::with_capacity(zeros + digits.len());
        text.extend(std::iter::repeat_n('1', zeros));
        text.extend(digits.iter().rev().map(|&d| ALPHABET[d as usize] as char));
        text
    }

    pub fn decode(text: &str) -> Option<Vec<u8>> {
        let mut bytes: Vec<u8> = Vec::new();
        for character in text.bytes() {
            let mut carry = ALPHABET.iter().position(|&c| c == character)? as u32;
            for byte in bytes.iter_mut() {
                carry += u32::from(*byte) * 58;
                *byte = (carry & 0xFF) as u8;
                carry >>= 8;
            }
            while carry > 0 {
                bytes.push((carry & 0xFF) as u8);
                carry >>= 8;
            }
        }
        let zeros = text.bytes().take_while(|&c| c == b'1').count();
        let mut out = vec![0; zeros];
        out.extend(bytes.iter().rev());
        Some(out)
    }
}

/// Standard base64 with padding, as near-cli-rs prints transactions.
pub mod base64 {
    const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

    pub fn encode(bytes: &[u8]) -> String {
        let mut text = String::with_capacity(bytes.len().div_ceil(3) * 4);
        for chunk in bytes.chunks(3) {
            let value = chunk
                .iter()
                .enumerate()
                .fold(0u32, |acc, (i, &b)| acc | u32::from(b) << (16 - 8 * i));
            for i in 0..4 {
                if i <= chunk.len() {
                    text.push(ALPHABET[(value >> (18 - 6 * i) & 0x3F) as usize] as char);
                } else {
                    text.push('=');
                }
            }
        }
        text
    }

    pub fn decode(text: &str) -> Option<Vec<u8>> {
        let clean: Vec<u8> = text
            .bytes()
            .filter(|c| !c.is_ascii_whitespace() && *c != b'=')
            .collect();
        if clean.len() % 4 == 1 {
            return None;
        }
        let mut bytes = Vec::with_capacity(clean.len() * 3 / 4);
        for chunk in clean.chunks(4) {
            let mut value = 0u32;
            for (i, &c) in chunk.iter().enumerate() {
                let digit = match c {
                    b'A'..=b'Z' => c - b'A',
                    b'a'..=b'z' => c - b'a' + 26,
                    b'0'..=b'9' => c - b'0' + 52,
                    b'+' | b'-' => 62,
                    b'/' | b'_' => 63,
                    _ => return None,
                };
                value |= u32::from(digit) << (18 - 6 * i);
            }
            for i in 0..chunk.len() - 1 {
                bytes.push((value >> (16 - 8 * i) & 0xFF) as u8);
            }
        }
        Some(bytes)
    }
}

/// CRC-32 (IEEE 802.3, the one zlib and PNG use).
pub fn crc32(bytes: &[u8]) -> u32 {
    crc32fast::hash(bytes)
}

/// Which fragments frame `sequence` of a transfer with `fragment_count` fragments carries: the
/// fragment itself below the count, a pseudo-random XOR set above it, chosen the same way by the
/// computer that shows the frames and the phone that reads them (xorshift32, the ideal soliton
/// degree, a partial Fisher-Yates shuffle).
pub fn fountain_indexes(session_id: u32, sequence: u32, fragment_count: usize) -> Vec<usize> {
    assert!(fragment_count > 0, "a transfer has at least one fragment");
    // Even blocks of K frames carry the fragments in order, so every fragment passes by within 2K
    // frames whenever the phone starts watching; odd blocks mix them to fill in what was missed.
    let count = fragment_count as u32;
    if (sequence / count).is_multiple_of(2) {
        return vec![(sequence % count) as usize];
    }
    let mut next = fountain_generator(session_id, sequence);
    let degree = soliton_degree(next(), fragment_count);
    // Only the swapped positions of 0..fragment_count are kept, so a large transfer doesn't
    // allocate the whole array per frame.
    let mut swapped: HashMap<usize, usize> = HashMap::new();
    let mut chosen = Vec::with_capacity(degree);
    for i in 0..degree {
        let j = i + (next() % (fragment_count - i) as u32) as usize;
        let at_j = swapped.get(&j).copied().unwrap_or(j);
        let at_i = swapped.get(&i).copied().unwrap_or(i);
        swapped.insert(j, at_i);
        swapped.insert(i, at_j);
        chosen.push(at_j);
    }
    chosen
}

/// How many fragments frame `sequence` mixes, from the generator's first draw only: cheap even
/// when the frame mixes thousands.
pub fn fountain_degree(session_id: u32, sequence: u32, fragment_count: usize) -> usize {
    assert!(fragment_count > 0, "a transfer has at least one fragment");
    if (sequence / fragment_count as u32).is_multiple_of(2) {
        return 1;
    }
    soliton_degree(fountain_generator(session_id, sequence)(), fragment_count)
}

/// xorshift32, seeded so that both sides derive the same sequence.
fn fountain_generator(session_id: u32, sequence: u32) -> impl FnMut() -> u32 {
    let mut state = session_id ^ sequence.wrapping_mul(0x9E37_79B9);
    if state == 0 {
        state = 0x9E37_79B9;
    }
    move || {
        state ^= state << 13;
        state ^= state >> 17;
        state ^= state << 5;
        state
    }
}

/// Ideal soliton distribution: half the mixed frames combine 2 fragments, a sixth 3, and so on.
fn soliton_degree(u: u32, fragment_count: usize) -> usize {
    ((u64::from(u32::MAX) / ((1u64 << 32) - u64::from(u))) as usize + 1).min(fragment_count)
}

#[derive(Debug)]
pub enum Error {
    /// The message is empty or longer than [`MAX_MESSAGE_LENGTH`].
    MessageTooLong(usize),
    /// The fragment size is not 1..=[`MAX_FRAGMENT_SIZE`].
    FragmentSize(usize),
    /// The message would take more than 65 535 fragments at this fragment size.
    TooManyFragments(usize),
    /// Not five hardened levels under `44'/397'`.
    BadPath(String),
    /// The text is not a response code (a typo, or another QR code).
    NotAResponse,
    /// A response to a different request.
    OtherSession {
        expected: u32,
        got: u32,
    },
    /// The phone answered with this status word instead of `9000`.
    Status(u16),
    Io(std::io::Error),
    /// Standard input ended before an answer was typed.
    Cancelled,
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::MessageTooLong(len) => {
                write!(
                    f,
                    "the message is {len} bytes; it must be 1 to {MAX_MESSAGE_LENGTH} bytes"
                )
            }
            Error::FragmentSize(size) => write!(
                f,
                "the fragment size is {size}; it must be 1 to {MAX_FRAGMENT_SIZE}"
            ),
            Error::TooManyFragments(count) => {
                write!(f, "the message would take {count} fragments; at most {MAX_FRAGMENT_COUNT} are possible")
            }
            Error::BadPath(path) => write!(
                f,
                "{path:?} is not a NEAR account path (five hardened levels under 44'/397')"
            ),
            Error::NotAResponse => write!(f, "not a NEAR Signer response code (check for typos)"),
            Error::OtherSession { expected, got } => {
                write!(f, "the response is for another request (session {got:08x}, this one is {expected:08x})")
            }
            Error::Status(status) => write!(f, "{} (status {status:04X})", status_message(*status)),
            Error::Io(error) => write!(f, "{error}"),
            Error::Cancelled => write!(f, "cancelled"),
        }
    }
}

impl std::error::Error for Error {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Error::Io(error) => Some(error),
            _ => None,
        }
    }
}

impl From<std::io::Error> for Error {
    fn from(error: std::io::Error) -> Self {
        Error::Io(error)
    }
}

fn status_message(status: u16) -> &'static str {
    match status {
        0x9000 => "OK",
        0x6985 => "rejected on the phone",
        0xB005 => "the phone could not decode the request",
        0xB00B => "bad derivation path, or no key of the requested type on the phone",
        0xB00D => "the transaction's key is not the phone's key at that path",
        0x5515 => "no key on the phone",
        0x6A80 => "invalid data",
        0x6D00 => "the phone doesn't know this request",
        0x6601 => "the phone is busy with another request",
        _ => "unknown status word",
    }
}

fn push_u32(bytes: &mut Vec<u8>, value: u32) {
    bytes.extend_from_slice(&value.to_be_bytes());
}

/// Raw DEFLATE (RFC 1951, no zlib or gzip header) at the highest level.
fn deflate(bytes: &[u8]) -> Vec<u8> {
    use std::io::Write;
    let mut encoder = flate2::write::DeflateEncoder::new(
        Vec::with_capacity(bytes.len() / 2),
        flate2::Compression::best(),
    );
    // Writing to a Vec cannot fail.
    let _ = encoder.write_all(bytes);
    encoder.finish().unwrap_or_default()
}

/// Inflates raw DEFLATE into exactly `length` bytes: fewer, more, or a stream that doesn't end
/// there is None. The output is bounded before anything is decoded.
fn inflate_exact(deflated: &[u8], length: usize) -> Option<Vec<u8>> {
    use std::io::Read;
    let mut decoder = flate2::read::DeflateDecoder::new(deflated);
    let mut out = Vec::with_capacity(length);
    decoder
        .by_ref()
        .take(length as u64)
        .read_to_end(&mut out)
        .ok()?;
    if out.len() != length {
        return None;
    }
    let mut extra = [0u8; 1];
    match decoder.read(&mut extra) {
        Ok(0) => Some(out),
        _ => None,
    }
}

fn read_u32(bytes: &[u8], offset: usize) -> u32 {
    u32::from_be_bytes([
        bytes[offset],
        bytes[offset + 1],
        bytes[offset + 2],
        bytes[offset + 3],
    ])
}

fn xor_into(target: &mut [u8], other: &[u8]) {
    debug_assert_eq!(target.len(), other.len());
    for (t, o) in target.iter_mut().zip(other) {
        *t ^= o;
    }
}

/// One QR code of a transfer, decoded: a request's (`NS1:`) or a multi-code answer's (`NSR1:`).
struct Frame {
    session_id: u32,
    length: usize,
    fragment_size: usize,
    crc: u32,
    sequence: u32,
    data: Vec<u8>,
}

impl Frame {
    /// None unless `text` starts with `prefix` and is a well-formed frame within the limits;
    /// other QR codes, and frames with the other prefix, give None.
    fn parse(text: &str, prefix: &str) -> Option<Self> {
        let encoded = text.strip_prefix(prefix)?;
        let bytes = base45::decode(encoded)?;
        if bytes.len() < HEADER_LENGTH || bytes[0] != FRAME_TYPE {
            return None;
        }
        let frame = Frame {
            session_id: read_u32(&bytes, 1),
            length: read_u32(&bytes, 5) as usize,
            fragment_size: usize::from(bytes[9]) << 8 | usize::from(bytes[10]),
            crc: read_u32(&bytes, 11),
            sequence: read_u32(&bytes, 15),
            data: bytes[HEADER_LENGTH..].to_vec(),
        };
        let within_limits = (1..=MAX_MESSAGE_LENGTH).contains(&frame.length)
            && (1..=MAX_FRAGMENT_SIZE).contains(&frame.fragment_size)
            && frame.data.len() == frame.fragment_size
            && frame.fragment_count() <= MAX_FRAGMENT_COUNT;
        within_limits.then_some(frame)
    }

    fn fragment_count(&self) -> usize {
        self.length.div_ceil(self.fragment_size)
    }

    fn text(&self, prefix: &str) -> String {
        let mut bytes = Vec::with_capacity(HEADER_LENGTH + self.data.len());
        bytes.push(FRAME_TYPE);
        push_u32(&mut bytes, self.session_id);
        push_u32(&mut bytes, self.length as u32);
        bytes.push((self.fragment_size >> 8) as u8);
        bytes.push((self.fragment_size & 0xFF) as u8);
        push_u32(&mut bytes, self.crc);
        push_u32(&mut bytes, self.sequence);
        bytes.extend_from_slice(&self.data);
        format!("{prefix}{}", base45::encode(&bytes))
    }
}

/// The sending side: splits a message into fragments and produces frame after frame, for as
/// long as the other side needs. The computer sends requests (`NS1:`); the phone sends answers
/// too long for one code the same way under `NSR1:` ([`Sender::with_prefix`]).
pub struct Sender {
    prefix: String,
    session_id: u32,
    fragment_size: usize,
    length: usize,
    crc: u32,
    fragments: Vec<Vec<u8>>,
}

impl Sender {
    /// Request frames (`NS1:`). A message shorter than `fragment_size` is sent as one fragment
    /// of its own length.
    pub fn new(message: Vec<u8>, session_id: u32, fragment_size: usize) -> Result<Self, Error> {
        Self::with_prefix(message, session_id, fragment_size, FRAME_PREFIX)
    }

    /// Frames starting with `prefix`: [`FRAME_PREFIX`] for a request, [`RESPONSE_FRAME_PREFIX`]
    /// for an answer.
    pub fn with_prefix(
        message: Vec<u8>,
        session_id: u32,
        fragment_size: usize,
        prefix: &str,
    ) -> Result<Self, Error> {
        if message.is_empty() || message.len() > MAX_MESSAGE_LENGTH {
            return Err(Error::MessageTooLong(message.len()));
        }
        if !(1..=MAX_FRAGMENT_SIZE).contains(&fragment_size) {
            return Err(Error::FragmentSize(fragment_size));
        }
        let fragment_size = fragment_size.min(message.len());
        let count = message.len().div_ceil(fragment_size);
        if count > MAX_FRAGMENT_COUNT {
            return Err(Error::TooManyFragments(count));
        }
        let length = message.len();
        let crc = crc32(&message);
        let mut padded = message;
        padded.resize(count * fragment_size, 0);
        Ok(Sender {
            prefix: prefix.to_string(),
            session_id,
            fragment_size,
            length,
            crc,
            fragments: padded.chunks(fragment_size).map(<[u8]>::to_vec).collect(),
        })
    }

    pub fn session_id(&self) -> u32 {
        self.session_id
    }

    /// What every frame text starts with.
    pub fn prefix(&self) -> &str {
        &self.prefix
    }

    /// K: how many fragments the message takes.
    pub fn fragment_count(&self) -> usize {
        self.fragments.len()
    }

    pub fn fragment_size(&self) -> usize {
        self.fragment_size
    }

    pub fn message_len(&self) -> usize {
        self.length
    }

    /// The text of frame `sequence`, to show as a QR code.
    pub fn frame(&self, sequence: u32) -> String {
        let indexes = fountain_indexes(self.session_id, sequence, self.fragments.len());
        let mut data = self.fragments[indexes[0]].clone();
        for &index in &indexes[1..] {
            xor_into(&mut data, &self.fragments[index]);
        }
        Frame {
            session_id: self.session_id,
            length: self.length,
            fragment_size: self.fragment_size,
            crc: self.crc,
            sequence,
            data,
        }
        .text(&self.prefix)
    }
}

/// How far a transfer has come.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Progress {
    /// Fragments recovered.
    pub known: usize,
    /// K, the fragments the message takes.
    pub total: usize,
    /// Message bytes.
    pub length: usize,
    pub session_id: u32,
}

/// What one received code did.
#[derive(Debug, PartialEq, Eq)]
pub enum Outcome {
    /// Not a frame with the receiver's prefix: another QR code in view. Ignore silently.
    NotAFrame,
    /// The frame carried nothing new.
    Duplicate,
    /// A frame of another transfer, ignored. Three in a row from one new session start over with
    /// it (reported as `Progress`).
    OtherSession,
    Progress(Progress),
    /// The message, checksum verified, padding removed.
    Complete(Vec<u8>),
    /// Checksum mismatch, or frames of one session disagreeing about the message: the receiver
    /// starts over. The text is for the user.
    Invalid(String),
}

struct Session {
    id: u32,
    length: usize,
    fragment_size: usize,
    crc: u32,
    count: usize,
}

struct Mixed {
    unknown: HashSet<usize>,
    data: Vec<u8>,
}

/// Unknown fragment indexes the kept mixed frames may hold in all, per fragment of the message.
/// Each costs a set entry, so without a budget a hostile screen could declare 65 535 one-byte
/// fragments and show frames mixing tens of thousands of them: gigabytes across the kept frames.
/// An honest transfer stays far below it (frames mix about ln K fragments on average).
const HELD_INDEXES_PER_FRAGMENT: usize = 16;

/// A mixed frame of more fragments than this is skipped before they are chosen, as in the phone's
/// receiver: choosing them costs a map and a set that size at every read of a code a hostile
/// screen can hold still. Under the ideal soliton about 0.1% of mixed frames mix more, and they
/// almost never peel.
const MAX_MIXED_DEGREE: usize = 1024;

/// The receiving side (the phone's for a request, the computer's for a multi-code answer, or a
/// test's): fed the text of every QR code seen, it recovers the message by peeling. Mirrors the
/// Swift receiver rule for rule.
pub struct Receiver {
    prefix: String,
    session: Option<Session>,
    known: Vec<Option<Vec<u8>>>,
    known_count: usize,
    mixed: Vec<Mixed>,
    /// Unknown fragment indexes held across `mixed`.
    held_indexes: usize,
    finished: bool,
    progress: Option<Progress>,
    other_session_id: Option<u32>,
    other_session_frames: usize,
}

impl Default for Receiver {
    fn default() -> Self {
        Self::new()
    }
}

impl Receiver {
    /// Collects request frames (`NS1:`).
    pub fn new() -> Self {
        Self::with_prefix(FRAME_PREFIX)
    }

    /// Collects the frames starting with `prefix`: [`RESPONSE_FRAME_PREFIX`] for the phone's
    /// multi-code answer, whose complete message [`Response::from_bytes`] reads.
    pub fn with_prefix(prefix: &str) -> Self {
        Receiver {
            prefix: prefix.to_string(),
            session: None,
            known: Vec::new(),
            known_count: 0,
            mixed: Vec::new(),
            held_indexes: 0,
            finished: false,
            progress: None,
            other_session_id: None,
            other_session_frames: 0,
        }
    }

    /// What the frames this receiver collects start with.
    pub fn prefix(&self) -> &str {
        &self.prefix
    }

    pub fn receive(&mut self, text: &str) -> Outcome {
        let Some(frame) = Frame::parse(text, &self.prefix) else {
            return Outcome::NotAFrame;
        };
        match &self.session {
            Some(session) if frame.session_id != session.id => {
                if self.other_session_id == Some(frame.session_id) {
                    self.other_session_frames += 1;
                } else {
                    self.other_session_id = Some(frame.session_id);
                    self.other_session_frames = 1;
                }
                if self.other_session_frames < 3 {
                    return Outcome::OtherSession;
                }
                self.reset();
                self.start(&frame);
            }
            Some(session) => {
                self.other_session_id = None;
                self.other_session_frames = 0;
                if frame.length != session.length
                    || frame.fragment_size != session.fragment_size
                    || frame.crc != session.crc
                {
                    self.reset();
                    return Outcome::Invalid(
                        "The codes disagree about the request (its size or checksum). Scanning starts over.".into(),
                    );
                }
                if self.finished {
                    return Outcome::Duplicate;
                }
            }
            None => self.start(&frame),
        }
        self.absorb(frame)
    }

    pub fn progress(&self) -> Option<&Progress> {
        self.progress.as_ref()
    }

    /// The session in progress or just completed; stays until `reset`.
    pub fn session_id(&self) -> Option<u32> {
        self.session.as_ref().map(|session| session.id)
    }

    /// Forgets the transfer in progress; the prefix stays.
    pub fn reset(&mut self) {
        *self = Self::with_prefix(&self.prefix);
    }

    fn start(&mut self, frame: &Frame) {
        let count = frame.fragment_count();
        self.session = Some(Session {
            id: frame.session_id,
            length: frame.length,
            fragment_size: frame.fragment_size,
            crc: frame.crc,
            count,
        });
        self.known = vec![None; count];
        self.known_count = 0;
        self.mixed.clear();
        self.held_indexes = 0;
        self.finished = false;
        self.update_progress();
    }

    fn absorb(&mut self, frame: Frame) -> Outcome {
        let (id, count) = match &self.session {
            Some(session) => (session.id, session.count),
            None => return Outcome::NotAFrame,
        };
        if fountain_degree(id, frame.sequence, count) > MAX_MIXED_DEGREE {
            return Outcome::Duplicate;
        }
        let mut data = frame.data;
        let mut unknown = HashSet::new();
        for index in fountain_indexes(id, frame.sequence, count) {
            match &self.known[index] {
                Some(fragment) => xor_into(&mut data, fragment),
                None => {
                    unknown.insert(index);
                }
            }
        }
        match unknown.len() {
            0 => return Outcome::Duplicate,
            1 => {
                let index = *unknown.iter().next().expect("one unknown");
                self.learn(index, data);
            }
            _ => {
                if self.mixed.iter().any(|entry| entry.unknown == unknown) {
                    return Outcome::Duplicate;
                }
                // Bounded: a hostile or very long stream can't grow memory without end. The
                // oldest frames go first, to keep at most 4096 frames and the budget of unknown
                // indexes.
                let cap = (4 * count).clamp(16, 4096);
                let budget = HELD_INDEXES_PER_FRAGMENT * count;
                while !self.mixed.is_empty()
                    && (self.mixed.len() >= cap || self.held_indexes + unknown.len() > budget)
                {
                    self.held_indexes -= self.mixed.remove(0).unknown.len();
                }
                self.held_indexes += unknown.len();
                self.mixed.push(Mixed { unknown, data });
            }
        }
        self.update_progress();
        if self.known_count < count {
            return Outcome::Progress(self.progress.clone().expect("progress after a frame"));
        }
        let (fragment_size, length, crc) = self
            .session
            .as_ref()
            .map(|s| (s.fragment_size, s.length, s.crc))
            .expect("session");
        self.finished = true;
        self.mixed.clear();
        self.held_indexes = 0;
        let mut message: Vec<u8> = Vec::with_capacity(count * fragment_size);
        for fragment in &self.known {
            message.extend_from_slice(fragment.as_ref().expect("every fragment is known"));
        }
        message.truncate(length);
        if crc32(&message) != crc {
            self.reset();
            return Outcome::Invalid(
                "The request's checksum doesn't match. Scanning starts over.".into(),
            );
        }
        Outcome::Complete(message)
    }

    /// Records a recovered fragment and peels every mixed frame it completes, in cascade.
    fn learn(&mut self, index: usize, data: Vec<u8>) {
        let mut queue = vec![index];
        self.known[index] = Some(data);
        self.known_count += 1;
        while let Some(solved) = queue.pop() {
            let solved_data = self.known[solved]
                .clone()
                .expect("solved fragment is known");
            let mut remaining = Vec::with_capacity(self.mixed.len());
            for mut entry in self.mixed.drain(..) {
                if !entry.unknown.remove(&solved) {
                    remaining.push(entry);
                    continue;
                }
                self.held_indexes -= 1;
                xor_into(&mut entry.data, &solved_data);
                if entry.unknown.len() == 1 {
                    self.held_indexes -= 1;
                    let next = *entry.unknown.iter().next().expect("one unknown");
                    if self.known[next].is_none() {
                        self.known[next] = Some(entry.data);
                        self.known_count += 1;
                        queue.push(next);
                    }
                } else if entry.unknown.len() > 1 {
                    remaining.push(entry);
                }
            }
            self.mixed = remaining;
        }
    }

    /// Unknown fragment indexes held across the kept mixed frames (for tests of the bound).
    #[cfg(test)]
    fn held_indexes(&self) -> usize {
        debug_assert_eq!(
            self.held_indexes,
            self.mixed
                .iter()
                .map(|entry| entry.unknown.len())
                .sum::<usize>()
        );
        self.held_indexes
    }

    fn update_progress(&mut self) {
        if let Some(session) = &self.session {
            self.progress = Some(Progress {
                known: self.known_count,
                total: session.count,
                length: session.length,
                session_id: session.id,
            });
        }
    }
}

/// What the phone is asked to do: the instruction byte of the Ledger APDU it corresponds to.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Transaction = 0x02,
    PublicKey = 0x04,
    Nep413 = 0x07,
    Nep366 = 0x08,
}

impl Kind {
    fn from_byte(byte: u8) -> Option<Self> {
        match byte {
            0x02 => Some(Kind::Transaction),
            0x04 => Some(Kind::PublicKey),
            0x07 => Some(Kind::Nep413),
            0x08 => Some(Kind::Nep366),
            _ => None,
        }
    }

    /// The name the JavaScript tools use.
    pub fn name(self) -> &'static str {
        match self {
            Kind::Transaction => "transaction",
            Kind::PublicKey => "publicKey",
            Kind::Nep413 => "nep413",
            Kind::Nep366 => "nep366",
        }
    }
}

/// The message the request frames carry: what the Ledger APDU would, with the instruction in
/// front.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Request {
    pub kind: Kind,
    /// The five hardened levels as sent (index | 0x8000_0000).
    pub path: [u32; PATH_LEVELS],
    /// Which of the phrase's two trees the path is in: ed25519, or ML-DSA-65 (NEP-649, the same
    /// paths). A transaction or delegate action must name a key of this type at the path, or the
    /// phone refuses it (`B00D`); a wallet holding a single key answers only its own type.
    pub key_type: KeyType,
    /// `borsh(Transaction)`, `borsh(Payload)` or `borsh(DelegateAction)`; empty for a public key.
    pub payload: Vec<u8>,
}

impl Request {
    /// `path` is `44'/397'/0'/0'/1'` or `m/44'/397'/0'/0'/1'`: exactly five hardened levels under
    /// `44'/397'`. The request is for the ed25519 tree; [`Request::with_key_type`] picks the
    /// other.
    pub fn new(kind: Kind, path: &str, payload: Vec<u8>) -> Result<Self, Error> {
        let path = parse_path(path).ok_or_else(|| Error::BadPath(path.to_string()))?;
        Ok(Request {
            kind,
            path,
            key_type: KeyType::Ed25519,
            payload,
        })
    }

    /// The same request for the key of `key_type` at the path. For a transaction or a delegate
    /// action, the type of the key it names.
    #[must_use]
    pub fn with_key_type(self, key_type: KeyType) -> Self {
        Request { key_type, ..self }
    }

    /// The instruction byte: the kind, with bit `0x40` for the ML-DSA-65 tree.
    fn instruction(&self) -> u8 {
        match self.key_type {
            KeyType::Ed25519 => self.kind as u8,
            KeyType::MlDsa65 => self.kind as u8 | ML_DSA_65_FLAG,
        }
    }

    /// The plain message: instruction, path, payload.
    pub fn message(&self) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(1 + 4 * PATH_LEVELS + self.payload.len());
        bytes.push(self.instruction());
        for &level in &self.path {
            push_u32(&mut bytes, level);
        }
        bytes.extend_from_slice(&self.payload);
        bytes
    }

    /// The message to send: the payload compressed (instruction | 0x80, its length as u32, then
    /// raw DEFLATE) when it is at least 64 bytes and that saves space (contract code shrinks
    /// about three times; a transfer doesn't), else the plain message. A public key request is
    /// never compressed. The signature still covers the plain payload. The key type's bit stays
    /// as it is (`C2`: a compressed transaction for the ML-DSA-65 tree).
    pub fn message_for_transfer(&self) -> Vec<u8> {
        if self.kind == Kind::PublicKey
            || self.payload.len() < COMPRESS_FROM
            || self.payload.len() > MAX_PAYLOAD_LENGTH
        {
            return self.message();
        }
        let deflated = deflate(&self.payload);
        if 4 + deflated.len() >= self.payload.len() {
            return self.message();
        }
        let mut bytes = Vec::with_capacity(1 + 4 * PATH_LEVELS + 4 + deflated.len());
        bytes.push(self.instruction() | COMPRESSED_FLAG);
        for &level in &self.path {
            push_u32(&mut bytes, level);
        }
        push_u32(&mut bytes, self.payload.len() as u32);
        bytes.extend_from_slice(&deflated);
        bytes
    }

    /// None if the message is too short, names an unknown instruction or a path that isn't a
    /// NEAR account path, asks for a public key with a payload, or carries a compressed payload
    /// that doesn't inflate to exactly the length it claims.
    pub fn parse(message: &[u8]) -> Option<Self> {
        if message.len() < 1 + 4 * PATH_LEVELS {
            return None;
        }
        let compressed = message[0] & COMPRESSED_FLAG != 0;
        let key_type = if message[0] & ML_DSA_65_FLAG != 0 {
            KeyType::MlDsa65
        } else {
            KeyType::Ed25519
        };
        let kind = Kind::from_byte(message[0] & !(COMPRESSED_FLAG | ML_DSA_65_FLAG))?;
        let mut path = [0u32; PATH_LEVELS];
        for (i, level) in path.iter_mut().enumerate() {
            *level = read_u32(message, 1 + 4 * i);
        }
        if !is_account_path(&path) {
            return None;
        }
        let rest = &message[1 + 4 * PATH_LEVELS..];
        let payload = if compressed {
            if kind == Kind::PublicKey || rest.len() < 4 {
                return None;
            }
            let length = read_u32(rest, 0) as usize;
            if length == 0 || length > MAX_PAYLOAD_LENGTH {
                return None;
            }
            inflate_exact(&rest[4..], length)?
        } else {
            rest.to_vec()
        };
        if kind == Kind::PublicKey && !payload.is_empty() {
            return None;
        }
        Some(Request {
            kind,
            path,
            key_type,
            payload,
        })
    }

    /// `m/44'/397'/0'/0'/1'`.
    pub fn path_string(&self) -> String {
        let levels: Vec<String> = self
            .path
            .iter()
            .map(|level| format!("{}'", level & !HARDENED))
            .collect();
        format!("m/{}", levels.join("/"))
    }

    /// What the signature covers: `sha256(borsh)` for a transaction; `sha256(prefix ‖ borsh)`
    /// for a NEP-413 message (`9d 01 00 80`) and a NEP-366 delegate action (`6e 01 00 40`);
    /// None for a public key request.
    pub fn digest(&self) -> Option<[u8; 32]> {
        use sha2::Digest;
        let mut hasher = sha2::Sha256::new();
        match self.kind {
            Kind::PublicKey => return None,
            Kind::Transaction => {}
            Kind::Nep413 => hasher.update([0x9d, 0x01, 0x00, 0x80]),
            Kind::Nep366 => hasher.update([0x6e, 0x01, 0x00, 0x40]),
        }
        hasher.update(&self.payload);
        Some(hasher.finalize().into())
    }
}

fn parse_path(text: &str) -> Option<[u32; PATH_LEVELS]> {
    let text = text.trim();
    let text = text.strip_prefix("m/").unwrap_or(text);
    let mut path = [0u32; PATH_LEVELS];
    let mut levels = text.split('/');
    for level in path.iter_mut() {
        let part = levels.next()?;
        let number = part.strip_suffix('\'').or_else(|| part.strip_suffix('h'))?;
        *level = number.parse::<u32>().ok().filter(|n| *n < HARDENED)? | HARDENED;
    }
    if levels.next().is_some() || !is_account_path(&path) {
        return None;
    }
    Some(path)
}

fn is_account_path(path: &[u32; PATH_LEVELS]) -> bool {
    path.iter().all(|level| level & HARDENED != 0)
        && path[0] == 44 | HARDENED
        && path[1] == 397 | HARDENED
}

/// The key types a NEAR Signer wallet can hold. A request says which it wants
/// ([`Request::key_type`]); an answer says which by the length of its result: 32 or 64 bytes for
/// ed25519, 1952 or 3309 for ML-DSA-65.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum KeyType {
    /// The classic key, what a Ledger holds at the same path.
    Ed25519,
    /// Post-quantum (FIPS 204, NEP-645), derived from the recovery phrase as NEP-649 says: the
    /// same paths as ed25519, in a tree of its own.
    MlDsa65,
}

impl KeyType {
    /// The tag in front of the key and the signature in borsh: 0 for ed25519, 2 for ML-DSA-65.
    pub const fn tag(self) -> u8 {
        match self {
            KeyType::Ed25519 => 0,
            KeyType::MlDsa65 => 2,
        }
    }

    /// None for a tag of another key type (1, secp256k1).
    pub const fn from_tag(tag: u8) -> Option<Self> {
        match tag {
            0 => Some(KeyType::Ed25519),
            2 => Some(KeyType::MlDsa65),
            _ => None,
        }
    }

    /// The prefix of the key's text form: `ed25519` or `ml-dsa-65`.
    pub const fn name(self) -> &'static str {
        match self {
            KeyType::Ed25519 => "ed25519",
            KeyType::MlDsa65 => "ml-dsa-65",
        }
    }

    /// The type [`KeyType::name`] names: `ed25519` or `ml-dsa-65`, in any case.
    pub fn from_name(name: &str) -> Option<Self> {
        [KeyType::Ed25519, KeyType::MlDsa65]
            .into_iter()
            .find(|key_type| key_type.name().eq_ignore_ascii_case(name.trim()))
    }

    pub const fn public_key_length(self) -> usize {
        match self {
            KeyType::Ed25519 => ED25519_PUBLIC_KEY_LENGTH,
            KeyType::MlDsa65 => ML_DSA_65_PUBLIC_KEY_LENGTH,
        }
    }

    pub const fn signature_length(self) -> usize {
        match self {
            KeyType::Ed25519 => ED25519_SIGNATURE_LENGTH,
            KeyType::MlDsa65 => ML_DSA_65_SIGNATURE_LENGTH,
        }
    }

    /// The type of a public key of `length` bytes, if any has it.
    pub const fn from_public_key_length(length: usize) -> Option<Self> {
        match length {
            ED25519_PUBLIC_KEY_LENGTH => Some(KeyType::Ed25519),
            ML_DSA_65_PUBLIC_KEY_LENGTH => Some(KeyType::MlDsa65),
            _ => None,
        }
    }

    /// The type of a signature of `length` bytes, if any has it.
    pub const fn from_signature_length(length: usize) -> Option<Self> {
        match length {
            ED25519_SIGNATURE_LENGTH => Some(KeyType::Ed25519),
            ML_DSA_65_SIGNATURE_LENGTH => Some(KeyType::MlDsa65),
            _ => None,
        }
    }
}

/// What a successful answer holds, told by its length.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ResultKind {
    PublicKey(KeyType),
    Signature(KeyType),
}

/// The phone's answer: one QR code (and typed text) in Crockford base32, or, when it is too long
/// for one code (every ML-DSA-65 answer), a loop of [`RESPONSE_FRAME_PREFIX`] frames carrying
/// [`Response::bytes`], which a [`Receiver::with_prefix`] collects and [`Response::from_bytes`]
/// reads. The typed text stays valid at any length.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Response {
    pub session_id: u32,
    /// `0x9000` for success; the Bluetooth status words otherwise.
    pub status: u16,
    /// A signature (64 bytes ed25519, 3309 ML-DSA-65) or a public key (32 bytes ed25519, 1952
    /// ML-DSA-65); empty on an error. [`Response::result_kind`] tells them apart.
    pub result: Vec<u8>,
}

impl Response {
    /// Reads typed or scanned text: forgiving about case, spaces and look-alike letters, strict
    /// about the checksum.
    pub fn parse(text: &str) -> Option<Self> {
        Self::from_bytes(&base32::decode(text.trim())?)
    }

    /// Reads the raw bytes (what the base32 text encodes, and what a multi-code answer's frames
    /// carry): type `02`, session id, status, result, CRC-32.
    pub fn from_bytes(bytes: &[u8]) -> Option<Self> {
        if bytes.len() < 11 || bytes[0] != RESPONSE_TYPE {
            return None;
        }
        let body = bytes.len() - 4;
        if crc32(&bytes[..body]) != read_u32(bytes, body) {
            return None;
        }
        Some(Response {
            session_id: read_u32(bytes, 1),
            status: u16::from(bytes[5]) << 8 | u16::from(bytes[6]),
            result: bytes[7..body].to_vec(),
        })
    }

    /// The raw bytes, checksum included.
    pub fn bytes(&self) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(11 + self.result.len());
        bytes.push(RESPONSE_TYPE);
        push_u32(&mut bytes, self.session_id);
        bytes.extend_from_slice(&self.status.to_be_bytes());
        bytes.extend_from_slice(&self.result);
        let crc = crc32(&bytes);
        push_u32(&mut bytes, crc);
        bytes
    }

    pub fn text(&self) -> String {
        base32::encode(&self.bytes())
    }

    /// The frames of a multi-code answer, as the phone shows them: [`RESPONSE_FRAME_PREFIX`],
    /// the request's session id, [`RESPONSE_FRAGMENT_SIZE`] bytes each. For tests and other
    /// senders; a computer collects them with `Receiver::with_prefix(RESPONSE_FRAME_PREFIX)`.
    pub fn sender(&self) -> Result<Sender, Error> {
        Sender::with_prefix(
            self.bytes(),
            self.session_id,
            RESPONSE_FRAGMENT_SIZE,
            RESPONSE_FRAME_PREFIX,
        )
    }

    /// The text in groups of five, for reading out or typing.
    pub fn grouped(&self) -> String {
        let text = self.text();
        text.as_bytes()
            .chunks(5)
            .map(|group| String::from_utf8_lossy(group).into_owned())
            .collect::<Vec<_>>()
            .join(" ")
    }

    pub fn status_message(&self) -> &'static str {
        status_message(self.status)
    }

    /// What the result is, by its length, when the status is `9000`; None for an error or a
    /// length no key or signature has.
    pub fn result_kind(&self) -> Option<ResultKind> {
        if self.status != 0x9000 {
            return None;
        }
        KeyType::from_public_key_length(self.result.len())
            .map(ResultKind::PublicKey)
            .or_else(|| {
                KeyType::from_signature_length(self.result.len()).map(ResultKind::Signature)
            })
    }

    /// The type of the key the result belongs to, when the status is `9000` and the result is a
    /// public key or a signature.
    pub fn key_type(&self) -> Option<KeyType> {
        match self.result_kind()? {
            ResultKind::PublicKey(key_type) | ResultKind::Signature(key_type) => Some(key_type),
        }
    }

    /// The public key of either type (32 or 1952 bytes), when the status is `9000` and the
    /// result is one.
    pub fn public_key_bytes(&self) -> Option<&[u8]> {
        match self.result_kind()? {
            ResultKind::PublicKey(_) => Some(&self.result),
            ResultKind::Signature(_) => None,
        }
    }

    /// The signature of either type (64 or 3309 bytes), when the status is `9000` and the
    /// result is one.
    pub fn signature_bytes(&self) -> Option<&[u8]> {
        match self.result_kind()? {
            ResultKind::Signature(_) => Some(&self.result),
            ResultKind::PublicKey(_) => None,
        }
    }

    /// The ed25519 signature, when the status is `9000` and the result is one.
    pub fn signature(&self) -> Option<[u8; 64]> {
        (self.status == 0x9000)
            .then(|| self.result.as_slice().try_into().ok())
            .flatten()
    }

    /// The ed25519 public key, when the status is `9000` and the result is one.
    pub fn public_key(&self) -> Option<[u8; 32]> {
        (self.status == 0x9000)
            .then(|| self.result.as_slice().try_into().ok())
            .flatten()
    }
}

/// Whether `signature` is `public_key`'s Ed25519 signature of `digest`.
pub fn verify(public_key: &[u8; 32], digest: &[u8; 32], signature: &[u8; 64]) -> bool {
    use ed25519_dalek::Verifier;
    ed25519_dalek::VerifyingKey::from_bytes(public_key)
        .map(|key| {
            key.verify(digest, &ed25519_dalek::Signature::from_bytes(signature))
                .is_ok()
        })
        .unwrap_or(false)
}

/// Whether `signature` is `public_key`'s ML-DSA-65 signature of `digest`: pure ML-DSA (FIPS
/// 204) with an empty context, which is how NEAR signs the 32-byte transaction hash.
pub fn verify_ml_dsa_65(
    public_key: &[u8; ML_DSA_65_PUBLIC_KEY_LENGTH],
    digest: &[u8; 32],
    signature: &[u8; ML_DSA_65_SIGNATURE_LENGTH],
) -> bool {
    let Ok(encoded) =
        ml_dsa::EncodedVerifyingKey::<ml_dsa::MlDsa65>::try_from(public_key.as_slice())
    else {
        return false;
    };
    let key = ml_dsa::VerifyingKey::<ml_dsa::MlDsa65>::decode(&encoded);
    // A malformed signature (a hint that doesn't decode, a vector out of range) fails here.
    let Ok(signature) = ml_dsa::Signature::<ml_dsa::MlDsa65>::try_from(signature.as_slice()) else {
        return false;
    };
    key.verify_with_context(digest, &[], &signature)
}

/// Verification by length: ed25519 for a 32-byte key and a 64-byte signature, ML-DSA-65 for
/// 1952 and 3309 bytes; false when the lengths don't belong to one key type.
pub fn verify_signature(public_key: &[u8], digest: &[u8; 32], signature: &[u8]) -> bool {
    match (
        KeyType::from_public_key_length(public_key.len()),
        KeyType::from_signature_length(signature.len()),
    ) {
        (Some(KeyType::Ed25519), Some(KeyType::Ed25519)) => verify(
            &public_key.try_into().expect("32 bytes"),
            digest,
            &signature.try_into().expect("64 bytes"),
        ),
        (Some(KeyType::MlDsa65), Some(KeyType::MlDsa65)) => verify_ml_dsa_65(
            public_key.try_into().expect("1952 bytes"),
            digest,
            signature.try_into().expect("3309 bytes"),
        ),
        _ => false,
    }
}

/// SHA3-256 (FIPS 202): what NEAR hashes ML-DSA-65 keys and universal account state inits
/// with. Not Keccak-256.
pub fn sha3_256(bytes: &[u8]) -> [u8; 32] {
    use sha3::Digest;
    sha3::Sha3_256::digest(bytes).into()
}

/// The handle the chain stores for an ML-DSA-65 key (`ml-dsa-65-hash:` in access key lists,
/// tag 3 in a state init): SHA3-256 of [`ML_DSA_65_HANDLE_DOMAIN`] and the raw key.
pub fn ml_dsa_65_handle(public_key: &[u8; ML_DSA_65_PUBLIC_KEY_LENGTH]) -> [u8; 32] {
    let mut bytes = Vec::with_capacity(ML_DSA_65_HANDLE_DOMAIN.len() + public_key.len());
    bytes.extend_from_slice(ML_DSA_65_HANDLE_DOMAIN);
    bytes.extend_from_slice(public_key);
    sha3_256(&bytes)
}

/// The borsh `UniversalStateInit::V1` with no code, no data and one access key, an ML-DSA-65
/// handle (NEP-655): 43 bytes, `00 00 00000000 01000000 03` and the handle. What a NEAR Signer
/// ML-DSA-65 key's account is derived from, and what its bootstrap transaction carries.
pub fn key_only_state_init(handle: &[u8; 32]) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(43);
    bytes.push(0); // V1
    bytes.push(0); // code: None
    bytes.extend_from_slice(&0u32.to_le_bytes()); // data: empty
    bytes.extend_from_slice(&1u32.to_le_bytes()); // access keys: one
    bytes.push(3); // PublicKeyHandle::MlDsa65
    bytes.extend_from_slice(handle);
    bytes
}

/// The universal account id of a state init: `0u` and the Crockford base32 (lowercase, 52
/// symbols, no checksum) of its SHA3-256. 54 characters.
pub fn universal_account_id(state_init: &[u8]) -> String {
    format!(
        "0u{}",
        base32::encode(&sha3_256(state_init)).to_ascii_lowercase()
    )
}

/// Whether `text` has the shape of a universal account id: `0u`, then 52 lowercase Crockford
/// symbols of which the last holds a single bit (`0` or `g`). Not whether the account exists.
pub fn is_universal_account_id(text: &str) -> bool {
    let Some(body) = text.strip_prefix("0u") else {
        return false;
    };
    body.len() == 52
        && body
            .bytes()
            .all(|c| matches!(c, b'0'..=b'9' | b'a'..=b'h' | b'j' | b'k' | b'm' | b'n' | b'p'..=b't' | b'v'..=b'z'))
        && matches!(body.as_bytes()[51], b'0' | b'g')
}

/// The key's text form by its length: `ed25519:` or `ml-dsa-65:` and the base58 of the bytes.
/// None for a length no key has.
pub fn public_key_text(public_key: &[u8]) -> Option<String> {
    let key_type = KeyType::from_public_key_length(public_key.len())?;
    Some(format!(
        "{}:{}",
        key_type.name(),
        base58::encode(public_key)
    ))
}

/// The account a key controls by itself: the implicit account (the key in hex) for an ed25519
/// key, the universal account of a key-only state init for an ML-DSA-65 key. None for a length
/// no key has.
pub fn account_id(public_key: &[u8]) -> Option<String> {
    match KeyType::from_public_key_length(public_key.len())? {
        KeyType::Ed25519 => Some(public_key.iter().map(|b| format!("{b:02x}")).collect()),
        KeyType::MlDsa65 => {
            let handle = ml_dsa_65_handle(public_key.try_into().expect("1952 bytes"));
            Some(universal_account_id(&key_only_state_init(&handle)))
        }
    }
}

/// Showing the codes in a terminal and reading the answer.
pub mod terminal {
    use super::{Error, Request, Response};
    use std::io::{BufRead, IsTerminal, Write};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    use std::time::{Duration, Instant};

    const QUIET_ZONE: i64 = 2;

    /// The code for `text` as lines of half-block characters, two module rows per line, with a
    /// quiet zone. Terminals are usually light text on a dark background, so by default the
    /// light modules are the drawn blocks, which gives a normal dark-on-light code; `invert` is
    /// for dark text on a light background.
    pub fn render(text: &str, invert: bool) -> Vec<String> {
        let Some(code) = alphanumeric_code(text).or_else(|| {
            qrcode::QrCode::with_error_correction_level(text.as_bytes(), qrcode::EcLevel::L).ok()
        }) else {
            return vec!["(the text is too long for one QR code)".to_string()];
        };
        let size = code.width() as i64;
        let dark = |x: i64, y: i64| {
            x >= 0
                && y >= 0
                && x < size
                && y < size
                && code[(x as usize, y as usize)] == qrcode::Color::Dark
        };
        let light = |x: i64, y: i64| dark(x, y) == invert;
        let mut lines = Vec::new();
        let mut y = -QUIET_ZONE;
        while y < size + QUIET_ZONE {
            let mut line = String::with_capacity((size + 2 * QUIET_ZONE) as usize * 3);
            for x in -QUIET_ZONE..size + QUIET_ZONE {
                line.push(match (light(x, y), light(x, y + 1)) {
                    (true, true) => '█',
                    (true, false) => '▀',
                    (false, true) => '▄',
                    (false, false) => ' ',
                });
            }
            lines.push(line);
            y += 2;
        }
        lines
    }

    /// The largest of 220, 160, 120, 80 and 50 bytes whose code fits a terminal of `rows` lines
    /// with four to spare, so the whole code is on screen.
    pub fn fitting_fragment_size(rows: usize) -> usize {
        // The biggest code that leaves 7 lines under it: status, caption, instructions, hint,
        // a blank line, the prompt and its help line. Terminal height is what limits the speed.
        for size in [
            1200usize, 1000, 800, 650, 500, 400, 300, 220, 160, 120, 80, 50,
        ] {
            if code_lines(size) + 7 <= rows {
                return size;
            }
        }
        50
    }

    /// The smallest code holding `text` as one alphanumeric segment (5.5 bits a character; frame
    /// and response texts fit that alphabet). One fixed segment, rather than the crate's
    /// segment optimizer, keeps every frame of a transfer at the same version: the block on
    /// screen never changes height between frames, which would leave lines of an earlier frame
    /// under it. `None` for text outside the alphabet or too long for any version.
    fn alphanumeric_code(text: &str) -> Option<qrcode::QrCode> {
        let alphanumeric = text.bytes().all(|b| {
            matches!(b, b'0'..=b'9' | b'A'..=b'Z' | b' ' | b'$' | b'%' | b'*' | b'+' | b'-' | b'.' | b'/' | b':')
        });
        if !alphanumeric {
            return None;
        }
        (1..=40).find_map(|number| {
            let mut bits = qrcode::bits::Bits::new(qrcode::Version::Normal(number));
            bits.push_alphanumeric_data(text.as_bytes()).ok()?;
            bits.push_terminator(qrcode::EcLevel::L).ok()?;
            qrcode::QrCode::with_bits(bits, qrcode::EcLevel::L).ok()
        })
    }

    /// Lines a code of a frame with `fragment_size` bytes takes on screen.
    fn code_lines(fragment_size: usize) -> usize {
        render(&sample_frame(fragment_size), false).len()
    }

    /// Letters, not digits: a run of digits would be packed in numeric mode and size the code
    /// smaller than a real frame's base45 text.
    fn sample_frame(fragment_size: usize) -> String {
        format!(
            "{}{}",
            super::FRAME_PREFIX,
            "A".repeat(((19 + fragment_size) * 3).div_ceil(2))
        )
    }

    /// How many codes fit side by side in `columns`, up to three: the phone reads them all from
    /// one camera frame, so a wide terminal sends that many times faster.
    pub fn codes_side_by_side(columns: usize, code_width: usize) -> usize {
        ((columns + 2) / (code_width + 2)).clamp(1, 3)
    }

    /// Several codes side by side, two spaces apart.
    fn render_row(texts: &[String], invert: bool) -> Vec<String> {
        let codes: Vec<Vec<String>> = texts.iter().map(|text| render(text, invert)).collect();
        let height = codes.iter().map(Vec::len).max().unwrap_or(0);
        (0..height)
            .map(|row| {
                codes
                    .iter()
                    .map(|code| code.get(row).cloned().unwrap_or_default())
                    .collect::<Vec<_>>()
                    .join("  ")
            })
            .collect()
    }

    /// How the codes are shown.
    pub struct Options {
        /// Bytes per frame; None picks the largest that fits the terminal.
        pub fragment_size: Option<usize>,
        /// Frames per second (1–30); `NEAR_SIGNER_QR_FPS` in the environment overrides it.
        pub fps: u32,
        /// Dark text on a light terminal.
        pub invert: bool,
        /// None draws a random one.
        pub session_id: Option<u32>,
        /// A line under the codes saying what is being asked ("Signing the transaction…").
        pub caption: Option<String>,
        /// Codes shown side by side per frame (each a frame of its own); None fits the width.
        pub codes_per_frame: Option<usize>,
        /// Send the payload compressed when that saves space (see `Request::message_for_transfer`).
        pub compress: bool,
    }

    impl Default for Options {
        fn default() -> Self {
            Options {
                fragment_size: None,
                fps: 20,
                invert: false,
                session_id: None,
                caption: None,
                codes_per_frame: None,
                compress: true,
            }
        }
    }

    /// `NEAR_SIGNER_QR_SESSION_ID` (8 hex digits) pins the session id, so a test can prepare the
    /// answer with `near-signer-sim optical` before the codes are shown. Unset in normal use.
    fn session_id_from_env() -> Option<u32> {
        let value = std::env::var("NEAR_SIGNER_QR_SESSION_ID").ok()?;
        u32::from_str_radix(value.trim(), 16).ok()
    }

    /// `NEAR_SIGNER_QR_FPS` (1–30) overrides the frame rate, for a terminal or a phone that can't
    /// keep up with the default, or to try a faster one.
    fn fps_from_env() -> Option<u32> {
        std::env::var("NEAR_SIGNER_QR_FPS")
            .ok()?
            .trim()
            .parse()
            .ok()
    }

    /// A session id nobody can predict well enough to answer a request they didn't see.
    pub fn random_session_id() -> u32 {
        let mut buffer = [0u8; 4];
        if std::fs::File::open("/dev/urandom")
            .and_then(|mut file| std::io::Read::read_exact(&mut file, &mut buffer))
            .is_ok()
        {
            return u32::from_be_bytes(buffer);
        }
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let mixed = (now as u64) ^ (u64::from(std::process::id()) << 32) ^ 0x9E37_79B9_7F4A_7C15;
        (mixed ^ (mixed >> 29)).wrapping_mul(0xBF58_476D_1CE4_E5B9) as u32
    }

    /// (rows, columns) of the terminal on stdout: the window size from the kernel, else
    /// `tput`, else `LINES`/`COLUMNS`, else a small default.
    pub fn terminal_size() -> (usize, usize) {
        #[cfg(unix)]
        {
            let mut size = libc::winsize {
                ws_row: 0,
                ws_col: 0,
                ws_xpixel: 0,
                ws_ypixel: 0,
            };
            // SAFETY: TIOCGWINSZ writes a winsize struct, and that is what is passed.
            let ok = unsafe { libc::ioctl(libc::STDOUT_FILENO, libc::TIOCGWINSZ, &mut size) } == 0;
            if ok && size.ws_row > 0 && size.ws_col > 0 {
                return (usize::from(size.ws_row), usize::from(size.ws_col));
            }
        }
        let tput = |what: &str| -> Option<usize> {
            let output = std::process::Command::new("tput").arg(what).output().ok()?;
            String::from_utf8_lossy(&output.stdout)
                .trim()
                .parse()
                .ok()
                .filter(|&n| n > 0)
        };
        let env = |name: &str| -> Option<usize> { std::env::var(name).ok()?.parse().ok() };
        (
            tput("lines").or_else(|| env("LINES")).unwrap_or(40),
            tput("cols").or_else(|| env("COLUMNS")).unwrap_or(100),
        )
    }

    /// Shows the request's frames on standard output until the answer is typed on standard
    /// input, then returns it (with any status; the caller decides what a non-`9000` means).
    /// A line that isn't a response code, or answers another request, is reported and the
    /// waiting continues; the end of standard input cancels.
    /// How long a new window size must hold before the codes follow it: a drag resizes many
    /// times a second, and every change of height restarts the transfer on the phone.
    const RESIZE_SETTLE: Duration = Duration::from_millis(500);

    /// What a window makes of a transfer: how many codes at once, whether they loop, the lines
    /// under them, and the rows the whole block takes.
    struct Layout {
        per_frame: usize,
        animated: bool,
        below: Vec<String>,
        reserved: usize,
    }

    impl Layout {
        fn new(
            sender: &super::Sender,
            columns: usize,
            codes_per_frame: Option<usize>,
            invert: bool,
            note: Option<&str>,
            caption: Option<&str>,
        ) -> Layout {
            let first = render(&sender.frame(0), invert);
            let height = first.len();
            let code_width = first.first().map_or(0, |line| line.chars().count());
            // Never more codes than there are pieces: a request that fits one code is one code.
            let count = sender.fragment_count();
            let per_frame = codes_per_frame
                .unwrap_or_else(|| codes_side_by_side(columns, code_width))
                .clamp(1, 3)
                .min(count);
            // Every piece on screen at once stands still; more pieces than fit go round in a loop.
            let animated = count > per_frame;
            let mut below = Vec::new();
            if count > 1 {
                let shown = match (animated, per_frame) {
                    (false, _) => String::new(),
                    (true, 1) => ", one at a time in a loop".to_string(),
                    (true, n) => format!(", {n} at a time in a loop"),
                };
                below.push(format!(
                    "{count} codes{shown}; keep the phone on them until it has all {count}."
                ));
            }
            below.extend(note.map(str::to_string));
            below.extend(caption.map(str::to_string));
            below.push(INSTRUCTIONS.to_string());
            // Small codes mean a slow transfer; say what helps while it is on screen.
            if animated && sender.fragment_size() < 500 {
                below.push(HINT.to_string());
            }
            // The block above the prompt: codes, the lines under them, a blank line.
            let reserved = height + below.len() + 2;
            Layout {
                per_frame,
                animated,
                below,
                reserved,
            }
        }
    }

    /// The codes on screen, animating from a background thread, until `stop`. They are redrawn
    /// at the top of the screen around a saved cursor position, with `\r\n` line ends, so the
    /// cursor stays where the caller left it and a prompt can run under them while they animate,
    /// also a raw-mode line editor (near-cli-rs prompts with inquire). They follow the window:
    /// a resize that has settled re-lays them out, and a change of height re-cuts the request
    /// into pieces of the new size (the phone starts over), after which the screen is cleared
    /// and the cursor parked on the bottom row for the prompt to redraw itself there. `run` is
    /// the plain version: start, prompt, read lines, `parse`, `stop`.
    pub struct Session {
        output: Arc<Mutex<()>>,
        stop: Arc<AtomicBool>,
        animation: Option<std::thread::JoinHandle<()>>,
        session_id: u32,
    }

    impl Session {
        /// Clears the terminal and starts showing the request. Fails when stdout isn't a terminal.
        pub fn start(request: &Request, options: &Options) -> Result<Session, Error> {
            let stdout = std::io::stdout();
            if !stdout.is_terminal() {
                return Err(Error::Io(std::io::Error::other(
                    "standard output is not a terminal, so the QR codes can't be shown",
                )));
            }
            let session_id = options
                .session_id
                .or_else(session_id_from_env)
                .unwrap_or_else(random_session_id);
            let message = if options.compress {
                request.message_for_transfer()
            } else {
                request.message()
            };
            // Said on screen while it is sent: the saving is why a deployment is bearable.
            let note = (message.len() < request.message().len()).then(|| {
                format!(
                    "{} bytes, sent as {} compressed",
                    with_spaces(request.payload.len()),
                    with_spaces(message.len())
                )
            });
            let (rows, columns) = terminal_size();
            let fixed_fragment_size = options.fragment_size;
            let fragment_size = fixed_fragment_size.unwrap_or_else(|| fitting_fragment_size(rows));
            // Built here so a bad size fails the call; the thread rebuilds it on a resize.
            let sender = super::Sender::new(message.clone(), session_id, fragment_size)?;
            let invert = options.invert;
            let codes_per_frame = options.codes_per_frame;
            let caption = options.caption.clone();
            let fps = fps_from_env().unwrap_or(options.fps).clamp(1, 30);
            let period = Duration::from_millis(u64::from(1000 / fps));
            let output = Arc::new(Mutex::new(()));
            let stop = Arc::new(AtomicBool::new(false));

            let layout = Layout::new(
                &sender,
                columns,
                codes_per_frame,
                invert,
                note.as_deref(),
                caption.as_deref(),
            );
            {
                let _guard = output.lock().expect("output lock");
                let mut out = stdout.lock();
                write!(out, "\x1b[2J\x1b[H{}", "\r\n".repeat(layout.reserved))?;
                out.flush()?;
            }

            let animation = {
                let output = Arc::clone(&output);
                let stop = Arc::clone(&stop);
                std::thread::spawn(move || {
                    let mut sender = sender;
                    let mut layout = layout;
                    let mut size = (rows, columns);
                    let mut pending: Option<((usize, usize), Instant)> = None;
                    let mut sequence: u32 = 0;
                    let mut next_frame = Instant::now();
                    let mut drawn = false;
                    while !stop.load(Ordering::Relaxed) {
                        // Follow the window once a new size has held for RESIZE_SETTLE.
                        let now = terminal_size();
                        if now == size {
                            pending = None;
                        } else {
                            match pending {
                                Some((seen, since)) if seen == now => {
                                    if since.elapsed() >= RESIZE_SETTLE {
                                        size = now;
                                        pending = None;
                                        let wanted = fixed_fragment_size
                                            .unwrap_or_else(|| fitting_fragment_size(size.0));
                                        if wanted.min(sender.message_len())
                                            != sender.fragment_size()
                                        {
                                            if let Ok(resized) = super::Sender::new(
                                                message.clone(),
                                                session_id,
                                                wanted,
                                            ) {
                                                sender = resized;
                                                sequence = 0;
                                            }
                                        }
                                        layout = Layout::new(
                                            &sender,
                                            size.1,
                                            codes_per_frame,
                                            invert,
                                            note.as_deref(),
                                            caption.as_deref(),
                                        );
                                        drawn = false;
                                        // A clean screen; the prompt's owner redraws it from
                                        // the bottom row on the next key.
                                        let _guard = output.lock().expect("output lock");
                                        let mut out = std::io::stdout().lock();
                                        let _ = write!(out, "\x1b[2J\x1b[{};1H", size.0);
                                        let _ = out.flush();
                                    }
                                }
                                _ => pending = Some((now, Instant::now())),
                            }
                        }
                        if drawn && !layout.animated {
                            std::thread::sleep(period);
                            continue;
                        }
                        drawn = true;
                        let texts: Vec<String> = (0..layout.per_frame as u32)
                            .map(|offset| sender.frame(sequence.wrapping_add(offset)))
                            .collect();
                        let mut lines = render_row(&texts, invert);
                        lines.extend(layout.below.iter().cloned());
                        {
                            // One frame per write, inside synchronized output (DEC mode 2026): a
                            // frame is tens of kilobytes of block characters, and a terminal that
                            // painted part of it would flicker; terminals without the mode ignore
                            // it. Cursor saved and restored, so a line editor running under the
                            // codes keeps its place. `\r\n`, because raw mode (inquire) does not
                            // turn `\n` into a carriage return.
                            let _guard = output.lock().expect("output lock");
                            let mut out = std::io::stdout().lock();
                            let _ = write!(
                                out,
                                "\x1b[?2026h\x1b[s\x1b[H{}\x1b[K\r\n\x1b[u\x1b[?2026l",
                                lines.join("\x1b[K\r\n")
                            );
                            let _ = out.flush();
                        }
                        sequence = sequence.wrapping_add(layout.per_frame as u32);
                        next_frame += period;
                        if let Some(wait) = next_frame.checked_duration_since(Instant::now()) {
                            std::thread::sleep(wait);
                        }
                    }
                })
            };
            Ok(Session {
                output,
                stop,
                animation: Some(animation),
                session_id,
            })
        }

        pub fn session_id(&self) -> u32 {
            self.session_id
        }

        /// Waits for a line on stdin and returns it trimmed (empty for Enter alone). The end of
        /// the input is `Cancelled`.
        pub fn wait_for_enter(&self) -> Result<String, Error> {
            let mut line = String::new();
            if std::io::stdin().lock().read_line(&mut line)? == 0 {
                return Err(Error::Cancelled);
            }
            Ok(line.trim().to_string())
        }

        /// Typed text as the answer to this session's request.
        pub fn parse(&self, text: &str) -> Result<Response, Error> {
            parse_for(self.session_id, text)
        }

        /// Stops the codes and clears the screen, leaving the terminal quiet for a prompt.
        pub fn stop(&mut self) {
            self.stop.store(true, Ordering::Relaxed);
            if let Some(animation) = self.animation.take() {
                let _ = animation.join();
                let _guard = self.output.lock().expect("output lock");
                let mut out = std::io::stdout().lock();
                let _ = write!(out, "\x1b[2J\x1b[H");
                let _ = out.flush();
            }
        }

        fn say(&self, text: &str) -> Result<(), Error> {
            let _guard = self.output.lock().expect("output lock");
            let mut out = std::io::stdout().lock();
            write!(out, "{text}")?;
            out.flush()?;
            Ok(())
        }
    }

    impl Drop for Session {
        fn drop(&mut self) {
            self.stop();
        }
    }

    fn parse_for(session_id: u32, text: &str) -> Result<Response, Error> {
        match Response::parse(text) {
            None => Err(Error::NotAResponse),
            Some(response) if response.session_id != session_id => Err(Error::OtherSession {
                expected: session_id,
                got: response.session_id,
            }),
            Some(response) => Ok(response),
        }
    }

    const INSTRUCTIONS: &str = "Phone: open NEAR Signer, tap \"Scan Code\", point it here. \
                                Type or paste its answer below.";
    const HINT: &str =
        "A taller window or a smaller font (⌘-) gives bigger codes and a faster transfer.";

    /// 299834 as "299 834".
    pub fn with_spaces(n: usize) -> String {
        let digits = n.to_string();
        let mut out = String::with_capacity(digits.len() + digits.len() / 3);
        for (i, c) in digits.chars().enumerate() {
            if i > 0 && (digits.len() - i).is_multiple_of(3) {
                out.push(' ');
            }
            out.push(c);
        }
        out
    }

    /// Shows the request until the answer is typed under the codes, and returns it (any status).
    pub fn run(request: &Request, options: &Options) -> Result<Response, Error> {
        let mut session = Session::start(request, options)?;
        session.say("Code from the phone: ")?;
        loop {
            let line = session.wait_for_enter()?;
            if line.is_empty() {
                session.say("Code from the phone: ")?;
                continue;
            }
            match session.parse(&line) {
                Ok(response) => {
                    session.stop();
                    return Ok(response);
                }
                Err(problem) => {
                    session.say(&format!("{problem}. Try again.\r\nCode from the phone: "))?
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base45_matches_rfc_9285() {
        assert_eq!(base45::encode(b"AB"), "BB8");
        assert_eq!(base45::encode(b"Hello!!"), "%69 VD92EX0");
        assert_eq!(base45::encode(b"base-45"), "UJCLQE7W581");
        assert_eq!(base45::decode("QED8WEX0").unwrap(), b"ietf!");
        assert_eq!(base45::decode("%69 VD92EX0").unwrap(), b"Hello!!");
        assert_eq!(base45::decode("FGW").unwrap(), [0xFF, 0xFF]);
        assert!(base45::decode("GGW").is_none(), "a triplet above 65 535");
        assert!(base45::decode(":::").is_none());
        assert!(base45::decode("A").is_none(), "3n + 1 characters");
        assert!(
            base45::decode("ab").is_none(),
            "lower case is outside the alphabet"
        );
        for len in 0..40 {
            let bytes: Vec<u8> = (0..len).map(|i| (i * 37 + 11) as u8).collect();
            assert_eq!(base45::decode(&base45::encode(&bytes)).unwrap(), bytes);
        }
    }

    #[test]
    fn crc32_matches_zlib() {
        assert_eq!(crc32(b"123456789"), 0xCBF4_3926);
        assert_eq!(crc32(b"hello"), 0x3610_A686);
        assert_eq!(crc32(b""), 0);
    }

    #[test]
    fn crockford_base32() {
        assert_eq!(base32::encode(b"foobar"), "CSQPYRK1E8");
        assert_eq!(base32::decode("CSQPYRK1E8").unwrap(), b"foobar");
        assert_eq!(base32::decode("csqpy rk1e8").unwrap(), b"foobar");
        assert_eq!(
            base32::decode("CSQPY-RKlE8").unwrap(),
            b"foobar",
            "L reads as 1"
        );
        assert_eq!(
            base32::decode("CSQPYRKIE8").unwrap(),
            b"foobar",
            "I reads as 1"
        );
        assert_eq!(
            base32::decode(&base32::encode(&[0, 0x0F])).unwrap(),
            [0, 0x0F]
        );
        assert_eq!(base32::decode("O0").unwrap(), [0], "O reads as 0");
        assert!(
            base32::decode("CSQPYRK1E9").is_none(),
            "padding bits must be zero"
        );
        assert!(base32::decode("U").is_none(), "U is not in the alphabet");
        for len in 0..40 {
            let bytes: Vec<u8> = (0..len).map(|i| (i * 53 + 7) as u8).collect();
            assert_eq!(base32::decode(&base32::encode(&bytes)).unwrap(), bytes);
        }
    }

    #[test]
    fn base58_and_base64() {
        let key = base58::decode("EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz").unwrap();
        assert_eq!(key.len(), 32);
        assert_eq!(
            base58::encode(&key),
            "EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz"
        );
        assert_eq!(base58::encode(&[0, 0, 1]), "112");
        assert_eq!(base58::decode("112").unwrap(), [0, 0, 1]);
        assert!(base58::decode("0").is_none());
        assert_eq!(base64::encode(b"hello"), "aGVsbG8=");
        assert_eq!(base64::encode(b""), "");
        assert_eq!(base64::decode("aGVsbG8=").unwrap(), b"hello");
        assert_eq!(base64::decode("aGVsbG8").unwrap(), b"hello");
        assert!(base64::decode("a").is_none());
        for len in 0..30 {
            let bytes: Vec<u8> = (0..len).map(|i| (i * 91 + 3) as u8).collect();
            assert_eq!(base64::decode(&base64::encode(&bytes)).unwrap(), bytes);
        }
    }

    #[test]
    fn fountain_indexes_match_the_other_implementations() {
        assert_eq!(fountain_indexes(0x12345678, 10, 7), [1, 2]);
        assert_eq!(fountain_indexes(1, 1000, 300), [130, 181, 258]);
        assert_eq!(
            fountain_indexes(5, 3, 7),
            [3],
            "below K, the fragment itself"
        );
        assert_eq!(
            fountain_indexes(5, 17, 7),
            [3],
            "even blocks repeat the fragments"
        );
        assert_eq!(fountain_indexes(7, 538, 4), [2]);
        assert!(fountain_indexes(5, 10, 7).len() > 1, "odd blocks mix");
        let expected: [&[usize]; 12] = [
            &[0, 6],
            &[1, 7, 14],
            &[6, 16, 7],
            &[16, 11],
            &[
                16, 5, 4, 7, 13, 18, 11, 17, 1, 9, 0, 2, 6, 3, 12, 8, 19, 15, 14, 10,
            ],
            &[5, 19, 17],
            &[0, 17],
            &[4, 14],
            &[5, 7, 9],
            &[10, 12],
            &[9, 1, 2],
            &[12, 0],
        ];
        for (offset, indexes) in expected.iter().enumerate() {
            assert_eq!(
                fountain_indexes(0xDEAD_BEEF, 20 + offset as u32, 20),
                *indexes,
                "sequence {}",
                20 + offset
            );
        }
        for sequence in 0..2000u32 {
            let indexes = fountain_indexes(7, sequence, 13);
            assert!(!indexes.is_empty() && indexes.len() <= 13);
            let distinct: HashSet<usize> = indexes.iter().copied().collect();
            assert_eq!(distinct.len(), indexes.len(), "no fragment twice");
            assert!(indexes.iter().all(|&i| i < 13));
        }
    }

    #[test]
    fn frame_texts_match_the_other_implementations() {
        let sender = Sender::new(b"hello".to_vec(), 0x0102_0304, 4).unwrap();
        assert_eq!(sender.fragment_count(), 2);
        assert_eq!(sender.frame(0), "NS1:W50KB0YM0000KS0/N0W42E.G000E20: CI2");
        assert_eq!(sender.frame(1), "NS1:W50KB0YM0000KS0/N0W42E.G00078000000");
        let frame = Frame::parse(&sender.frame(0), FRAME_PREFIX).unwrap();
        assert_eq!(
            (
                frame.session_id,
                frame.length,
                frame.fragment_size,
                frame.crc,
                frame.sequence
            ),
            (0x0102_0304, 5, 4, 0x3610_A686, 0)
        );
        assert_eq!(frame.data, b"hell");
        assert!(
            Frame::parse("NS1:W50KB0YM0000KS0/N0W42E.G000E20: CI", FRAME_PREFIX).is_none(),
            "a byte missing"
        );
        assert!(Frame::parse("ns1:W50KB0YM0000KS0/N0W42E.G000E20: CI2", FRAME_PREFIX).is_none());
        assert!(
            Frame::parse("NSR1:W50KB0YM0000KS0/N0W42E.G000E20: CI2", FRAME_PREFIX).is_none(),
            "an answer frame is not a request frame"
        );
        assert!(Frame::parse("https://example.com", FRAME_PREFIX).is_none());
        assert!(Frame::parse("", FRAME_PREFIX).is_none());

        // A short message is one fragment of its own length.
        let short = Sender::new(vec![1, 2, 3], 9, 500).unwrap();
        assert_eq!((short.fragment_count(), short.fragment_size()), (1, 3));
        assert!(matches!(
            Sender::new(vec![], 1, 10),
            Err(Error::MessageTooLong(0))
        ));
        assert!(matches!(
            Sender::new(vec![0; MAX_MESSAGE_LENGTH + 1], 1, 10),
            Err(Error::MessageTooLong(_))
        ));
        assert!(matches!(
            Sender::new(vec![0; 10], 1, 0),
            Err(Error::FragmentSize(0))
        ));
        assert!(matches!(
            Sender::new(vec![0; 10], 1, 1201),
            Err(Error::FragmentSize(1201))
        ));
        assert!(matches!(
            Sender::new(vec![0; 70_000], 1, 1),
            Err(Error::TooManyFragments(70_000))
        ));
    }

    fn message(len: usize) -> Vec<u8> {
        (0..len)
            .map(|i| (i.wrapping_mul(2_654_435_761) >> 13) as u8)
            .collect()
    }

    /// Feeds every frame the filter keeps, from `start`, until the receiver completes.
    fn transfer(
        sender: &Sender,
        receiver: &mut Receiver,
        start: u32,
        keep: impl Fn(u32) -> bool,
    ) -> (Vec<u8>, u32) {
        let mut sequence = start;
        loop {
            if keep(sequence) {
                match receiver.receive(&sender.frame(sequence)) {
                    Outcome::Complete(message) => return (message, sequence),
                    Outcome::Invalid(reason) => panic!("invalid: {reason}"),
                    _ => {}
                }
            }
            sequence += 1;
            assert!(sequence < start + 100_000, "did not complete");
        }
    }

    #[test]
    fn frames_in_order() {
        let bytes = message(1234);
        let sender = Sender::new(bytes.clone(), 42, 100).unwrap();
        let mut receiver = Receiver::new();
        for sequence in 0..12 {
            match receiver.receive(&sender.frame(sequence)) {
                Outcome::Progress(progress) => assert_eq!(
                    (progress.known, progress.total, progress.length),
                    (sequence as usize + 1, 13, 1234)
                ),
                other => panic!("{other:?}"),
            }
        }
        assert_eq!(
            receiver.receive(&sender.frame(12)),
            Outcome::Complete(bytes)
        );
        assert_eq!(receiver.session_id(), Some(42));
        assert_eq!(
            receiver.receive(&sender.frame(13)),
            Outcome::Duplicate,
            "done: nothing more to learn"
        );
        assert_eq!(receiver.receive("hello"), Outcome::NotAFrame);
    }

    #[test]
    fn lossy_starting_mid_stream() {
        let bytes = message(5000);
        let sender = Sender::new(bytes.clone(), 0xC0FFEE, 120).unwrap();
        let mut receiver = Receiver::new();
        let mut state = 99u32;
        let mut kept = Vec::with_capacity(10_000);
        for _ in 0..10_000 {
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            kept.push(state % 10 >= 4);
        }
        let (received, last) = transfer(&sender, &mut receiver, 17, |s| kept[s as usize]);
        assert_eq!(received, bytes);
        assert!(
            last < 17 + 3 * sender.fragment_count() as u32,
            "fountain frames fill the gaps quickly"
        );
    }

    #[test]
    fn single_fragment_message() {
        let sender = Sender::new(b"k".to_vec(), 3, 100).unwrap();
        let mut receiver = Receiver::new();
        assert_eq!(
            receiver.receive(&sender.frame(5)),
            Outcome::Complete(b"k".to_vec()),
            "any frame of a K = 1 message is the message"
        );
    }

    #[test]
    fn large_message_with_losses() {
        let bytes = message(300 * 1024);
        let sender = Sender::new(bytes.clone(), 1, 500).unwrap();
        let mut receiver = Receiver::new();
        let (received, _) = transfer(&sender, &mut receiver, 0, |s| s % 5 != 2);
        assert_eq!(received, bytes);
    }

    /// A hostile screen declares 65 535 one-byte fragments and holds up codes that mix thousands
    /// of them: they are skipped before their fragments are chosen, and a frame of a few
    /// fragments is still kept.
    #[test]
    fn frames_mixing_thousands_of_fragments_are_skipped() {
        let count = 65_535;
        let sender = Sender::new(vec![0x5A; count], 77, 1).unwrap();
        let mut receiver = Receiver::new();
        let wide: Vec<u32> = (count as u32..)
            .filter(|&sequence| fountain_degree(77, sequence, count) > MAX_MIXED_DEGREE)
            .take(20)
            .collect();
        for &sequence in wide.iter().take(3) {
            assert_eq!(
                fountain_indexes(77, sequence, count).len(),
                fountain_degree(77, sequence, count)
            );
        }
        for &sequence in &wide {
            assert_eq!(
                receiver.receive(&sender.frame(sequence)),
                Outcome::Duplicate
            );
        }
        assert_eq!(receiver.held_indexes(), 0);
        let narrow = (count as u32..)
            .find(|&sequence| fountain_degree(77, sequence, count) == 3)
            .unwrap();
        receiver.receive(&sender.frame(narrow));
        assert_eq!(
            receiver.held_indexes(),
            3,
            "a frame of a few fragments is kept"
        );
    }

    /// Frames of up to 1024 fragments are kept while they fit: at most 16 unknown indexes per
    /// fragment in all, the oldest frames going first.
    #[test]
    fn mixed_frames_are_bounded_by_their_unknown_indexes() {
        let count = 4096;
        let budget = HELD_INDEXES_PER_FRAGMENT * count;
        let sender = Sender::new(vec![0x5A; count], 78, 1).unwrap();
        let mut receiver = Receiver::new();
        let mut fed = 0;
        // Odd blocks of K frames are the mixed ones; nothing is known, so nothing peels.
        let mixed = (1..40u32)
            .step_by(2)
            .flat_map(|block| block * count as u32..(block + 1) * count as u32);
        for sequence in mixed {
            let degree = fountain_degree(78, sequence, count);
            if !(100..=MAX_MIXED_DEGREE).contains(&degree) {
                continue;
            }
            receiver.receive(&sender.frame(sequence));
            fed += degree;
            assert!(receiver.held_indexes() <= budget, "sequence {sequence}");
            if fed > budget {
                break;
            }
        }
        assert!(fed > budget, "the frames fed exceed the budget");
        assert!(
            receiver.held_indexes() > budget - MAX_MIXED_DEGREE,
            "kept while they fit"
        );
    }

    #[test]
    fn checksum_mismatch_and_disagreeing_frames() {
        let sender = Sender::new(message(50), 8, 10).unwrap();
        let mut receiver = Receiver::new();
        // A frame whose data was altered in flight: the CRC catches it at the end.
        for sequence in 0..4 {
            receiver.receive(&sender.frame(sequence));
        }
        let mut last = Frame::parse(&sender.frame(4), FRAME_PREFIX).unwrap();
        last.data[0] ^= 1;
        assert!(
            matches!(receiver.receive(&last.text(FRAME_PREFIX)), Outcome::Invalid(reason) if reason.contains("checksum"))
        );
        assert!(receiver.progress().is_none(), "the receiver started over");
        // A frame of the same session with another length.
        receiver.receive(&sender.frame(0));
        let mut other = Frame::parse(&sender.frame(1), FRAME_PREFIX).unwrap();
        other.length = 49;
        assert!(
            matches!(receiver.receive(&other.text(FRAME_PREFIX)), Outcome::Invalid(reason) if reason.contains("disagree"))
        );
    }

    #[test]
    fn another_session_takes_over_after_three_frames() {
        let first = Sender::new(message(40), 1, 10).unwrap();
        let second = Sender::new(message(30), 2, 10).unwrap();
        let mut receiver = Receiver::new();
        receiver.receive(&first.frame(0));
        assert_eq!(receiver.receive(&second.frame(0)), Outcome::OtherSession);
        assert_eq!(receiver.receive(&second.frame(1)), Outcome::OtherSession);
        receiver.receive(&first.frame(1));
        assert_eq!(
            receiver.receive(&second.frame(0)),
            Outcome::OtherSession,
            "the count starts over after a frame of the current session"
        );
        assert_eq!(receiver.receive(&second.frame(1)), Outcome::OtherSession);
        assert!(
            matches!(receiver.receive(&second.frame(2)), Outcome::Progress(progress) if progress.session_id == 2 && progress.known == 1)
        );
        assert_eq!(receiver.session_id(), Some(2));
    }

    #[test]
    fn frames_of_a_transfer_render_to_the_same_height() {
        let message: Vec<u8> = (0..700u32).map(|i| (i * 7 % 251) as u8).collect();
        let sender = Sender::new(message, 0x1234_5678, 300).unwrap();
        let heights: HashSet<usize> = (0..24)
            .map(|s| terminal::render(&sender.frame(s), false).len())
            .collect();
        assert_eq!(heights.len(), 1, "heights {heights:?}");
    }

    #[test]
    fn compressed_requests() {
        let path = "m/44'/397'/0'/0'/1'";
        // Repetitive bytes, like contract code: compressed.
        let payload: Vec<u8> = (0..20_000u32).map(|i| (i % 37) as u8).collect();
        let request = Request::new(Kind::Transaction, path, payload.clone()).unwrap();
        let sent = request.message_for_transfer();
        assert_eq!(sent[0], 0x02 | 0x80);
        assert!(sent.len() < payload.len() / 4, "{} bytes sent", sent.len());
        assert_eq!(read_u32(&sent, 21) as usize, payload.len());
        assert_eq!(Request::parse(&sent).unwrap(), request);
        assert_eq!(Request::parse(&request.message()).unwrap(), request);
        assert_eq!(request.digest(), Request::parse(&sent).unwrap().digest());

        // Too small to bother, incompressible, or a public key: the plain message.
        let small = Request::new(Kind::Transaction, path, vec![7; 40]).unwrap();
        assert_eq!(small.message_for_transfer(), small.message());
        let mut state = 0x1234_5678u32;
        let noise: Vec<u8> = (0..2_000)
            .map(|_| {
                state ^= state << 13;
                state ^= state >> 17;
                state ^= state << 5;
                (state >> 24) as u8
            })
            .collect();
        let random = Request::new(Kind::Nep413, path, noise).unwrap();
        assert_eq!(random.message_for_transfer(), random.message());
        let key = Request::new(Kind::PublicKey, path, vec![]).unwrap();
        assert_eq!(key.message_for_transfer(), key.message());

        // The length field must match what inflates, and the stream must be whole.
        let mut wrong_length = sent.clone();
        wrong_length[24] = wrong_length[24].wrapping_add(1);
        assert!(Request::parse(&wrong_length).is_none());
        let mut zero = sent.clone();
        zero[21..25].copy_from_slice(&[0, 0, 0, 0]);
        assert!(Request::parse(&zero).is_none());
        let mut huge = sent.clone();
        huge[21..25].copy_from_slice(&(MAX_PAYLOAD_LENGTH as u32 + 1).to_be_bytes());
        assert!(Request::parse(&huge).is_none());
        let truncated = &sent[..sent.len() - 3];
        assert!(Request::parse(truncated).is_none());
        let mut key_flagged = key.message();
        key_flagged[0] |= 0x80;
        key_flagged.extend_from_slice(&[0, 0, 0, 1, 0x4b, 0x04, 0x00]);
        assert!(Request::parse(&key_flagged).is_none());

        // Raw DEFLATE as zlib (Python, wbits -15) and flate2 produce it.
        let hello = b"hello hello hello hello hello!";
        let from_zlib = [
            0xcb, 0x48, 0xcd, 0xc9, 0xc9, 0x57, 0xc8, 0xc0, 0x4e, 0x2a, 0x02, 0x00,
        ];
        assert_eq!(inflate_exact(&from_zlib, hello.len()).unwrap(), hello);
        assert_eq!(inflate_exact(&deflate(hello), hello.len()).unwrap(), hello);
        assert!(inflate_exact(&from_zlib, hello.len() - 1).is_none());
        assert!(inflate_exact(&from_zlib, hello.len() + 1).is_none());
    }

    #[test]
    fn request_message() {
        let request =
            Request::new(Kind::Transaction, "m/44'/397'/0'/0'/1'", vec![1, 2, 3]).unwrap();
        assert_eq!(
            request.path,
            [
                44 | HARDENED,
                397 | HARDENED,
                HARDENED,
                HARDENED,
                1 | HARDENED
            ]
        );
        assert_eq!(request.path_string(), "m/44'/397'/0'/0'/1'");
        let message = request.message();
        assert_eq!(message.len(), 24);
        assert_eq!(message[0], 0x02);
        assert_eq!(&message[1..5], &[0x80, 0, 0, 44]);
        assert_eq!(Request::parse(&message).unwrap(), request);
        assert_eq!(
            Request::new(Kind::PublicKey, "44'/397'/0'/0'/1'", vec![])
                .unwrap()
                .path,
            request.path
        );
        assert!(
            Request::new(Kind::PublicKey, "44'/397'/0'/0'", vec![]).is_err(),
            "four levels"
        );
        assert!(
            Request::new(Kind::PublicKey, "44'/397'/0'/0'/1", vec![]).is_err(),
            "unhardened"
        );
        assert!(
            Request::new(Kind::PublicKey, "44'/60'/0'/0'/1'", vec![]).is_err(),
            "another coin"
        );
        assert!(
            Request::new(Kind::PublicKey, "44'/397'/0'/0'/1'/2'", vec![]).is_err(),
            "six levels"
        );
        assert!(Request::parse(&message[..20]).is_none(), "too short");
        let mut unknown = message.clone();
        unknown[0] = 0x05;
        assert!(Request::parse(&unknown).is_none());
        let mut bad_path = message.clone();
        bad_path[4] = 60;
        assert!(Request::parse(&bad_path).is_none());
        let mut key_with_payload = message.clone();
        key_with_payload[0] = 0x04;
        assert!(Request::parse(&key_with_payload).is_none());
        assert!(Request::parse(&key_with_payload[..21]).is_some());
        assert_eq!(
            Request::parse(&key_with_payload[..21]).unwrap().kind,
            Kind::PublicKey
        );
    }

    #[test]
    fn requests_name_the_key_type_with_bit_0x40() {
        let path = "m/44'/397'/0'/0'/1'";
        // The ed25519 tree: the instruction alone, the frames JavaScript sends.
        let key = Request::new(Kind::PublicKey, path, vec![]).unwrap();
        assert_eq!(key.key_type, KeyType::Ed25519);
        assert_eq!(
            hex(&key.message()),
            "048000002c8000018d800000008000000080000001"
        );
        let shared = Sender::new(key.message_for_transfer(), 0x0102_0304, 220).unwrap();
        assert_eq!(
            shared.frame(0),
            "NS1:W50KB0YM0000LT2XT2PLK%TP00040088G:0088G$8088G00088G00088G100"
        );
        // The ML-DSA-65 tree at the same path: 44 for the public key.
        let pq_key = key.clone().with_key_type(KeyType::MlDsa65);
        assert_eq!(
            hex(&pq_key.message()),
            "448000002c8000018d800000008000000080000001"
        );
        assert_eq!(pq_key.message_for_transfer(), pq_key.message());
        assert_eq!(
            Sender::new(pq_key.message(), 0x0102_0304, 220)
                .unwrap()
                .frame(0),
            "NS1:W50KB0YM0000LT2:Y2388/E7000N1088G:0088G$8088G00088G00088G100"
        );
        assert_eq!(Request::parse(&pq_key.message()).unwrap(), pq_key);
        assert_eq!(Request::parse(&key.message()).unwrap(), key);
        assert_ne!(pq_key, key);

        // Signing requests: 42, 47 and 48 plain; C2 for a compressed transaction.
        for (kind, byte) in [
            (Kind::Transaction, 0x42),
            (Kind::Nep413, 0x47),
            (Kind::Nep366, 0x48),
        ] {
            let request = Request::new(kind, path, vec![1, 2, 3])
                .unwrap()
                .with_key_type(KeyType::MlDsa65);
            assert_eq!(request.message()[0], byte);
            assert_eq!(request.message_for_transfer()[0], byte);
            assert_eq!(Request::parse(&request.message()).unwrap(), request);
            assert_eq!(
                request.digest(),
                Request::new(kind, path, vec![1, 2, 3]).unwrap().digest(),
                "the key type is not part of what is signed"
            );
        }
        let code: Vec<u8> = (0..20_000u32).map(|i| (i % 37) as u8).collect();
        let deploy = Request::new(Kind::Transaction, path, code.clone())
            .unwrap()
            .with_key_type(KeyType::MlDsa65);
        let sent = deploy.message_for_transfer();
        assert_eq!(sent[0], 0xC2);
        assert!(sent.len() < code.len() / 4);
        let parsed = Request::parse(&sent).unwrap();
        assert_eq!(parsed, deploy);
        assert_eq!(parsed.key_type, KeyType::MlDsa65);
        assert_eq!(parsed.payload, code);
        let classic = Request::new(Kind::Transaction, path, code).unwrap();
        assert_eq!(classic.message_for_transfer()[0], 0x82);
        assert_eq!(&classic.message_for_transfer()[1..], &sent[1..]);

        // A compressed public key request stays invalid with the bit; other bits stay unknown.
        let mut compressed_key = pq_key.message();
        compressed_key[0] = 0xC4;
        compressed_key.extend_from_slice(&[0, 0, 0, 1, 0x4b, 0x04, 0x00]);
        assert!(Request::parse(&compressed_key).is_none());
        for byte in [0x14, 0x24, 0x64, 0x46] {
            let mut other = pq_key.message();
            other[0] = byte;
            assert!(Request::parse(&other).is_none(), "instruction {byte:02x}");
        }

        assert_eq!(KeyType::from_name("ml-dsa-65"), Some(KeyType::MlDsa65));
        assert_eq!(KeyType::from_name("ML-DSA-65"), Some(KeyType::MlDsa65));
        assert_eq!(KeyType::from_name("ed25519"), Some(KeyType::Ed25519));
        assert_eq!(KeyType::from_name("secp256k1"), None);
        assert_eq!(KeyType::from_name("mldsa"), None);
    }

    fn from_hex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&text[i..i + 2], 16).unwrap())
            .collect()
    }

    /// FIPS 204 `ML-DSA.KeyGen_internal` of a 32-byte seed, as the phone runs it on a node secret.
    fn ml_dsa_65_public_key(seed: &[u8]) -> [u8; ML_DSA_65_PUBLIC_KEY_LENGTH] {
        use ml_dsa::Keypair;
        let seed = ml_dsa::Seed::try_from(seed).expect("32 bytes");
        ml_dsa::SigningKey::<ml_dsa::MlDsa65>::from_seed(&seed)
            .verifying_key()
            .encode()
            .as_slice()
            .try_into()
            .expect("1952 bytes")
    }

    #[test]
    fn nep_645_secret_key_and_nep_649_vectors() {
        use sha2::Digest;
        // NEP-645 1.0.1: the secret key string is the seed in base58, and the key it generates
        // has this handle. The seed is also NEP-649's vector 1 (m/44'/397'/0').
        let seed = from_hex("e82fe9d0fd2a6af0798736fc2ed44907faf66d4a7a543499e7f1c04f18a7d3c4");
        assert_eq!(
            format!("ml-dsa-65:{}", base58::encode(&seed)),
            "ml-dsa-65:GdMxikMuRimoKStcDp78N8GXVK54z2HxgNhwKP6F3nMR"
        );
        let key = ml_dsa_65_public_key(&seed);
        assert_eq!(
            hex(&sha2::Sha256::digest(key)),
            "377c1d992fb7b6f7975f9d1ad81c41ea80c27587ea8714b51e62057923937391"
        );
        assert_eq!(
            format!("ml-dsa-65-hash:{}", base58::encode(&ml_dsa_65_handle(&key))),
            "ml-dsa-65-hash:9vwLPu52AWDLcuTv6NJrTudA6yAfUYQjScU5123i2pkr"
        );
        // NEP-649 vector 2: the node secret at m/44'/397'/0'/0'/1' of its phrase.
        let key = ml_dsa_65_public_key(&from_hex(
            "908dd1a9a4bf8147e0ca25e95ac532827347a5f70eb7f7a3fc802c31448d6917",
        ));
        assert_eq!(
            hex(&sha2::Sha256::digest(key)),
            "c7d61d1b999a9a2b61b15df195189c922f4fcc8cc0aabea962de604c712a64df"
        );
        assert_eq!(
            hex(&ml_dsa_65_handle(&key)),
            "962ab10ffcfb67574145293f771369c0ae33643cf74d2c7887dc58002c26bb17"
        );
        assert!(is_universal_account_id(&account_id(&key).unwrap()));
    }

    #[test]
    fn digests() {
        let tx = base64::decode("DQAAAGFsaWNlLnRlc3RuZXQAxXHjPi42wsco1hfqd6iOIyDIaX6si0Y638ASi5aCXL8HAAAAAAAAAAsAAABib2IudGVzdG5ldDlKvrNecHYJ3o9ztj1DvRo3b/5nk1yqaJN90pvATmc8AQAAAAMAAIBxZDO2KaM9AQAAAAAA").unwrap();
        let request = Request::new(Kind::Transaction, "44'/397'/0'/0'/1'", tx.clone()).unwrap();
        assert_eq!(
            base58::encode(&request.digest().unwrap()),
            "Dt14S8X7ZntGvTjsmRmjQ6ZEbGFoqcZVxGpGqi1ikBAq"
        );
        let public_key: [u8; 32] = base58::decode("EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz")
            .unwrap()
            .try_into()
            .unwrap();
        let signature: [u8; 64] = base64::decode("DnGwAHP7kQdyzgm8pZcl5J5d+IRvq7qCrMPVBzzC+7lnUkgttnTBJyfJW7eKuG1PebXsQytUTPNfVurd1BlSBg==")
            .unwrap()
            .try_into()
            .unwrap();
        assert!(verify(&public_key, &request.digest().unwrap(), &signature));
        let mut wrong = signature;
        wrong[0] ^= 1;
        assert!(!verify(&public_key, &request.digest().unwrap(), &wrong));
        assert!(Request::new(Kind::PublicKey, "44'/397'/0'/0'/1'", vec![])
            .unwrap()
            .digest()
            .is_none());
        // The NEP prefixes go in front of the payload.
        use sha2::Digest;
        let nep413 = Request::new(Kind::Nep413, "44'/397'/0'/0'/1'", vec![9, 9]).unwrap();
        assert_eq!(
            nep413.digest().unwrap(),
            <[u8; 32]>::from(sha2::Sha256::digest([0x9d, 0x01, 0x00, 0x80, 9, 9]))
        );
        let nep366 = Request::new(Kind::Nep366, "44'/397'/0'/0'/1'", vec![9, 9]).unwrap();
        assert_eq!(
            nep366.digest().unwrap(),
            <[u8; 32]>::from(sha2::Sha256::digest([0x6e, 0x01, 0x00, 0x40, 9, 9]))
        );
    }

    #[test]
    fn response_text() {
        let response = Response {
            session_id: 0x0102_0304,
            status: 0x9000,
            result: vec![7; 64],
        };
        let text = response.text();
        assert_eq!(text, "080G40R4J000E1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70W3GE1R70ZC9V3V2");
        assert_eq!(Response::parse(&text).unwrap(), response);
        assert_eq!(Response::parse(&response.grouped()).unwrap(), response);
        assert_eq!(Response::parse(&text.to_lowercase()).unwrap(), response);
        assert_eq!(response.grouped().split(' ').count(), 24);
        assert_eq!(response.signature(), Some([7; 64]));
        assert_eq!(response.public_key(), None);
        let mut typo = text.clone();
        typo.replace_range(10..11, if &text[10..11] == "A" { "B" } else { "A" });
        assert!(
            Response::parse(&typo).is_none(),
            "the checksum catches a typo"
        );
        assert!(Response::parse(&format!("NS1:{text}")).is_none());
        assert!(Response::parse("").is_none());

        let refused = Response {
            session_id: 9,
            status: 0xB00D,
            result: vec![],
        };
        assert_eq!(Response::parse(&refused.text()).unwrap(), refused);
        assert_eq!(
            refused.status_message(),
            "the transaction's key is not the phone's key at that path"
        );
        assert_eq!(refused.signature(), None);
        let key = Response {
            session_id: 9,
            status: 0x9000,
            result: vec![1; 32],
        };
        assert_eq!(key.public_key(), Some([1; 32]));
        assert_eq!(key.signature(), None);
    }

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|byte| format!("{byte:02x}")).collect()
    }

    #[test]
    fn sha3_256_is_fips_202() {
        assert_eq!(
            hex(&sha3_256(b"")),
            "a7ffc6f8bf1ed76651c14756a061d662f580ff4de43b49fa82d80a4b80f8434a"
        );
        assert_eq!(
            hex(&sha3_256(b"abc")),
            "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532"
        );
    }

    #[test]
    fn universal_account_ids_match_nearcore() {
        // Key-only V1 with one ML-DSA-65 handle of 32 × 0x11.
        let state_init = key_only_state_init(&[0x11; 32]);
        assert_eq!(state_init.len(), 43);
        assert_eq!(
            hex(&state_init),
            format!("0000000000000100000003{}", "11".repeat(32))
        );
        assert_eq!(
            universal_account_id(&state_init),
            "0ux8te7g99f9kqzdtp9h4qnwt9aczpgayymmtbdc50w199rcw3at1g"
        );
        // V1 with code = CodeHash(32 × 0x22), data {"key": "value"}, no keys.
        let mut with_code = vec![0, 1, 0];
        with_code.extend([0x22; 32]);
        with_code.extend(1u32.to_le_bytes());
        with_code.extend(3u32.to_le_bytes());
        with_code.extend(b"key");
        with_code.extend(5u32.to_le_bytes());
        with_code.extend(b"value");
        with_code.extend(0u32.to_le_bytes());
        assert_eq!(
            universal_account_id(&with_code),
            "0uzvdgbyea2rd8ywx0kw3cg4vc0ez1x5fc2gyks4fdz9ae0xxvzan0"
        );
        assert!(is_universal_account_id(
            "0ux8te7g99f9kqzdtp9h4qnwt9aczpgayymmtbdc50w199rcw3at1g"
        ));
        assert!(is_universal_account_id(
            "0u4bfkw2qvgfzbf7zzkxykcppqymn0p2hbayjee3ygzrbhmmtyejx0"
        ));
        assert!(
            !is_universal_account_id("0ux8te7g99f9kqzdtp9h4qnwt9aczpgayymmtbdc50w199rcw3at1"),
            "53 characters"
        );
        assert!(
            !is_universal_account_id("0ux8te7g99f9kqzdtp9h4qnwt9aczpgayymmtbdc50w199rcw3at1h"),
            "the last symbol holds one bit"
        );
        assert!(
            !is_universal_account_id("0uX8TE7G99F9KQZDTP9H4QNWT9ACZPGAYYMMTBDC50W199RCW3AT1G"),
            "lowercase only"
        );
        assert!(
            !is_universal_account_id("0ux8te7g99f9kqzdtp9h4qnwt9aczpgayymmtbdc50w199rcw3ati0"),
            "no i, l, o or u"
        );
        assert!(!is_universal_account_id("alice.near"));
        assert!(
            !is_universal_account_id(&"0".repeat(64)),
            "an implicit account"
        );
    }

    /// A field of tests/ml-dsa-65-vector.json, made with near-api-js 7.3.1 (see its comment).
    fn vector(name: &str) -> String {
        let text = include_str!("../tests/ml-dsa-65-vector.json");
        let key = format!("\"{name}\": \"");
        let start = text.find(&key).expect("a field of the vector") + key.len();
        let end = text[start..].find('"').expect("the field's closing quote");
        text[start..start + end].to_string()
    }

    #[test]
    fn ml_dsa_65_key_signature_and_account_from_near_api_js() {
        let key_text = vector("publicKey");
        let key: [u8; ML_DSA_65_PUBLIC_KEY_LENGTH] =
            base58::decode(key_text.strip_prefix("ml-dsa-65:").unwrap())
                .unwrap()
                .try_into()
                .unwrap();
        let tx = base64::decode(&vector("transaction")).unwrap();
        let signature: [u8; ML_DSA_65_SIGNATURE_LENGTH] = base64::decode(&vector("signature"))
            .unwrap()
            .try_into()
            .unwrap();
        let request = Request::new(Kind::Transaction, "44'/397'/0'/0'/1'", tx.clone()).unwrap();
        let digest = request.digest().unwrap();
        assert_eq!(base58::encode(&digest), vector("digest"));
        assert!(verify_ml_dsa_65(&key, &digest, &signature));
        let mut wrong = signature;
        wrong[100] ^= 1;
        assert!(!verify_ml_dsa_65(&key, &digest, &wrong));
        let mut other_digest = digest;
        other_digest[0] ^= 1;
        assert!(!verify_ml_dsa_65(&key, &other_digest, &signature));
        assert!(verify_signature(&key, &digest, &signature));
        assert!(
            !verify_signature(&key[..32], &digest, &signature),
            "lengths of two key types"
        );
        assert!(!verify_signature(&key, &digest, &signature[..64]));
        assert!(!verify_signature(&key[..100], &digest, &signature));

        assert_eq!(public_key_text(&key).unwrap(), key_text);
        assert_eq!(
            format!("ml-dsa-65-hash:{}", base58::encode(&ml_dsa_65_handle(&key))),
            vector("handle")
        );
        assert_eq!(account_id(&key).unwrap(), vector("accountId"));
        assert!(is_universal_account_id(&account_id(&key).unwrap()));
        // borsh(SignedTransaction): the transaction, tag 2, the signature.
        let mut signed = tx.clone();
        signed.push(KeyType::MlDsa65.tag());
        signed.extend_from_slice(&signature);
        assert_eq!(base64::encode(&signed), vector("signedTransaction"));

        // ed25519 keys control implicit accounts.
        let ed25519 = base58::decode("EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz").unwrap();
        assert_eq!(
            public_key_text(&ed25519).unwrap(),
            "ed25519:EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz"
        );
        assert_eq!(account_id(&ed25519).unwrap(), hex(&ed25519));
        assert_eq!(public_key_text(&[0; 33]), None);
        assert_eq!(account_id(&[0; 31]), None);
    }

    #[test]
    fn responses_are_typed_by_length() {
        let response = |result: Vec<u8>| Response {
            session_id: 1,
            status: 0x9000,
            result,
        };
        let key = response(vec![1; 32]);
        assert_eq!(
            key.result_kind(),
            Some(ResultKind::PublicKey(KeyType::Ed25519))
        );
        assert_eq!(key.key_type(), Some(KeyType::Ed25519));
        assert_eq!(key.public_key_bytes(), Some(&[1u8; 32][..]));
        assert_eq!(key.signature_bytes(), None);
        let pq_key = response(vec![2; ML_DSA_65_PUBLIC_KEY_LENGTH]);
        assert_eq!(
            pq_key.result_kind(),
            Some(ResultKind::PublicKey(KeyType::MlDsa65))
        );
        assert_eq!(pq_key.public_key_bytes().map(<[u8]>::len), Some(1952));
        assert_eq!(pq_key.public_key(), None, "not an ed25519 key");
        assert_eq!(pq_key.signature(), None);
        let signature = response(vec![3; 64]);
        assert_eq!(
            signature.result_kind(),
            Some(ResultKind::Signature(KeyType::Ed25519))
        );
        assert_eq!(signature.signature_bytes().map(<[u8]>::len), Some(64));
        assert_eq!(signature.public_key_bytes(), None);
        let pq_signature = response(vec![4; ML_DSA_65_SIGNATURE_LENGTH]);
        assert_eq!(
            pq_signature.result_kind(),
            Some(ResultKind::Signature(KeyType::MlDsa65))
        );
        assert_eq!(pq_signature.key_type(), Some(KeyType::MlDsa65));
        assert_eq!(pq_signature.signature_bytes().map(<[u8]>::len), Some(3309));
        assert_eq!(pq_signature.signature(), None);
        assert_eq!(response(vec![5; 33]).result_kind(), None);
        assert_eq!(response(vec![]).result_kind(), None);
        let refused = Response {
            session_id: 1,
            status: 0x6985,
            result: vec![6; 64],
        };
        assert_eq!(refused.result_kind(), None);
        assert_eq!(refused.signature_bytes(), None);
        // The typed text stays valid at any length: about 5300 characters for an ML-DSA-65
        // signature.
        let text = pq_signature.text();
        assert_eq!(text.len(), (3320 * 8usize).div_ceil(5));
        assert_eq!(Response::parse(&text).unwrap(), pq_signature);
        assert_eq!(
            Response::from_bytes(&pq_signature.bytes()).unwrap(),
            pq_signature
        );
        assert_eq!(KeyType::from_tag(0), Some(KeyType::Ed25519));
        assert_eq!(KeyType::from_tag(2), Some(KeyType::MlDsa65));
        assert_eq!(KeyType::from_tag(1), None, "secp256k1");
        assert_eq!(KeyType::MlDsa65.tag(), 2);
        assert_eq!(KeyType::MlDsa65.name(), "ml-dsa-65");
        assert_eq!(KeyType::Ed25519.name(), "ed25519");
        assert_eq!(KeyType::MlDsa65.public_key_length(), 1952);
        assert_eq!(KeyType::MlDsa65.signature_length(), 3309);
        assert_eq!(KeyType::Ed25519.signature_length(), 64);
    }

    #[test]
    fn multi_code_answers_use_the_response_prefix() {
        let response = Response {
            session_id: 0x0bad_cafe,
            status: 0x9000,
            result: message(ML_DSA_65_SIGNATURE_LENGTH),
        };
        let sender = response.sender().unwrap();
        assert_eq!(sender.prefix(), "NSR1:");
        assert_eq!(sender.fragment_size(), 300);
        assert_eq!(sender.message_len(), 3320);
        assert_eq!(sender.fragment_count(), 12);
        assert!(sender.frame(0).starts_with("NSR1:"));
        let mut requests = Receiver::new();
        assert_eq!(requests.prefix(), "NS1:");
        assert_eq!(
            requests.receive(&sender.frame(0)),
            Outcome::NotAFrame,
            "a request receiver ignores answer frames"
        );
        let mut answers = Receiver::with_prefix(RESPONSE_FRAME_PREFIX);
        assert_eq!(answers.prefix(), "NSR1:");
        let request_sender = Sender::new(b"hello".to_vec(), 0x0bad_cafe, 4).unwrap();
        assert_eq!(
            answers.receive(&request_sender.frame(0)),
            Outcome::NotAFrame,
            "and the other way round"
        );
        let (bytes, _) = transfer(&sender, &mut answers, 3, |s| s % 4 != 1);
        assert_eq!(Response::from_bytes(&bytes).unwrap(), response);
        answers.reset();
        assert_eq!(answers.prefix(), "NSR1:", "reset keeps the prefix");
        // Shared vectors: the same frames as a request's, under the other prefix.
        assert_eq!(
            Sender::with_prefix(b"hello".to_vec(), 0x0102_0304, 4, RESPONSE_FRAME_PREFIX)
                .unwrap()
                .frame(0),
            "NSR1:W50KB0YM0000KS0/N0W42E.G000E20: CI2"
        );
        let short = Response {
            session_id: 0x0102_0304,
            status: 0x9000,
            result: vec![7; 64],
        };
        assert_eq!(short.sender().unwrap().fragment_count(), 1);
        assert_eq!(
            short.sender().unwrap().frame(0),
            "NSR1:W50KB0YM0000UL9GM9EDD9+N000200X507H099I:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0:*0DHRV5I"
        );
    }

    #[test]
    fn terminal_rendering() {
        let lines = terminal::render("NS1:W50KB0YM0000KS0/N0W42E.G000E20: CI2", false);
        // 25 modules (version 2) plus 2 quiet modules each side, two rows per line.
        assert_eq!(lines.len(), (25 + 4) / 2 + 1);
        assert!(lines.iter().all(|line| line.chars().count() == 29));
        assert!(
            lines[0].chars().all(|c| c == '█'),
            "the quiet zone is light"
        );
        let inverted = terminal::render("NS1:W50KB0YM0000KS0/N0W42E.G000E20: CI2", true);
        assert!(inverted[0].chars().all(|c| c == ' '));
        assert_eq!(terminal::fitting_fragment_size(200), 1200);
        assert_eq!(terminal::fitting_fragment_size(10), 50);
        assert_eq!(
            terminal::fitting_fragment_size(45),
            300,
            "a 35-line code plus 7 lines"
        );
        assert_eq!(terminal::fitting_fragment_size(30), 80);
        assert_eq!(terminal::codes_side_by_side(180, 69), 2);
        assert_eq!(terminal::codes_side_by_side(100, 121), 1);
        assert_eq!(terminal::codes_side_by_side(400, 61), 3);
    }
}
