# NEAR Signer: an iPhone as a NEAR hardware wallet

NEAR Signer turns an iPhone into a locked-down signing device, used the way you would use a Ledger:

```
 near-cli-rs ──────┐  Bluetooth LE (Ledger Nano X GATT profile, Ledger BLE framing)
 near-connect dapp ┼──────────────────────────────────────────────┐
 (Chrome / Edge)   │                                              ▼
 near-signer-host ─┘                                   ┌──────────────────────┐
 (--ble, any tool)                                     │  NEAR Signer (iOS)   │
                                                       │  decode → review →   │
                                                       │  Face ID → ed25519   │
                                                       └──────────────────────┘
```

The phone speaks the NEAR Ledger app's APDU protocol. Hosts that already support a Ledger over
Bluetooth work without changes:

- **near-cli-rs 0.25 or newer**: `sign-with-ledger … bluetooth`. The prebuilt release binaries
  include Bluetooth support.
- **near-connect**: its existing Ledger wallet connects over Web Bluetooth in Chrome or Edge.

For each request the phone:

1. Fully decodes the transaction. It never signs bytes it cannot decode, so there is no blind signing.
2. Shows every field, with warnings for risky actions. A request that could cost the whole account
   (a full-access key, account deletion, new contract code) opens with a red card, and approving it
   takes a two-second hold.
3. Signs only after you approve and then pass Face ID or enter the passcode.
4. Records the request in a signing history, whether you approved it, rejected it, or it failed.

The app is built for people who are not developers:

- **Wallets and accounts.** The phone holds several wallets (recovery phrases or imported
  private keys). A recovery phrase holds many accounts, like a Ledger: Account N uses the path
  `m/44'/397'/0'/0'/N'`, the same numbering NEAR wallets use for Ledger accounts.
- **Named accounts.** An account can carry its NEAR account name (alice.near). You type it in, or
  confirm a suggestion seen in requests you approved. Lists, QR codes and approvals then show it.
- **Readable requests.** Common operations read as one sentence ("Send 250 USDC to bob.near") with
  the token's icon: NEAR transfers,
  token transfers (NEP-141), wrapping NEAR, Sputnik DAO proposals and votes, and NEAR Intents (deposits,
  withdrawals, swaps and other signed intents). Every field stays available below. The history shows a
  request the same way.
- **First steps.** The welcome screen says what the app is for and leads with Create a new wallet;
  restoring from a phrase and importing a key are the quieter buttons below. A new wallet takes three
  steps (what the words mean, the 24 words, a check of three of them), and a red card says first
  that nobody can recover lost words. While a step's button is off, a line above it says what is missing.
- **How to connect, at a glance.** One screen with three small pictures and a few words each: pick
  NEAR Signer on the website, scan its code and approve, show the phone's code to the computer's
  camera. It opens after the first wallet is added, and from the home screen and Settings. Its
  button offers a practice request to approve or reject: every screen of it says that nothing is
  real, and it never reaches the signer, a key or the history. Connecting a different account,
  Ledger Mode (for websites that offer only a Ledger) and the command line are links under the steps.
- **Camera first, Ledger Mode for the rest.** The home screen's title is the wallet's name, and
  tapping it ("Wallet 1 ⌄") switches wallets; History and Settings are the two buttons beside it,
  and all three stay put while the list scrolls. Under them are the last result, the accounts (NEAR name first, each marked Classic or
  Quantum-safe), while the security checklist is unfinished one row that says how many steps are
  left ("Finish securing your wallet · 2 steps left"), and the most recent requests, with See all. A panel with
  the Scan Code button and How to connect stays at the bottom, in reach of the thumb, and the list
  fades out above it. Until a computer's first request (an address that Ledger Mode shares by itself doesn't
  count) it also says what to do on the computer, in a viewfinder that opens the camera when tapped;
  small screens and the largest text sizes have only the buttons from the start. The scan screen grows out of that
  panel and goes back into it, also by dragging it down while it scans. Bluetooth is Ledger Mode, off until
  turned on in How to connect or Settings › Connection; only while it's on does the home screen
  show it, as one icon and one sentence with a button for the next step (allow access, how to
  connect) and Turn Off Ledger Mode. If camera access is off, Scan Code opens on a full screen
  that says so and has one Open Settings button.
- **Colors with one meaning.** Green is what you can do, orange is something to check, red on an
  approval is only for losing control of an account (and, while setting one up, for losing the
  words); small error text uses the same dark red. With Increase Contrast on, each has a stronger
  shade. Account tiles are neutral: they hold a number, not a color
  that a stranger's account could share.
- **Plain language first.** Derivation
  paths, hashes and protocol details sit behind "Advanced" and "Technical details".
- **Values leave by QR code.** Touch and hold any value (account ids, hashes, signatures,
  arguments, the raw request) to copy it or show it as a QR code for another device's camera;
  the phone is meant to stay offline, so there are no copy buttons on their own. Values longer
  than a QR code holds (2 331 bytes) can only be copied, and the menu says so. Long values
  scroll where they're shown and also open full screen, where part of them can be selected.
- **Requests by camera.** "Scan Code" on the home screen reads a request from QR codes shown by
  the computer (a web page, a near-connect wallet,
  or a terminal), and after the usual approval the phone shows one QR code with the signature for
  the computer's camera (live on a computer, a photo taken in place on a phone or tablet), or to
  type. The phone and the computer count the same three steps (scan, approve, show the answer).
  The viewfinder closes in and turns green once a request is arriving, with its percentage; the
  answer opens with its code at once, under "Signed", whose check comes with a tap of the hand; a declined request says so calmly and still shows a code, so the computer's
  window closes instead of waiting. The answer screen ("Show the Computer") puts the code first,
  on a white tile in dark mode too, and keeps the screen awake. The brightness stays as the phone has it. A pinch or a double tap makes the code as wide as the screen. It closes with Done, never with a swipe, and the request's page in History can
  show the same code again ("Show the code again"). A signature's code
  is large; when there is none, the code is smaller and the page says so ("Nothing was signed", with
  the reason). Approve fills with light during the second
  it ignores taps; Reject is the quieter button (on a request that could cost the account, Reject
  is the prominent one and Approve has to be held for two seconds). A request not answered within four minutes is
  rejected by itself: the last minute counts down on screen ("Closes in 0:45"). Under Reduce
  Motion, these change without moving. A request arrives with a tap of the hand; the warning
  vibration is only for one that shows a warning.
- **Light and dark mode.** The app follows the system setting by default. Settings › Appearance
  can force light or dark.
- **App lock.** Like a banking app, NEAR Signer opens on a lock screen and asks for Face ID by
  itself (with the passcode as fallback). "Use Passcode" opens it with the passcode alone, without
  scanning a face, and the lock screen remembers that choice. It locks again whenever you leave
  it. Settings › Security › Lock app turns it off.
- **Settings in order of importance.** Wallets, the security checklist and Advanced come first,
  then Security, Connection (Ledger Mode, How to connect), Appearance, and the delete buttons last.

## Can an iPhone do this? (Apple platform constraints)

