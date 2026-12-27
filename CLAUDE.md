# NEAR Signer

An iPhone app that acts as a NEAR hardware wallet: it emulates a Ledger Nano X running the NEAR app
over Bluetooth, so near-connect, near-cli-rs and Ledger Live use it unchanged. README.md documents
the protocol, the security model and every recognized request; read the relevant section before
changing behavior.

## Layout

- `Sources/NearSignerCore/`: all protocol, decoding, display and signing logic. Platform
  independent (iOS, macOS, Linux): no UIKit, SwiftUI or CoreBluetooth. Crypto comes from
  `Crypto/CryptoImport.swift` (CryptoKit on Apple platforms, swift-crypto on Linux).
- `Sources/near-signer-sim/`: the core as a desktop "device" over TCP, used by the host tests.
- `iOS/NearSigner/`: the app (SwiftUI, Secure Enclave key vault, CoreBluetooth peripheral).
- `host/python/`: `near-signer-host` CLI and end-to-end tests. Standard library only (`bleak` for
  Bluetooth).
- `host/compat/`: runs near-connect's real Ledger executor against the simulator.
- The computer side of the camera transfer (QR codes) is in two other repositories:
  near-connect-near-signer (JavaScript: the near-connect executor and its camera page, a terminal
  CLI, a browser page) and near-signer-connector-rs (Rust: the `near-signer-qr` crate for
  command-line tools). The wire format is specified here, in README "Camera transfer"; the three
  implementations must stay byte for byte compatible.

## Commands

- `scripts/test-all.sh`: every test that needs no phone (Swift, Python e2e, near-connect's Ledger
  executor). Needs Swift, python3 and Node.js.
- After a change to the camera transfer, also run `scripts/test-sim.sh` in near-connect-near-signer
  and `scripts/test-interop.sh` in near-signer-connector-rs, with `NEAR_SIGNER_SIM` set to this
  checkout's `.build/debug/near-signer-sim`. CI's `connectors` job runs both, so their names, the
  simulator's options and its output are an interface: see README "Changing the format".
- `scripts/format.sh` formats; `scripts/format.sh --check` is the CI gate (SwiftFormat 0.64.7,
  Ruff 0.17.6, Prettier 3.10.1, ShellCheck).
- `scripts/regenerate-fixtures.sh`: rebuilds `Tests/NearSignerCoreTests/Fixtures.swift` and
  `host/python/test_fixtures.json` from near-api-js. Never edit those files by hand; CI checks
  they match.
- The iOS app builds only on macOS with Xcode 26 (`xcodebuild -project iOS/NearSigner.xcodeproj
  -scheme NearSigner`). On Linux, only the core and the host tools can be built and tested.

## Rules

- Whatever the host sends is untrusted. Every string shown passes through `NearFormat.visible`
  (`RequestDisplay.sanitized()`, `Highlight.sanitized()`); a new displayed field must too.
- Recognizers build a summary card only when every value parses exactly as the contract reads it;
  otherwise they return nil and the raw request is shown. Never guess, never hide a field.
- The phone signs only bytes it decoded, displayed, and re-encoded to the identical bytes. Unknown
  actions are refused, never blind-signed.
- Keys are ed25519 or ML-DSA-65. A phrase holds both as two trees at the same paths (SLIP-10
  `ed25519 seed`, NEP-649 `ML-DSA-65 seed`); `BIP32Path.keyType` names the tree, and requests
  carry it (P1 bit `0x40` in APDUs, instruction bit `0x40` in camera messages). A single imported
  key or Secure Enclave key answers its own tree only (`B00B` otherwise). Raw keys and signatures
  are typed by length (32/1952, 64/3309). Answers longer than one QR code go as `NSR1:` frames.
  NEP-649's vectors are in `QuantumKeyTests`. See README "Key types", "Wallets and accounts" and
  "Answer frames" before changing any of it.
- The Bluetooth and APDU behavior must stay compatible with near-connect, near-ledger-rs and Ledger
  Live (see README "Protocol"); check them before changing framing or status words.
- A security fix gets a regression test in `Tests/NearSignerCoreTests/AuditRegressionTests.swift`.
- `iOS/NearSigner/` is a synchronized folder: new files are picked up without editing
  `project.pbxproj`. A build setting changed there must also change in `iOS/project.yml`
  (XcodeGen fallback).
- README.md describes the current behavior only: update the section a change affects, in the
  present tense, and the test counts it states. No changelogs or audit write-ups.