| Channel | Possible? | Notes |
|---|---|---|
| **Bluetooth LE (GATT)** | **Yes** | `CBPeripheralManager` lets an app act as a GATT peripheral with custom services. Arbitrary bytes travel through write and notify characteristics. Desktop hosts can discover the phone only while the app is in the foreground; in the background iOS hides the service UUIDs. This app runs its transports in the foreground only, on purpose. |
| Classic Bluetooth (RFCOMM/SPP) | No | There is no public API for it. It requires MFi / External Accessory. |
| USB as a USB device (HID/CDC) | No | iOS apps cannot act as a USB gadget, so a phone can never look like a USB Ledger. |
| USB through usbmuxd | Not supported | Technically possible: an app can listen on loopback and a computer can reach it over the cable with `iproxy`. But every host would need that helper running, and neither near-cli-rs nor browsers can use it. The app therefore supports Bluetooth only. |
| Web browsers | Chrome/Edge: yes | Web Bluetooth works in Chrome and Edge on macOS, Windows, ChromeOS and Android. On Linux it needs a flag. Safari and Firefox have no Web Bluetooth. |
| iOS Simulator | No Bluetooth | The Simulator has no Bluetooth. Simulator builds (only) add a test bridge on `127.0.0.1:9999`, so the app can be driven from the Mac. Device builds do not contain it. |
| Secure Enclave | P-256; ML-DSA-65 from iOS 26 | The Secure Enclave cannot hold an ed25519 key. The ed25519 secret is encrypted to a Secure Enclave P-256 key instead (see [Security model](#security-model)). From iOS 26 CryptoKit has ML-DSA-65 (the quantum-safe accounts of a recovery phrase) and the Secure Enclave can generate and hold ML-DSA-65 keys itself (the Secure Enclave key). The app runs on iOS 17 and later; below iOS 26 those options are shown grayed out with the reason, and everything else works. |

## Repository layout

```
Package.swift                 Swift package: NearSignerCore (iOS/macOS/Linux) + near-signer-sim
Sources/NearSignerCore/       all protocol and signing logic, shared by the app and the simulator
  Borsh/, Encoding/           Borsh reader/writer, Base58, u128
  Near/Types.swift            nearcore types: every Action 0–15, TransactionV0/V1, DelegateAction(V2),
                              NEP-413 payload, signing digests
  Near/Display.swift          human-readable rendering and risk warnings (one source of truth for UIs)
  Crypto/                     BIP-39, SLIP-10 ed25519, key import (seed phrase, ed25519:… key)
  Protocol/                   APDUs, NEAR Ledger app emulation, Ledger BLE framing, Speculos TCP framing
  Signer/SignerService.swift  decode → approve → unlock → sign → record history
  Accounts/                   wallets, accounts (derivation paths, named accounts), routing
  Near/Apps.swift, Tokens.swift  token transfers, DAO, NEAR Intents recognition; token list
  History/History.swift       signing history store (JSON, file protection on iOS)
Sources/near-signer-sim/      the same core as a desktop "device" served over TCP (macOS/Linux)
Tests/NearSignerCoreTests/    168 unit/integration tests, fixtures generated by near-api-js
iOS/NearSigner.xcodeproj      the iOS app (Xcode 26+); iOS/project.yml is an XcodeGen fallback
iOS/NearSigner/               SwiftUI app: Secure Enclave key vault, CoreBluetooth peripheral,
                              accounts, approval screen, history, settings, onboarding
host/python/                  near-signer-host CLI (stdlib only; `bleak` for Bluetooth; SHA3-256 for
                              ML-DSA-65 key handles and universal account ids) + e2e tests
host/compat/                  runs near-connect's real Ledger executor against the simulator
host/optical/                 camera transfer for computers: codec, terminal CLI, browser demo,
                              near-connect executor (built into one file by scripts/), SHA3-256
                              for ML-DSA-65 key handles and universal account ids
host/rust/near-signer-qr/     the same for Rust tools (near-cli-rs): crate + `near-signer-qr` binary
scripts/                      test-all.sh, format.sh, fixture regeneration, token icon renderer,
                              the app icon as shown inside the app (render-app-mark.sh, from
                              iOS/NearSigner/AppIcon.icon, an Icon Composer file)
.github/                      CI, crate release and Claude review workflows, Dependabot settings,
                              CODEOWNERS (release-plz.toml configures the crate release)
```

## Protocol

**APDUs**: the NEAR Ledger app protocol, as implemented by LedgerHQ/app-near and used by
near-ledger-rs and near-connect:

| CLA INS | Command | Data |
|---|---|---|
| `80 06` | get version | → `02 04 03` (reported as 2.4.3, so hosts enable every feature) |
| `80 04` | get public key (P1 `00` display / `01` silent; bit `40` for the ML-DSA-65 tree) | 20-byte path (5 × u32 BE, hardened) → 32-byte key, or the 1952-byte ML-DSA-65 key with bit `40` (see "Key types") |
| `80 05` | get wallet id | same as the public key |
| `80 02` | sign transaction | path ‖ `borsh(Transaction)`, 250-byte chunks, P1 `80` on the last (bit `40` on every chunk for the ML-DSA-65 tree) → 64-byte signature, or 3309 bytes with bit `40` |
| `80 07` | sign NEP-413 message | path ‖ `borsh(Payload)` (without the 2³¹+413 tag) |
| `80 08` | sign NEP-366 delegate action | path ‖ `borsh(DelegateAction)` (without the 2³⁰+366 prefix) |
| `B0 01`, `E0 D8`, `B0 A7` | BOLOS get app name / open app / quit app | reports "NEAR"; after quit app, "BOLOS" (the dashboard) until open app or the next `80` command |
| `E0 01` | BOLOS firmware details | on the dashboard `6A81`, and NEAR is open again; inside NEAR `6E00`, as on a Ledger |
| `80 20` | NEAR Signer only: fast-mode capabilities | → `"NS"`, version, flags, max chunk (u32 BE); a Ledger answers `6D00` |

Status words: `9000` OK, `6985` rejected by the user, `B005` payload could not be decoded
(refused), `B00B` bad path, `B00D` the transaction's key is not this device's key at that path,
`5515` no key, `6601` busy, `6A81` no firmware details.

Ledger Live's device manager (My Ledger, also opened right after adding a device) cannot work with
NEAR Signer: it needs firmware details and Ledger's genuine-device check. It sends quit app until it
sees the dashboard, then asks for firmware details; the `6A81` answer ends it with an error instead
of a spinner that never stops. Adding NEAR accounts and signing in Ledger Live don't use it.

**Fast mode**: the Ledger protocol sends 250-byte chunks and waits for a reply to each, which makes
a 1 MB deployment take minutes over Bluetooth. Hosts that get an answer to `80 20` may send signing
payloads as extended APDUs (`CLA INS P1 P2 00 Lc_hi Lc_lo data`) of up to 32 KiB, and write long BLE
messages without a response per packet (one acknowledged write every 4 packets, and the last
packet of every message acknowledged). `near-signer-host` does this automatically (`--no-fast`
turns it off). Other hosts, such as near-cli-rs and near-connect, use the standard protocol, as
they do with a Ledger.

**Bluetooth**: Ledger Nano X service `13d63400-2c97-0004-0000-4c6564676572`, with notify `…0001…`,
write `…0002…` and write-without-response `…0003…`. Packets use Ledger framing
`05 | seq u16 | [len u16] | data`. The MTU probe `08 00 00 00 00` is answered with the packet size.

**TCP (near-signer-sim and the Simulator test bridge)**: Speculos framing. A request is `u32 BE length ‖ APDU`. A
response is `u32 BE length(data) ‖ data ‖ SW`.

**Decoding coverage**: TransactionV0 and V1 (gas-key nonces, nonce mode), and all 16 actions of
current nearcore:

- CreateAccount, DeployContract, FunctionCall, Transfer, Stake, AddKey (including gas-key permissions), DeleteKey, DeleteAccount
- Delegate, DeployGlobalContract, UseGlobalContract, DeterministicStateInit
- TransferToGasKey, WithdrawFromGasKey, DelegateV2, UniversalStateInit

It also decodes NEP-366 delegate actions and NEP-413 messages. A `UniversalStateInit` is decoded
field by field (NEP-655 V1: the global contract, the storage entries, the key handles) and shown
with the account id its bytes derive to, flagged when that is not the receiver.

**Key types.** The phone signs with ed25519 (as a Ledger does) and with ML-DSA-65 (FIPS 204,
NEAR's post-quantum signature scheme since protocol 85). A recovery phrase holds both, as two trees
at the same paths: SLIP-10's ed25519 tree (master key `ed25519 seed`) and NEP-649's ML-DSA-65 tree
(master key `ML-DSA-65 seed`, hardened-only SLIP-10, the 32-byte node secret as FIPS 204's seed ξ).
`m/44'/397'/0'/0'/1'` is Account 1 in either tree, so the path doesn't say the type: requests do.
Over the Ledger protocol, P1 bit `40` on `80 04`, `80 05` and every chunk of `80 02`, `80 07`,
`80 08` selects the ML-DSA-65 tree (P2 is left alone; near-ledger-rs puts the network byte there);
in the camera transfer the instruction byte's bit `40` does. Without it a request is ed25519,
exactly as on a Ledger, so Ledger Live, near-ledger-rs and near-connect's Ledger executor never
meet an ML-DSA-65 key. An imported single key or a Secure Enclave key answers every path of its
own tree and refuses the other with `B00B`. Ed25519, secp256k1 and ML-DSA-65 keys are decoded and
displayed. The chain stores an ML-DSA-65 key (1952 bytes) as its handle `ml-dsa-65-hash:…`, the
SHA3-256 of the tag `near:ml-dsa-65-pubkey-hash:v1` followed by the key, and that handle is how a
state init names it; transactions carry the full key. An ML-DSA-65 signature is 3309 bytes over
the same 32-byte SHA-256 digest ed25519 signs, pure ML-DSA with an empty context. Answers hold the
raw key or signature, and the length tells them apart (32 or 1952 bytes for a key, 64 or 3309 for
a signature). A secret key is written as NEP-645 says: `ml-dsa-65:` and the base58 of the 32-byte
seed; the 4032-byte expanded form is recognized by its length and refused (the phone can neither
sign with it nor turn it back into a seed).

### Camera transfer (QR codes)

For people who would rather not turn Bluetooth on, a request can also reach the phone through its
camera, and the answer goes back as one QR code (a short loop of them for a quantum-safe key). The
computer shows the request as a sequence of
QR codes (a loop of plain, black-and-white codes, so a terminal can show them too, with block
characters); the phone scans them with "Scan Code", shows the request as usual, and after
approval shows a single QR code with the signature, which the computer reads with its camera, or
the user types. The camera only takes pictures in, so nothing on the phone can be reached from the
computer; everything in the codes (the request, the signature) is public data anyway.

The codes are ordinary QR codes in alphanumeric mode, so any QR library produces and reads them,
and `near-signer-sim optical` and `host/optical/` implement both ends. All integers are big-endian.

**Request frames.** Each code holds the text `NS1:` followed by the [base45](https://www.rfc-editor.org/rfc/rfc9285)
encoding of a frame:

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | type, `01` |
| 1 | 4 | session id, random, the same for every frame of one transfer |
| 5 | 4 | message length in bytes (at most 1 600 021, the Bluetooth limit plus the header below) |
| 9 | 2 | fragment size F, 1…1200 |
| 11 | 4 | CRC-32 (IEEE, as in zlib) of the message |
| 15 | 4 | sequence number s, from 0 |
| 19 | F | fragment data |

The message is padded with zero bytes to K × F, K = ⌈length / F⌉ (K ≤ 65 535). Frames are a
fountain code, so the phone can start watching at any point and missed frames cost nothing but
time. Frames come in blocks of K: in even blocks (⌊s / K⌋ even, the first one included) frame s
is fragment s mod K, so every fragment passes by within 2K frames whenever the phone starts
watching; in odd blocks frame s is the XOR of fragments chosen by a generator both sides run,
which fills in what the camera missed:

- xorshift32 seeded with `sessionId XOR (s × 0x9E3779B9)` (mod 2³²; a zero seed becomes
  `0x9E3779B9`); each step is `x ^= x << 13; x ^= x >> 17; x ^= x << 5` on 32 bits and yields `x`.
- degree: `u` = next(), `d = ⌊(2³² − 1) / (2³² − u)⌋ + 1`, capped at K (the ideal soliton
  distribution: half of the mixed frames combine 2 fragments, a sixth 3, and so on).
- fragments: start from `a = [0, 1, …, K−1]`; for `i` in `0 ..< d`: `j = i + (next() mod (K − i))`,
  swap `a[i]` and `a[j]`. The frame is the XOR of fragments `a[0] … a[d−1]`.

The sender shows s = 0, 1, 2, … at a steady rate and never stops until the phone has answered; it
picks F for its display (around 500 bytes in a browser, 200–250 in a terminal; a message shorter
than that is sent as one fragment of its own length) and the rate (up to 20 per second). The phone recovers fragments by peeling: a mixed frame whose other fragments are
all known yields the missing one, which in turn may resolve earlier mixed frames (a mixed frame
alone can't be used, which is why the plain fragments keep coming round). It keeps at most 4K
mixed frames (4 096 at most) holding at most 16K unknown fragment indexes in all, dropping the
oldest first, so a hostile screen can't grow its memory without end, and skips a frame that mixes
more than 1 024 fragments before choosing them (about 0.1% of mixed frames, which almost never
peel), so codes held still in view can't tie up the phone. It checks the CRC-32 once
all K fragments are known, and ignores frames whose session id differs from the transfer in
progress (three in a row from a new session start over with it).

**Message.** What the Ledger APDU would carry, with the instruction in front:

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | instruction: `04` public key, `02` sign transaction, `07` sign NEP-413 message, `08` sign NEP-366 delegate action; bit `40` set for the ML-DSA-65 tree (so `44` asks for the quantum-safe key); bit `80` set when the payload is compressed |
| 1 | 20 | derivation path, 5 × u32 hardened, as in the APDUs |
| 21 | … | the payload the APDU carries after the path: `borsh(Transaction)`, `borsh(Payload)`, `borsh(DelegateAction)`; empty for a public key |

With bit `80` set, offset 21 holds the payload's length as u32 (1…1 600 000) and offset 25 the
payload compressed with raw DEFLATE ([RFC 1951](https://www.rfc-editor.org/rfc/rfc1951), no zlib
or gzip header). The phone inflates it, refuses the request if the result isn't exactly that long,
and from there treats it like an uncompressed payload: the signature covers the inflated bytes.
Senders compress when it saves space (contract code shrinks about three times, a transfer between
implicit accounts by a fifth, a short transfer not at all), never a public key request. The frame header's length is that of the message as sent.

**Response.** One QR code with the [Crockford base32](https://www.crockford.com/base32.html)
encoding (uppercase, no padding) of:

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | type, `02` |
| 1 | 4 | session id of the request |
| 5 | 2 | status word: `9000`, or `B005`, `B00B`, `B00D`, `5515`, `6A80`, `6D00` as over Bluetooth |
| 7 | … | the signature (64 bytes ed25519, 3309 bytes ML-DSA-65) or the public key (32 bytes ed25519, 1952 bytes ML-DSA-65); the length says which; empty on an error |
| last | 4 | CRC-32 of everything before |

The phone shows the same text under the code in groups of five characters, for typing on a computer
without a camera; a reader accepts lower case, ignores spaces and hyphens, and reads `I`, `L` as `1`
and `O` as `0`. A rejection (`6985`) shows no code: the person who rejected it is at the computer.
A message that isn't a request gets an answer too: `6D00` for an unknown instruction, `B00B` for a
path outside NEAR's, `6A80` for one too short, a public key request with a payload, or a payload
that doesn't inflate to its declared length.
The computer checks the session id and the CRC, and verifies an ed25519 signature against the
account's key before using it (an ML-DSA-65 signature is verified by the tools that have the
algorithm, and by the network).

**Answer frames.** An answer whose text is longer than one QR code holds (2331 characters: any
ML-DSA-65 key or signature) is shown as a loop of frames with the layout of the request frames,
under the prefix `NSR1:` instead of `NS1:`, with the response bytes above as the message, a
fragment size of 300 at error correction L (7 codes for a key and 12 for a signature, ten a second:
fewer, larger squares than a request's, since a webcam reads a phone's screen poorly) and the request's session id. The computer collects them exactly as the phone
collects a request, then reads the message as a response. The text form stays valid for any size
and is what pasting carries (about 5 300 characters for a signature; a phone that is online pastes
it on a Mac through Universal Clipboard).

## Security model

- **Key storage.** The ed25519 secret (a BIP-39 seed or a single imported key) is encrypted with
  ECDH, HKDF-SHA256 and AES-GCM to a Secure Enclave P-256 key, created with
  `[.privateKeyUsage, .userPresence]`, or `[.privateKeyUsage, .biometryCurrentSet]` with Strict
  Face ID. Each wallet is one keychain item holding the enclave key's handle and the wrapped
  secret, so switching Strict Face ID on or off replaces both in one atomic update.
  - The keychain items are `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly`.
  - They are never backed up and never synced to iCloud.
  - They are destroyed if the device passcode is removed.
  - The secret is decrypted only after Face ID or the passcode, for one signature, and then dropped.
  - A quantum-safe account of a recovery phrase is an ML-DSA-65 key derived from the same wrapped
    seed, so it is protected and unlocked exactly like the ed25519 keys: decrypted for one
    signature, then dropped.
  - A Secure Enclave key is generated by the Secure Enclave itself (`SecureEnclave.MLDSA65`,
    iOS 26) under the same access control, and never leaves it: its keychain item holds the
    enclave key's handle and the public key, there is no seed and no recovery phrase, and the
    key is bound to this phone. Signing happens in the enclave after Face ID or the passcode;
    the signature is checked against the stored public key before it leaves. The iOS Simulator,
    which has no Secure Enclave, keeps a software ML-DSA-65 key (a 32-byte seed) in the clear
    instead, like its other secrets.
- **Trusted display.** The phone renders the request from the exact bytes it signs. A compromised
  computer can send a different transaction, but it cannot make the phone show something other
  than what will be signed.
- **No blind signing.** Unknown actions or trailing bytes are refused with `B005` and recorded in the history.
  Decoding is strict: strings must be exact UTF-8 (a hidden byte-order mark is refused), at most
  100 actions are accepted (nearcore's limit), and the decoded request must re-encode to exactly
  the signed bytes.
- **What you see is what you sign.** Invisible and layout-changing characters (controls, bidi
  overrides, zero-width, fillers, variation selectors, unusual spaces) are shown as `\u{…}`.
  Summary cards are built only when every amount parses exactly as the contract reads it
  (including Rust's optional `+`) and the JSON, including JSON nested in a `msg` or a DAO
  proposal's call, has no duplicate keys and fits on screen; otherwise the raw request is shown
  with a warning. A summary card keeps every warning the raw view would show. Unknown fields in NEAR Intents
  are listed with a warning, and all attached NEAR stays in plain sight. Amounts are never
  truncated, and thousands are grouped with a narrow space, which no locale reads as a decimal point.
  Account ids, keys and token ids that wrap break at any character: iOS 26 would otherwise hyphenate
  them and show a "-" they don't have. Copying gives the exact value. JSON (arguments, a `msg`, a
  signed message, a DAO proposal) is laid out the same way everywhere, keys sorted. Text that isn't
  JSON, or JSON that repeats a key, is shown exactly as sent.
- **NEAR keys only.** Paths must be 5 hardened levels under `44'/397'`, so a host cannot use the
  seed's keys for other chains.
- **Key check.** If the transaction's `public_key` is not this device's key at the requested path,
  the request is refused with `B00D`. Signing it would be useless anyway. A failed check does not
  count as sharing that path's public key.
- **Bluetooth pairing.** It is required by default. As on a Nano X, subscribing to notifications
  triggers pairing, and writes are accepted only on the encrypted link. Ledger's mobile transports
  (Ledger Live, Meteor) send their first packet, the MTU probe, as a write without response right
  after subscribing. On a first connection it can arrive before pairing finishes and is then
  dropped without an error, so a computer that has sent nothing a second after subscribing gets
  the probe's answer (the packet size) anyway.
- **App lock.** On by default once a wallet exists. The lock screen sits in the window above the
  app, so it also covers a sheet that was open when the app was left, and the app locks whenever
  it goes to the background. Bluetooth starts only after unlocking, so computers can't reach a
  locked app. "Use Passcode" evaluates an access control that requires the device passcode
  (`.devicePasscode`; LocalAuthentication has no passcode-only policy), so no face is scanned.
  Unlocking accepts Face ID or the passcode even with Strict Face ID: the passcode
  must always open the app, so wallets whose strict keys stopped working can be removed and
  restored. Signing still asks again, and under Strict Face ID only Face ID signs. Turning the
  lock off counts as weakening security (Face ID only while any key is strict).
- **Bluetooth only, foreground only.** Device builds have no other radio; the camera transfer below
  only takes pictures in. Bluetooth runs only while the app is in the foreground. Going to the
  background stops it and rejects any pending prompt. Cancelling Face ID counts as a rejection. Only computers that subscribed to
  notifications get a connection, each labelled on screen ("Bluetooth · 3F2A"). The Approve
  button ignores taps for a second after a request appears. Sharing an account the phone already
  has takes only that tap, because its public key is stored; its Share button has no Face ID symbol.
- **Camera transfer.** The camera is input only: the computer shows QR codes, the phone reads them,
  and nothing on the phone can be reached through it. The request then goes through the same
  decoding, display, approval and unlock as over Bluetooth; only the connection label differs
  ("Camera"). The answer is one QR code holding the signature (or the public key), public data
  bound to the request's session id, so a code from an earlier request doesn't fit a new one; a
  quantum-safe key or signature takes a loop of codes. The computer verifies an ed25519 signature
  against the account's key before using it. The camera runs only
  while the scan screen is open and the app is in the foreground, at 1080p and, where it can, 60
  frames a second with exposures of at most 1/120 s, so few frames catch the codes mid-change. See
  "Camera transfer (QR codes)" under Protocol for the format.
- **Face ID for anything destructive.** Removing or restoring wallets, turning off pairing or
  turning on automatic address sharing needs Face ID or the passcode. **Strict Face ID**
  (Settings › Advanced) removes the passcode fallback for signing and for weakening settings, so
  someone who learned the passcode cannot sign. The Secure Enclave enforces it
  (`.biometryCurrentSet`), and the setting is stored with each key, so reinstalling the app does
  not lift it. While any key on the phone is strict (an earlier installation's included),
  weakening settings needs Face ID too. Enrolling a new face (which the passcode allows) makes
  those keys unusable for good: remove the wallets (the passcode still works for that) and
  restore them from their recovery phrases. Strict Face ID turned on in an earlier version stays
  enforced by the app until the user confirms the one-time key update it offers. A quantum-safe
  wallet keeps the setting it was created with: its enclave key cannot be made again without
  becoming another key, so the switch leaves it alone. Turning Strict Face ID on asks first,
  saying that a changed Face ID makes the wallets unusable until they are restored from their
  recovery phrases.
- **Recovery phrase generation.** 256 bits from the system's cryptographically secure generator
  (`SecRandomCopyBytes`, whose status is checked), never a seeded or time-based PRNG. Output only a
  broken generator produces (all one byte value, or the same bytes twice in a row) stops the
  setup. The new phrase is decoded again and must give back the same entropy. Tests check the
  Trezor BIP-39 vectors, which were also recomputed independently in Python. Before moving on from
  the words, the user has to confirm they understand that losing them loses the wallet for good.
  The three steps (read the warning, write the words, pick three of them back) are numbered "Step
  N of 3"; while a step's button is off, a line above it says what turns it on. The words are made
  once per attempt; Cancel asks before throwing them away, and a screenshot of them offers to make
  new ones.
- **Typing secrets.** Third-party keyboards are disabled app-wide, recovery-phrase and key inputs
  are hidden while the screen is recorded or mirrored, and a pasted secret is cleared from the
  pasteboard after import, or when the screen is left. Clearing doesn't read the pasteboard, so
  iOS asks no paste permission. Secrets are held in memory that is wiped when released (best effort).
- **iPhone only.** The app does not run on iPad or Mac, where the privacy overlay and
  screen-capture detection are not reliable. Devices without a Secure Enclave are refused.
- **Always on top.** Approval requests, the lock screen, errors and the privacy shield are shown in a separate
  window above the app, so an open sheet, alert or share sheet can never hide a request.
- **Privacy screen.** The shield hides the UI in the app switcher and during Face ID. It shows the
  app icon (light or dark, following the app's appearance) and name, like the lock screen, both
  above the middle of the screen, where iOS draws the Face ID prompt. The recovery phrase is
  hidden while the screen is being recorded or mirrored.
- **Keys are never deleted silently.** Keychain items survive deleting the app. Each secret is
  tagged with an install id kept in UserDefaults, which an uninstall wipes. After a reinstall the
  app asks whether to restore or delete the wallets it finds. A secret of this install missing
  from the list (a lost or damaged file, which is kept aside) comes back as "Recovered wallet". A
  wallet leaves the list only after its keychain items were really deleted. The wallet list is
  excluded from backups, because the keys are this-device-only. Keys from earlier single-wallet
  builds are moved into the wallet list, and the old items are deleted only after the move is saved.
- **History and wallets.** Both files are stored with `.completeFileProtection`, so they are
  unreadable while the phone is locked. Requests refused without a prompt keep only their hash and
  size, raw payloads are kept up to 16 MB in total, and when the history is full, refusals are
  dropped before approved signatures, so a hostile host cannot flush the record of what was signed.
  Neither holds a secret. Both are excluded from iCloud and computer backups, because the history
  keeps signed requests, NEP-413 sign-in messages included. The app waits until the phone is
  unlocked before reading them (iOS may launch apps early), instead of acting on an
  empty list.
- **One Secure Enclave key per wallet.** Each wallet's secret is wrapped by its own Secure
  Enclave key. Removing a wallet deletes both.
- **Recommended "full lockdown" setup** for a dedicated phone:
  - Airplane Mode with Bluetooth turned back on.
  - Lockdown Mode. NEAR Signer uses none of what it restricts: no web content or web fonts, no
    wired accessories, no internet, no configuration profiles. Bluetooth, the keychain, the Secure
    Enclave and Face ID are not affected by it.
  - No iCloud account.
  - Guided Access, to pin the app.

  The app's settings show a checklist.

## Wallets and accounts

- **Wallets.** Each recovery phrase, imported private key or phone-only key is a wallet with
  its own accounts. The wallet name at the top of the home screen switches between them; Manage Wallets adds new ones.
  The same secret cannot be added twice.
- **Quantum-safe accounts.** A recovery phrase gives two accounts at once: **Account 1**
  (ed25519) and **Quantum-safe account 1** (ML-DSA-65), both at `m/44'/397'/0'/0'/1'`, in the two
  trees NEP-649 describes (iOS 26, which brought ML-DSA to CryptoKit, is needed to derive the
  second). A new wallet and a restored one alike; other NEP-649 wallets find the same keys from the
  same phrase. The phrase backs both up, and the ML-DSA-65 key signs in software like an ed25519
  key does (the seed unlocked for one signature). A quantum-safe account's address is the key's
  universal account id (NEP-655): `0u` and 52 Crockford base32 symbols of the SHA3-256 of a
  key-only state init naming the key's handle. Sending NEAR to that address creates the account;
  the first transaction the key signs, a `UniversalStateInit` from the account to itself (the
  near-connect executor sends it before the first request, as "Activate account"), activates it.
  The public key can also be added to an existing account as an access key: mainnet accepts
  ML-DSA-65 keys (protocol 85 and later); universal accounts need protocol 88, on testnet now.
  **Add account** asks for the type, Quantum-safe (recommended) or Classic. Any valid phrase
  recovers its quantum-safe keys, but one of fewer than 18 words caps them below ML-DSA-65's own
  strength (NEP-649), which the screen says; the app generates 24 words. NEP-649's short default
  path, `m/44'/397'/0'`, has 3 levels, which the Ledger protocol can't address (as for ed25519):
  import that key's seed instead.
- **Phone-only key** (Add wallet › Advanced; iOS 26): an ML-DSA-65 key the Secure Enclave
  makes and keeps, for people who want a key that never exists outside the chip. It can't have a
  recovery phrase: the Secure Enclave generates its keys itself and imports none, so a key derived
  from a phrase can only be held the way the phrase's other keys are (wrapped by an enclave key,
  unlocked for one signature). A wallet of its own, a single quantum-safe account that answers
  every ML-DSA-65 path; lost with the phone, which the app says before creating or removing one.
  Quantum-safe accounts show their number on a rounded square, classic ones on a circle, so
  Account 1 and Quantum-safe account 1 don't look alike.
- **Which wallet answers.** A computer asking for a public key gets the **active** wallet's.
  Signing requests name the key that must sign, so they go to the wallet that owns that key,
  whichever is active. A dapp connected earlier to another wallet keeps working, and the approval
  screen says which wallet signs.
- A recovery phrase starts with **Account 1** (`m/44'/397'/0'/0'/1'`, the Ledger default).
  **Add account** derives the next unused number after Face ID. **Custom derivation path** (under
  Advanced) accepts any 5-level hardened path.
- A host may ask for a path that is not in the list yet. The approval screen then says "New on
  this phone", and the account is added once you approve.
- The computer names the account, so another one is chosen there: the connect screen's **Account
  number** is N for Account N. An account's page on the phone shows its number, and How to connect
  has the steps under **Connect a different account**.
- **Remove from list** hides an account and forgets its cached public key, so hosts must ask
  again. The key itself is still derivable from the phrase; adding the same number brings it back.
- An imported private key is a single account and answers every path. `ed25519:…` (32 or 64
  bytes) is the usual form; `ml-dsa-65:…` with a 32-byte seed imports a quantum-safe key that
  signs in software (CryptoKit, iOS 26), wrapped and unlocked like an ed25519 secret, not held by
  the Secure Enclave as a phone-only key is.
- To use Account N from near-cli-rs, pass `--seed-phrase-hd-path "44'/397'/0'/0'/N'"`.
- **Named accounts.** "NEAR name" on the account screen sets the named account the key
  controls. Names seen in approved requests are offered as suggestions to confirm with one tap:
  named accounts that signed with the key, and accounts created with it (CreateAccount + AddKey
  on a subaccount of the signer, or `create_account` on the `near` / `testnet` registrar). They
  are never applied automatically, because an app can send a request in any account's name and
  the offline phone cannot check it. "Nickname" is the label kept on this phone ("Account 1").

## Readable requests

Requests that hand over control of an account or end it are **critical risks** (`CriticalRisk`):
adding a full-access key (or full-access gas key), deleting the account, and replacing its contract
code. They are found in the decoded actions, not in warning text.
The approval screen puts them in white on red above everything else, makes Reject the prominent
button, and approves only after a two-second hold on a red button (with the Face ID symbol, as on
Approve), and a line above the buttons says why; VoiceOver, Switch Control and keyboards get a
button that asks again instead. Keys and code of an account the same request creates are ordinary
warnings, and so are the actions of a meta-transaction the phone only relays.

Adding a key to NEAR Intents is part of signing in to apps such as near.com, so it gets a calm
notice under the summary, not a warning. The notice is there wherever the call stands in a batch,
and also when its arguments can't be read. Publishing a global contract gets neither: its storage
fee (1 NEAR per 10 kB, burned) is shown as a field.

A batch that includes a plain NEAR transfer warns how much it sends, before the other deposits,
and the total attached NEAR leads the list of actions.

An account that isn't on the phone, and that no approved transfer in the history went to, is marked
"New recipient" when a request moves tokens to it: by transfer or withdrawal, by a deposit credited
to it, or in a batch or a message with several intents. Rejected and failed requests don't count, so a
computer can't make a stranger look familiar by asking. The history is all the phone knows: after
it is deleted, every recipient is new again.

The core recognizes these operations and gives the app a summary: the approval screen says it as a
sentence, with the remaining facts on a card. It shows the warnings first, then the summary and anything the request does besides it
(such as a storage deposit paid first, under "Also in this request"); every field, including the
generic per-action ones, is one tap away under "Details", so nothing is hidden. Memos on the card
are cut at four lines, so a long one can't push the rest out of view.

| Operation | Recognized calls | Card |
|---|---|---|
| NEAR transfer | a single `Transfer` action (also in a meta-transaction) | amount with NEAR icon, recipient and its kind, "your account" when it is one of the phone's own |
| Token transfer (NEP-141) | `ft_transfer`, `ft_transfer_call` (with an optional `storage_deposit` first) | amount with token icon, recipient, memo, and the `msg` of a transfer call |
| Wrapped NEAR | `near_deposit`, `near_withdraw` on `wrap.near` / `wrap.testnet` | wrap or unwrap amount |
| NEAR Intents deposit | `ft_transfer_call` to `intents.near` or `intents.far` (also after `near_deposit`) | amount, credited account |
| NEAR Intents on chain | `ft_withdraw`, `mt_transfer`, `add_public_key`, `remove_public_key` on `intents.near` or `intents.far` | withdrawal, transfer, key change |
| NEAR Intents signed message | NEP-413 message with `signer_id`, `deadline`, `intents` (`token_diff`, `transfer`, `ft_withdraw`, `native_withdraw`, key changes; others shown raw) | swap (you pay / to receive), the rate between two known tokens to compare with the website's ("≈" when rounded), deadline in the phone's time zone with the time left (as sent when it isn't a plain UTC time; the exact value is under Details); with no intents, "Sign in to NEAR Intents" (apps use it to check you control the account) |
| Sputnik DAO | `add_proposal` (every v2 proposal kind, function-call payloads decoded) and `act_proposal` (votes, finalize) | DAO, what the proposal does (amounts, recipients, calls with their arguments), description, bond, vote. The sentence reads "Propose … in …" or "Vote Approve on Proposal #12 in …"; the card under it is "The proposal", or for a vote "What the website says it does": the vote itself carries only a number, so that card is marked unverified (tap the mark for why) |
| Activate universal account | a transaction from a `0u…` account to itself whose first action is a key-only `UniversalStateInit` deriving to that id (the first transaction of a quantum-safe account) | the account id, the key it is created with and its type; any later action is listed next to the card |

A `UniversalStateInit` anywhere else shows the id its bytes derive to and flags a receiver that
doesn't match (the network rejects it); bytes that don't decode are reported with their size,
never summarized. Transfer cards show the recipient's full account id, implicit ids (64 hex
characters, `0x…` or `0u…`) included. NEAR sent with a plain transfer, and tokens sent with
`ft_transfer`, get a warning when the recipient is a known token contract or `intents.near` (a
plain transfer doesn't run the contract's code, so nobody is credited), the sender itself, an
account name from the other network, or not a valid account name.

`intents.far` is NEAR Intents on the FAR chain (the contract's `far` build). Its tokens are
internal ones, `imt:<issuer>:<name>`, minted inside NEAR Intents by `issuer`. One named after a
listed token (`imt:…:nep141:wrap.near`) is shown with that token's symbol and decimals. Anyone can
mint a token under any name, so unless the issuer is in `TokenRegistry.trustedIssuers` (FAR's own,
`51e8f94d…7cbe`) the card names it in full and a warning asks to check it.

Warnings are kept for what needs a decision: unusual amounts, recipients that lose funds, keys
that get full access, tokens that can't be taken at face value. How a request works (a relayer
submits a meta-transaction, a DAO calls a contract when a proposal passes) is not a warning, and
the 1 yoctoNEAR confirmation deposit many contracts require reads "1 yoctoNEAR", in normal-size
text. Titles shorten implicit account ids (`5bb0a9…8123ca`); the card shows them in full. A
meta-transaction reads like any other request; a "Relayed" badge next to the network marks it,
and tapping it explains that an app sends it and pays the network fee.

Large requests arrive slowly over Bluetooth (a 1 MB deployment is thousands of APDUs). Once a
request passes 8 KB, a "Receiving a request" card shows the bytes received, speed, time left and
a Cancel button. The total is known early for deployments: the transaction carries the code
length before the code (`TransactionSizeProbe`). Cancel refuses the next chunk with `6985`, which
stops the host, and the cancellation is recorded in the history.

Contract deployments never show the code itself: they show its size, the code hash (base58
sha256, the `code_hash` explorers display, so it can be compared with the expected build) and
whether it is a WebAssembly module. History keeps the raw request but previews only its start.

Token symbols and decimals come only from a built-in list (`Near/Tokens.swift`), because a host
could lie about a token and its metadata cannot be fetched offline. Every entry was checked
against the contract's `ft_metadata` on mainnet. Unknown tokens show their amount in the smallest
units with a warning. `scripts/gen-token-icons.mjs` renders the icons from the same on-chain
metadata into the asset catalog.

The list also has USDC and USDT from other chains as NEAR Intents holds them: NEP-141 tokens of
its own bridge (`eth-0xa0b8…eb48.omft.near` is USDC from Ethereum) and NEP-245 tokens of HOT
Bridge (`nep245:v2_1.omni.hot.tg:…`), listed by their full id. They come from the NEAR Intents
app's token list, were checked against `ft_metadata` or `mt_metadata_base_by_token_id`, and use
the USDC and USDT icons. The card names the chain ("USD Coin (Ethereum)").

## Signing history

Every request that reaches the signer is recorded: approved, rejected (including timeouts and
host disconnects), and failed (undecodable payload, key mismatch, failed authentication). Each
entry contains:

- date, account, derivation path
- the connection it came over ("Bluetooth · 3F2A", "Camera")
- signer, receiver, network (inferred from the account names)
- transaction hash (the NEAR tx id), signature, public key
- the raw Borsh payload
- for an approved camera request, the transfer's session number: with the signature or key it
  makes the answer's code again

The details screen decodes the payload again and shows exactly what was on screen at approval
time, in the same order and with the same cards. It also shows a QR code of the explorer link, to open on another device. Public-key exports
appear only for the first export of a path and for rejections. Each row of the list shows the
title on its own line, with the outcome, account and time under it. Deleting one entry doesn't ask:
it leaves the file at once, and Undo at the bottom of the screen puts it back for six seconds (30
with VoiceOver or Switch Control), or until the app is left. Settings › Delete all history asks
first, and can't be undone.

## Testing

### 1. Without a phone (macOS or Linux)

```bash
swift test                    # 168 tests: codecs, near-api-js fixtures, key derivation vectors,
                              # APDU sessions, BLE/TCP framing, wallets, accounts, recognizers
scripts/test-all.sh           # + Python host e2e against the simulator
                              # + near-connect's real Ledger executor over emulated BLE (needs node)
```

`near-signer-sim` runs the iOS app's exact signing core as a desktop device:

```bash
swift run near-signer-sim                       # asks y/N in the terminal for every request
swift run near-signer-sim --auto-approve --history /tmp/h.json
swift run near-signer-sim --seed-phrase "…"     # default: the public BIP-39 test phrase (test only!)
swift run near-signer-sim pubkey --key-type ml-dsa-65   # the phrase's quantum-safe account 1 (ml-dsa-65:…)
swift run near-signer-sim history --history /tmp/h.json
```

The simulator derives both trees from its phrase exactly as the phone does: a host that sets the
ML-DSA-65 flag (P1 bit `40` over TCP, instruction bit `40` through `optical`) gets the ML-DSA-65 key
and 3309-byte signatures; `--key-type ml-dsa-65` picks that tree for `pubkey` and `optical-frames`.
Its quantum-safe account 1 is `0u93dqa2195458tvcqrytek0769bzh748ky9ej02ctp52zm628c8wg`.
`--secret-key ml-dsa-65:<base58 seed>` holds a single imported key instead.

In a second terminal:

```bash
python3 host/python/near_signer_host.py pubkey
python3 host/python/near_signer_host.py sign-tx <base64 unsigned transaction>
python3 host/python/near_signer_host.py sign-message --message hi --recipient app.near
python3 host/python/near_signer_host.py --quantum pubkey      # the quantum-safe key at the same path: ml-dsa-65:… and its 0u… id
```

`--quantum` asks for the ML-DSA-65 key of the phrase's NEP-649 tree at the same path (P1 bit `40`
on get public key and on every signing chunk); `--path` picks the path in either tree (default
`m/44'/397'/0'/0'/1'`), and `sign-tx` and `sign-delegate` take the tree of the key the transaction
or delegate action names on their own. `pubkey` prints the key and its account: the hex implicit id
of an ed25519 key, the universal `0u…` id of an ML-DSA-65 key (computed with `hashlib.sha3_256`). An
ML-DSA-65 signature comes back as `ml-dsa-65:…` with `verified: false` and a note, since the
standard library has no ML-DSA; ed25519 signatures are verified as before. A key of the other type
than the one asked for is refused.

The camera transfer has the same split. `host/optical/` holds the computer's side in plain
JavaScript with no npm dependencies: `optical.mjs` (the codec), `near-signer-qr.mjs` (a terminal
CLI that animates the codes with block characters and takes the typed answer; `--frames-out`
prints the frames for tests), `index.html` (a browser demo that also reads the phone's answer
with the computer's camera or from a photo) and the near-connect executor, bundled into
`near-signer-qr-executor.js` by `scripts/build-optical-executor.mjs` together with
`near-signer-qr-camera.html`, the camera page (CI rebuilds both and fails if the committed files
differ). near-connect runs the executor in a sandboxed iframe whose opaque origin gets no camera
from the browser, so the executor opens the camera page in a window of its own, through
near-connect's `window.selector.open` (the manifest's `allowsOpen`), and near-connect relays the
answer the page reads back into the executor; on a phone or tablet the executor takes a photo in
place instead, through the file chooser, which needs no permission. The browser reads the answer
code with its `BarcodeDetector` where that knows QR codes (Chrome, Edge, Android) and with the
vendored jsQR elsewhere (Safari, Firefox), at several contrasts, since a webcam washes out a bright
screen. A quantum-safe key's answer is a loop of `NSR1:`
frames: the camera page and the browser demo collect them (the status counts, "Reading the
answer: 2 of 12") and hand over the whole answer once; a photo holds one frame at best and is
turned down (use the camera, or paste the text). The terminal CLI prints `ml-dsa-65:` keys with
their `accountId` (the universal account), takes the pasted answer or a loop's frame texts line by
line, and reports `verified: false` with a note for an ML-DSA-65 signature (Node's crypto has no
ML-DSA); `signedTransaction` carries the signature with its key type. It takes `--key-type
ml-dsa-65` (default ed25519) for `pubkey`, `sign-tx`, `sign-message` and `sign-delegate`; `sign-tx`
and `sign-delegate` default to the type of the key the payload names and refuse a `--key-type` that
contradicts it, and `verify` checks the answer is of the type asked for.
In `host/optical`, `npm test` runs its unit tests, `npm run lint`
ESLint and `npm run build` the bundle (the package has dev dependencies only), and
`scripts/make-deploy-tx.mjs` writes the 300 KB deployment the suite sends compressed.
`host/optical/browser-test/` drives the page, the test dapp and the executor in a headless
Chromium with Playwright, reading the codes back from the canvas, letting `near-signer-sim`
answer as the phone and returning its answer typed, through the camera page (a fake camera stream)
and as a photo through the file chooser, and over Bluetooth through a fake `navigator.bluetooth`
that relays to `near-signer-sim --ble-packets` (`test-dapp-ble.mjs`); it needs a browser, so it isn't in CI (how to run it is in
its `lib.mjs`). `test-answer-loop.mjs` reads a quantum-safe key's loop of answer codes through
the demo page's camera and the executor's camera page; `test-dapp-pq.mjs`
takes the simulator's quantum-safe account through the dapp on testnet (its universal account,
the first deposit from `thi3.testnet`, the activation and a transfer). `host/rust/near-signer-qr/` is the third implementation, a Rust crate for near-cli-rs and
other Rust tools (published on crates.io as `near-signer-qr`), with a `near-signer-qr` binary that takes the same commands and options
(`cargo run --manifest-path host/rust/near-signer-qr/Cargo.toml -- sign-tx --tx <base64>`); its
frames are identical to the JavaScript sender's (for uncompressed payloads: the two DEFLATE
implementations may pack the same bytes differently), and `cargo test` in the crate runs its unit
tests. The crate types answers by length (`Response::result_kind`, `public_key_bytes`,
`signature_bytes`), collects `NSR1:` answer frames (`Receiver::with_prefix`), derives ML-DSA-65
handles and universal account ids (`ml_dsa_65_handle`, `key_only_state_init`,
`universal_account_id`, `account_id`) and verifies both signature types (`verify_signature`, with
the `ml-dsa` crate); `tests/ml-dsa-65-vector.json` holds a key, transaction and signature made
with near-api-js 7.3.1. A request names the phrase's tree with `Request::key_type`
(`with_key_type(KeyType::MlDsa65)` sets bit `0x40` of the instruction byte: `44` asks for the
ML-DSA-65 public key, `C2` is a compressed ML-DSA-65 transaction). The binary takes `--key-type
ml-dsa-65` for `pubkey` and the `sign-*` commands, and `sign-tx` and `sign-delegate` default to the
type of the key the payload names. `cargo test` also checks NEP-645 1.0.1's secret-key example and
NEP-649's vectors with the `ml-dsa` crate's `KeyGen_internal`. `near-signer-sim optical` is the phone's side without a camera, so the
two ends can be tested together:

```bash
node host/optical/near-signer-qr.mjs sign-tx --tx <base64> --frames-out 400 --loss 0.3 --shuffle --session-id 0badcafe \
    | swift run near-signer-sim optical --auto-approve        # prints the response code
node host/optical/near-signer-qr.mjs verify --response <code> --session-id 0badcafe --tx <base64>
node host/optical/near-signer-qr.mjs sign-tx --tx <base64>     # for real: shows the codes, asks for the answer
```

### 2. In Xcode with the iOS Simulator

1. Open `iOS/NearSigner.xcodeproj` (Xcode 26 or newer). Xcode resolves the local `NearSignerCore`
   package automatically. The app runs on iOS 17 and later; on iOS 26 and later, its floating
   buttons, bottom bars and alert cards use Liquid Glass, and quantum-safe accounts become
   available (below iOS 26 they are grayed out with the reason).
   If your Xcode refuses the project, run `brew install xcodegen && cd iOS && xcodegen generate`
   instead.
2. Choose an iPhone simulator and press Run (⌘R). No signing team is needed for the Simulator.
3. In the app, choose **Restore with a recovery phrase** and paste the BIP-39 test phrase
   `abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about`.
   Without a Secure Enclave the Simulator stores keys in the plain keychain, so use test keys only.
   (**Create a new wallet** walks through the backup check: three words to pick.)
4. In the Simulator menu choose **Features › Face ID › Enrolled**. When a Face ID prompt appears,
   choose **Features › Face ID › Matching Face**.
5. Try the UI on its own: **Home › Simulate a request** (Debug builds only) sends a USDC
   transfer, a NEAR Intents swap, a DAO proposal, a DAO vote, a NEAR transfer or a
   full-access key.
   **Add account** creates Account 2. **Features › Toggle Appearance** (⇧⌘A) switches the
   Simulator between light and dark; Settings › Appearance overrides it inside the app.
6. Drive it from the Mac. The Simulator has no Bluetooth, so Simulator builds listen on
   `127.0.0.1:9999` (with Ledger Mode on, the home screen shows "Simulator mode"):

   ```bash
   python3 host/python/near_signer_host.py pubkey
   # ed25519:EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz for the test phrase
   python3 host/python/near_signer_host.py sign-tx "$(python3 -c 'import json;print(json.load(open("host/python/test_fixtures.json"))["transfer"]["borsh"])')"
   python3 host/python/near_signer_host.py --path "m/44'/397'/0'/0'/3'" pubkey
   # a path the app does not know yet: approve it and Account 3 appears
   ```

   The approval screen opens in the Simulator. Approve it, then confirm Face ID. The signed
   transaction is printed on the Mac, and the entry appears under **History**.
7. Core tests: run `swift test` in the repository root on the Mac. On macOS this uses CryptoKit,
   like the app does. In Xcode, open `Package.swift`, select the `NearSigner-Package` scheme and
   "My Mac", and press ⌘U.

### 3. On a real iPhone

1. In Xcode, open target **NearSigner › Signing & Capabilities**. Pick your team and change the
   bundle id from `com.example.near-signer` to something unique.
2. Turn on Developer Mode on the phone (**Settings › Privacy & Security**), then run the app from
   Xcode. The phone must have a passcode.
3. Create or restore a wallet. For Bluetooth, turn on Ledger Mode in How to connect or Settings ›
   Connection (it is off until then) and keep the app open: Bluetooth stops in the background.

**Bluetooth with near-cli-rs** (macOS: allow Bluetooth for your terminal app when asked):

```bash
near tokens alice.testnet send-near bob.testnet '0.1 NEAR' network-config testnet \
  sign-with-ledger --seed-phrase-hd-path "44'/397'/0'/0'/1'" bluetooth send
```

What happens:

- The phone shows a pairing request the first time. Accept it.
- Accept the one-time "Share Account 1?" prompt.
- Review the transaction and tap **Approve**.

For Account 2, use `--seed-phrase-hd-path "44'/397'/0'/0'/2'"`.

The phone advertises as a Ledger Nano X. near-cli-rs has no device chooser: it scans for about a
second and connects to the first Ledger-like device in the list, in an order set by the
computer's Bluetooth stack. With several phones running NEAR Signer, or a real Nano X nearby,
keep only one advertising: the app stops Bluetooth in the background, or turn Ledger Mode off.
Browsers (near-connect) show a chooser instead.

**Bluetooth with a near-connect dapp**:

1. Open the dapp in Chrome or Edge on a computer.
2. Choose the **Ledger** wallet, then **Bluetooth**, then **NEAR Signer** in the browser's device
   chooser (classic accounts only: Ledger wallets read 32-byte keys). The **NEAR Signer** wallet
   goes through the camera only; quantum-safe accounts use it.

**Any other tool** can go through `near-signer-host --ble` (`pip install bleak`), for example
with a transaction prepared offline by near-cli-rs:

```bash
near --offline tokens alice.testnet send-near bob.testnet '0.1 NEAR' network-config testnet \
  sign-later --signer-public-key ed25519:… --nonce <access key nonce + 1> --block-hash <recent block hash> display
python3 host/python/near_signer_host.py --ble sign-tx "<base64 printed by near-cli-rs>"
near transaction send-signed-transaction '<signed base64>' network-config testnet send
```

**Without Bluetooth (camera)**, with the same offline-prepared transaction:

```bash
node host/optical/near-signer-qr.mjs sign-tx --tx "<base64 printed by near-cli-rs>"
```

The terminal shows a request that fits one code as one still code, and a larger one as a loop of
codes, as many side by side as the window is wide (never more than there are pieces). The window's
height sets the speed: each code holds what fits above the prompt, from 50 bytes in 26 rows to
1 200 bytes in 68, at 20 frames a second, so a 46-row window moves up to 16 KB/s with two codes
side by side and a zoomed-out 68-row window up to 24 KB/s with one (48 KB/s with two, which
takes 244 columns). Contract code travels compressed (two to three times smaller). A transaction
is one code; a 300 KB contract is 100–150 KB on the wire, 8–10 s in a 46-row window and 3–6 s
zoomed out (⌘-), when the phone keeps up. `NEAR_SIGNER_QR_FPS` (1–30) sets another rate, for a
terminal or a phone that can't keep up, or to try a faster one. The
codes follow the window: a resize or a font change while they are up re-lays them out, and a change
of height re-cuts the request (the phone starts over). The browser page and the near-connect
executor pick the bytes per code from the width they have, about 4 pixels a module, keep a small
request's code small, and the executor follows its width too: near-connect's window gives it 500
bytes a code, up to 10 KB/s, with the recipient and the buttons still in sight around the code. On the phone, tap **Scan Code** on the
home screen and point the camera at them; the request appears, review it and tap **Approve**. The phone then
shows one QR code with the signature: hold it up to the computer's camera if the tool offers one,
or type or paste the letters shown under it at the prompt below the codes (case and spaces don't
matter). A phone that isn't in Airplane Mode can also **Copy code** and
paste it on a Mac through Universal Clipboard. The tool prints the signature and, as `signedTransaction`,
the signed transaction for `near transaction send-signed-transaction`. The web page and the near-connect executor in
`host/optical/` do the same in a browser.

**In a near-connect dapp.** Serve the folder (`python3 -m http.server -d host/optical 8080`) and
open http://localhost:8080/dapp.html in Chrome or Edge: a small dapp that registers the executor
as a near-connect debug wallet, with a message to sign, a transfer, and a contract deployment of
30, 120 or 300 KB as a delegate action that is signed and returned but never sent (a request of
many codes); Connect, choose "NEAR Signer": the code comes up alone, with what to do on the
phone. Scan, approve, and Continue, which opens the camera page in a small window (allow pop-ups
for the site if the browser blocks it; a browser in full-screen mode opens a tab); the request goes
on as soon as it reads the code. The page shows the picture in a viewfinder, mirrored for a camera
facing you, outlines a code the moment it reads it, shakes it off when it is not this request's
answer, draws a check mark when the answer went through and closes itself, offers "Try again" when
the camera could not start and "Switch camera" when there is more than one. On a phone or tablet
Continue takes a photo of the code in place. Reading a photo and typing the letters under the code
stay under it, Back brings the code up again, and a code pasted anywhere on the screen counts. The
executor fills in nothing a dapp left out: a message without a 32-byte nonce or a recipient, or an
AddKey without a permission, is refused rather than signed with zeros or as a full-access key. It
checks every ed25519 signature with the browser's WebCrypto and refuses to go on in a browser
without it. Any other dapp
built on near-connect takes the same executor through the wallet list's Settings (the gear): paste
the manifest from the top of `host/optical/executor/main.js`, with an executor URL the dapp can
fetch and the camera page served next to it as HTML (a host such as GitHub Pages, or a local server
that sends CORS headers; GitHub's raw URLs serve the page as text), and Add. http://localhost:8080/
is the standalone page, which reads the phone's answer with the computer's camera in place, or from
a photo. The connect screen offers two account types: Quantum-safe (recommended, the default for a
new connection; ML-DSA-65, its address starts with `0u`) and Classic (ed25519). Below them, the
account number picks Account N on the phone (1 by default) by writing its derivation path
(`44'/397'/0'/0'/N'`), which Advanced shows and lets you replace with a custom one. Both types use
the same path: the type chooses which of the phone's two keys at that path answers, and every later request for the connected account
names its key's type (instruction bit `40`, P1 bit `40` over Bluetooth). The standalone page has
the same choice, which follows a pasted transaction or delegate action to the type of the key it
names. A quantum-safe account's list entry is
its universal account, "Quantum-safe account of this key". Before that account's first
transaction or delegate action the executor looks it up. On mainnet, one that does not exist yet
or is funded but not activated is first created and activated for free by the account sponsor
contract on `helper.trezu.near` ([near-account-sponsor](https://github.com/NEAR-DevHub/near-account-sponsor)):
`create_universal_account` with the account's key-only state init, signed with a public
function-call key that can call only that method, 30 TGas (about 10 burnt), no deposit. When the
sponsor can't (testnet, its rate limit, a network error), one that does not
exist yet asks for its first deposit (the address to copy, then "I've sent it"); one funded
but not activated gets one more request from the phone, "Activate the account" (signer and
receiver the account, one key-only `UniversalStateInit`, nonce `bootstrap_nonce + 1`). The app's
request follows once the key is on the chain. The executor trusts ML-DSA-65 signatures (WebCrypto has none); the
network verifies them. In a browser with Web Bluetooth (Chrome, Edge) each request screen also
offers Bluetooth ("Use Bluetooth instead", and back with "Use the camera instead"): the request
goes to the phone's Ledger Mode over the Ledger protocol (see "Protocol"), with P1's bit `0x40`
for a quantum-safe key, and the answer comes back the same way, with no code to scan. "Connect
over Bluetooth" opens the browser's device chooser; the link stays up for the rest of the flow
and closes when it ends, and the way the last request went is the one the next starts with. Its screens fit the 417 × 556 pixels near-connect gives a sandboxed
wallet on a computer (and its bottom sheet on a phone). Each call is one flow, its steps counted
across all its screens ("Step 2 of 4", over one bar per step): a choice on the computer is one
step, and each request to the phone two, its codes ("Scan this code with NEAR Signer", "Check the
details there, then approve") and the phone's answer. Sign-in is four: the account type, the two
of the address, and the account; a sign-in with a message six; a batch of transactions or
delegate actions two per item; an account that needs a deposit or an activation adds its steps
when that turns out. The account screen lists the accounts FastNEAR's index gives for the key and
the key's own account, the first one chosen, and its button names the account it connects
("Continue as …"); typing an account in is folded away under "My account isn't listed", and open
with a note when the index can't be reached. A request that went through ends on a check mark,
then the next step or the window closing, and one the phone refused on what happened in plain
words and Close. The manifest's `permissions` need
`storage`, `allowsOpen` and `bluetooth` (without it the device chooser is refused, and the
executor says so and offers the camera).

### 4. Continuous integration and formatting

GitHub Actions runs on every push to `main` or `master` and on every pull request
(`.github/workflows/ci.yml`):

| Job | What it does |
|---|---|
| Format and lint | `scripts/format.sh --check` |
| Fixtures match near-api-js | `scripts/regenerate-fixtures.sh`, then fails if the committed fixtures differ |
| Camera-transfer JavaScript | in `host/optical`: `npm ci`, `npm run lint` (ESLint), `npm test`, `npm run build`, then fails if the committed executor bundle differs |
| Rust camera-transfer crate | `cargo fmt --check`, `clippy -D warnings`, `cargo test`, `cargo publish --dry-run`, a build on the crate's minimum Rust, and the JavaScript sender piped into the Rust receiver (and the same frames from both) |
| Test (Linux) | `scripts/test-all.sh` in the `swift:6.3-noble` container (swift-crypto) |
| Test (macOS) | `scripts/test-all.sh` on macOS 26 (CryptoKit) |
| Build iOS app | `xcodebuild` for the iOS Simulator (Debug) and for iPhone (Release, unsigned) |

The workflows pin every action to a commit, and Dependabot proposes updates once a release is two
weeks old. The app is neither signed nor published: signing needs the developer's own Apple team.

The Rust crate is released with release-plz (`.github/workflows/release-plz.yml`, settings in
`release-plz.toml`), as near-cli-rs and the other near crates are. On every push to `main` it
opens or updates a `chore: release` pull request that bumps the crate's version and writes
`host/rust/near-signer-qr/CHANGELOG.md` from the conventional commits that touch the crate.
Merging that pull request publishes the crate to crates.io and tags the commit
`near-signer-qr-v<version>`; no other push publishes anything. It uses the organization secrets
`CARGO_REGISTRY_TOKEN` (crates.io, as `nearprotocol-ci`) and `NEARPROTOCOL_CI_PR_ACCESS` (opens
the pull request so that CI runs on it), and fails with a message naming a missing one.

Claude reviews each pull request when it's opened or marked ready for review, and again when a
maintainer comments `@claude review` (`.github/workflows/claude-pr-review.yml`, with the
instructions in `.github/prompts/pr-review.prompt.md`). It needs the `ANTHROPIC_API` secret and
fails with a message naming it when the secret is missing. It skips pull requests from forks, and
Dependabot's until a maintainer asks (Dependabot runs get no Actions secrets).

Formatting is checked, so run the formatter before committing:

```bash
brew install swiftformat ruff shellcheck node    # once
scripts/format.sh                                # format in place
scripts/format.sh --check                        # what CI runs: change nothing, fail on differences
```

It runs SwiftFormat on Swift (`.swiftformat`: layout and whitespace only, so the code keeps its own
idioms), Ruff on Python (`ruff.toml`), Prettier on JavaScript (`.prettierrc.json`) and ShellCheck on
the shell scripts. CI uses SwiftFormat 0.64.7, Ruff 0.17.6 and Prettier 3.10.1; other versions can
format a few lines differently. `.editorconfig` gives editors, Xcode included, the same basics.

## Key derivation notes

- Seed phrases use SLIP-10 ed25519, the same as a Ledger. The host chooses the path, and the
  NEAR Ledger protocol always sends 5 hardened levels. The default is `m/44'/397'/0'/0'/1'`.
- near-cli-rs's own seed-phrase default, `m/44'/397'/0'`, has 3 levels and cannot be requested
  over the Ledger protocol. For such an account, do one of the following:
  - Import its `ed25519:…` private key. A single imported key signs for every path.
  - Add the device's key to the account.
- Both derivations are verified against `near-seed-phrase` in the tests.

## What was verified, and what was not

Verified on Linux (Swift 6.2 + swift-crypto):

- **Swift unit tests.** All 168 pass (the latest run was on macOS). Encodings match near-api-js byte for byte; delegate and
  NEP-413 digests match; BIP-39, SLIP-10 and near-seed-phrase keys match.
- **Python e2e tests.** All 20 pass, including fast mode over TCP and emulated BLE (checked on the wire). They check signed transactions byte for byte against near-api-js, and that the quantum-safe path signs a transaction, a delegate action and a message with ML-DSA-65 over the Ledger protocol; the universal account id and key handle match nearcore's and near-api-js's vectors.
- **near-connect.** The real near-connect Ledger executor (fetched from GitHub) completed MTU
  negotiation, get version, get public key, transaction signing and NEP-413 signing over the
  emulated BLE link. The NEAR Signer executor's own Bluetooth transport passes its 5 tests against
  the simulator's BLE packets: framing, chunking, status words, and classic and quantum-safe keys
  and signatures.
- **near-cli-rs 0.30.1.** Its `sign-later` output was signed through the host CLI and the
  simulator, and `near transaction print-transaction signed` decoded the result with the same hash.
- **Camera transfer.** The JavaScript and Rust senders' frames, with 30% dropped and the rest
  reordered, reach `near-signer-sim optical`, which signs; the sender checks the answer and
  verifies the signature. A 300 KB contract deployment goes the same way, compressed, with 20%
  loss. The three fountain-code implementations agree frame for frame; 22 Node and 29 Rust
  tests cover the codecs. The simulator's quantum-safe account signs the same way; Node checks
  the answer's shape and the Rust binary verifies the 3309-byte signature.
- **Quantum-safe derivation.** NEP-649's test vectors (its two 24-word vectors at
  `m/44'/397'/0'` and `m/44'/397'/0'/0'/1'`, and the first SLIP-10-shaped one) give the same node
  secrets and public keys in Swift, and NEP-645's secret-key example the same handle.
- **Quantum-safe account on testnet.** The simulator's quantum-safe account 1 went through the
  dapp and the executor against testnet (2.14.0-rc.5, protocol 88): its universal account
  `0u93dqa2195458tvcqrytek0769bzh748ky9ej02ctp52zm628c8wg` was funded with 0.5 NEAR from
  `thi3.testnet`, activated by the phone-signed `UniversalStateInit` transaction, and sent a
  transfer signed with the ML-DSA-65 key; `view_access_key_list` shows the key's
  `ml-dsa-65-hash:` handle as its full-access key. The universal account id and key handle match
  nearcore's test vectors in Swift, JavaScript, Rust and Python.

Not verified, because there was no Mac or iPhone:

- The Secure Enclave's ML-DSA-65 signatures (iOS 26) on chain: the simulator signs with
  swift-crypto, which is the same pure FIPS 204 with an empty context nearcore verifies, but a
  real phone has not signed a testnet transaction yet.

- Compiling the iOS app target in Xcode. Every app file, SwiftUI included, was type-checked
  against hand-written stand-ins for SwiftUI, UIKit, CoreBluetooth and the other Apple frameworks,
  for both device and Simulator builds. The real SDK may still disagree on details.
- How the screens look, in light and dark mode.
- Bluetooth radio behaviour, including pairing with macOS, Linux and Windows hosts.
- The camera: how fast an iPhone reads the codes from a screen or a terminal, and the browser's
  reading of the phone's answer from a real camera or photo (the browser tests use drawn images).

## License

MIT, see [LICENSE](LICENSE). The NEAR logo and the token logos belong to their owners and aren't
covered by it.
