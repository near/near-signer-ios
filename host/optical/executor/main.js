// NEAR Signer executor for near-connect: the request goes to the phone as a loop of QR codes and
// the answer comes back as one QR code, or as a loop of codes when it is longer than one holds
// (see README.md "Camera transfer"). That needs no radio: the phone's camera is the only input, and
// a camera on this side (live, or a photo taken in place on a phone or tablet), or typing, the way
// back. In a browser with Web Bluetooth (Chrome, Edge) every request can go over Bluetooth
// instead, to the phone's Ledger Mode (README.md "Protocol", ble.js here): each request screen
// offers the other way, and the way taken is remembered for the next request.
//
// The phone's key is ed25519 or ML-DSA-65 (post-quantum, NEP-645), chosen by the connect
// screen's account type. Both are keys of the phone's recovery phrase at the same derivation path,
// in two trees (NEP-649), so every request names the tree: the camera message's instruction bit
// 0x40, P1's bit 0x40 over Bluetooth. A connected account keeps its type in its public key's
// prefix, and every later request for it follows that key, not the control; the answers are typed
// by their length. An ML-DSA-65 key's own
// account is a universal account (NEP-655), "0u…", created by its first deposit: before its first
// transaction or delegate action the executor checks the account. On mainnet it first asks the
// account sponsor (helper.trezu.near, create_universal_account) to create and activate it with the
// phone's key, for free; otherwise, or when the sponsor can't, it asks for the deposit when there
// is none, and has the phone sign the activation transaction when the account is still
// uninitialized (one more request, "Activate the account"), then goes on with the app's request.
//
// This file is the executor's own code. scripts/build-optical-executor.mjs bundles it with the
// codec (optical.mjs, qr.mjs, borsh.mjs), the Bluetooth transport (ble.js) and the vendored QR
// generator into the single file near-connect loads, host/optical/near-signer-qr-executor.js. Its
// manifest entry (the schema of near-connect 0.11; every field below is required by
// `registerDebugWallet`):
//
//   {
//     "id": "near-signer-qr",
//     "name": "NEAR Signer",
//     "icon": "https://<your host>/icon.png",
//     "description": "An iPhone as a hardware wallet, through QR codes or Bluetooth: no USB.",
//     "website": "https://github.com/near/near-signer-ios",
//     "version": "1.0.0",
//     "executor": "https://<your host>/near-signer-qr-executor.js",
//     "type": "sandbox",
//     "platform": {},
//     "features": { "signMessage": true, "signInWithoutAddKey": true, "signInAndSignMessage": true,
//                   "signInWithFunctionCallKey": true, "signAndSendTransaction": true,
//                   "signAndSendTransactions": true, "signDelegateActions": true,
//                   "mainnet": true, "testnet": true },
//     "permissions": { "storage": true, "bluetooth": true,
//                      "allowsOpen": ["https://<your host>/near-signer-qr-camera.html"] }
//   }
//
// `allowsOpen` is the camera page, served next to the executor; without it near-connect refuses
// to open the page and the executor says so, leaving a photo and typing. The host must serve the
// page as HTML (GitHub's raw URLs serve text). `bluetooth` makes near-connect give the iframe
// `allow="bluetooth *"`; without it the browser's device chooser refuses, and the executor says so
// and offers the camera.
//
// near-connect's sandbox gives the iframe no camera: its origin is opaque, and a browser refuses
// getUserMedia there whatever the iframe's `allow` says (Chrome: "Invalid security origin"). So the
// phone's answer is read by the camera page, near-signer-qr-camera.html (built from camera.html and
// camera.js here), which the executor opens in a window of its own through near-connect's
// `window.selector.open`: the manifest's `allowsOpen` names it, and near-connect relays what the
// window posts to its opener back into this iframe. On a phone or tablet the first way is a photo
// taken in place instead: the file chooser needs no permission and opens the camera there. Reading
// a photo and typing the letters under the code stay as the other ways (scan.mjs reads photos).

const STORAGE_ACCOUNTS = "near-signer-qr:accounts";
const STORAGE_PATH = "near-signer-qr:derivationPath";
/// "ml-dsa-65" or "ed25519": the account type chosen at the last connection, which the connect
/// screen starts with.
const STORAGE_KEY_TYPE = "near-signer-qr:keyType";
/// "camera" or "bluetooth": the way the last request went, which the next one starts with.
const STORAGE_TRANSPORT = "near-signer-qr:transport";
const DEFAULT_PATH = "44'/397'/0'/0'/1'";
/// Account N on the phone is the key at this path, in either tree.
const accountPath = (number) => `44'/397'/0'/0'/${number}'`;
/// N of an Account N path, null for any other path (or one that can't be read).
function accountNumber(path) {
    const match = /^(?:m\/)?44['hH]\/397['hH]\/0['hH]\/0['hH]\/([1-9]\d{0,9})['hH]$/.exec(path.trim());
    return match && Number(match[1]) < 2 ** 31 ? Number(match[1]) : null;
}
/// A new connection's account type: quantum-safe, the recommended one.
const DEFAULT_KEY_TYPE = "ml-dsa-65";
const RPC_URLS = { mainnet: "https://free.rpc.fastnear.com", testnet: "https://test.rpc.fastnear.com" };
const ACCOUNT_APIS = { mainnet: "https://api.mainnet.fastnear.com", testnet: "https://api.testnet.fastnear.com" };
const MAX_BLOCK_HEIGHT_INCREMENT = 900n; // about 15 minutes, for delegate actions

const FPS = 20;
/// A code wider than this, in pixels, gets the window to itself, and the steps under it go.
const LARGE_CODE = 260;

// MARK: - Screens

// The look is iOS in dark mode, to match the phone: near-connect's modal is near-black, cards are
// iOS's grouped greys, and the accent is NEAR Signer's green. near-connect gives the executor
// 417 × 556 pixels on a computer (its footer is under that) and a sheet the width of the screen on
// a phone, so every screen fits that box with no scrolling. Screens and their parts move on one
// spring (`--spring`, a CSS linear() curve with a little overshoot where the browser has it, an
// iOS ease-out otherwise); with Reduce Motion they cross-fade instead.
const STYLE = `<style>
  :root { color-scheme: dark; --bg: #0d0d0d; --card: #1c1c1e; --card-2: #2c2c2e; --line: rgba(84, 84, 88, 0.65);
          --text: #fff; --muted: rgba(235, 235, 245, 0.6); --faint: rgba(235, 235, 245, 0.3);
          --accent: #34c796; --accent-ink: #04150f; --danger: #ff453a; --ok: #30d158;
          --ease: cubic-bezier(0.32, 0.72, 0, 1); --spring: var(--ease); }
  @supports (transition-timing-function: linear(0, 1)) {
    :root { --spring: linear(0, 0.009, 0.035 2.1%, 0.141 4.4%, 0.723 12.9%, 0.938 16.7%, 1.017 19.4%, 1.067, 1.089 24.3%, 1.079 26.6%, 1.038 33.3%, 0.997 41%, 0.988 48.1%, 1.001 66.4%, 1); }
  }
  html, body { margin: 0; background: var(--bg); }
  body { color: var(--text); font: 15px/1.4 -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif; -webkit-font-smoothing: antialiased; }
  .panel { max-width: 417px; min-height: 100%; margin: 0 auto; padding: 16px 20px 16px; box-sizing: border-box; display: flex; flex-direction: column; animation: enter 0.5s var(--spring) both; }
  @keyframes enter { from { opacity: 0; transform: translateY(14px) scale(0.98); } }
  .slide-in { animation: slide-in 0.5s var(--spring) both; }
  .slide-back { animation: slide-back 0.5s var(--spring) both; }
  @keyframes slide-in { from { opacity: 0; transform: translateX(28px); } }
  @keyframes slide-back { from { opacity: 0; transform: translateX(-28px); } }
  [hidden] { display: none !important; }

  /* The top line: where the person is, and a way out. */
  .topbar { display: flex; align-items: center; justify-content: space-between; min-height: 30px; }
  .step { color: var(--muted); font-size: 13px; font-weight: 600; letter-spacing: 0.01em; font-variant-numeric: tabular-nums; }
  .pill { font: inherit; font-size: 14px; font-weight: 500; color: var(--text); background: var(--card-2); border: 0; border-radius: 999px; padding: 6px 14px; cursor: pointer; transition: transform 0.3s var(--spring), background 0.2s; }
  .pill:hover { background: #3a3a3c; }
  .pill:active { transform: scale(0.94); }
  .bars { display: flex; gap: 6px; margin: 10px 0 14px; }
  .bars i { flex: 1; height: 4px; border-radius: 2px; background: var(--card-2); overflow: hidden; position: relative; }
  .bars i::after { content: ""; position: absolute; inset: 0; background: var(--accent); border-radius: inherit; transform: scaleX(0); transform-origin: left; transition: transform 0.7s var(--spring); }
  .bars i.on::after { transform: scaleX(1); }
  .bars i.now::after { transform: scaleX(1); animation: breathe 1.6s ease-in-out infinite; }
  @keyframes breathe { 50% { opacity: 0.45; } }

  .header { margin-bottom: 4px; }
  .title { font-size: 22px; line-height: 1.2; font-weight: 700; letter-spacing: -0.01em; margin: 0 0 4px; text-wrap: balance; }
  .subtitle { color: var(--muted); font-size: 14px; margin: 0; overflow-wrap: anywhere; }
  .account-id { display: block; margin-top: 2px; font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 12.5px; color: var(--text); word-break: break-all; }

  /* The request's codes: on white, as a phone's camera wants them. The wrap is as wide as the
     window lets it: its width sets the bytes per code, and so the speed of a long request. */
  .code-wrap { width: 100%; margin: 12px auto 0; }
  .code-card { background: #fff; border-radius: 16px; padding: 6px; width: 100%; margin: 0 auto; box-sizing: border-box; box-shadow: 0 8px 30px rgba(52, 199, 150, 0.12); animation: pop 0.6s var(--spring) both 0.08s; }
  @keyframes pop { from { opacity: 0; transform: scale(0.9); } }
  canvas { width: 100%; aspect-ratio: 1; display: block; border-radius: 10px; }
  .progress { color: var(--muted); font-size: 12px; margin: 6px 0 0; text-align: center; font-variant-numeric: tabular-nums; }
  .progress:empty { display: none; }

  /* A large code (a long request) takes the window. The title moves up beside Cancel, and the bars
     and the steps go, so that the button stays in sight in near-connect's 417 by 556 pixels. */
  .panel:has(#show.large:not([hidden])) { padding-top: 12px; padding-bottom: 12px; }
  .panel:has(#show.large:not([hidden])) .bars { display: none; }
  .panel:has(#show.large:not([hidden])) .step { visibility: hidden; }
  .panel:has(#show.large:not([hidden])) .topbar { position: relative; z-index: 1; }
  .large .header { margin-top: -30px; }
  .large .title { font-size: 18px; line-height: 30px; margin: 0 84px 4px 0; }
  .large .code-wrap { margin-top: 8px; }
  .large .code-card { padding: 0; }
  .large .steps { display: none; }
  .large .actions { display: flex; align-items: center; gap: 4px; margin-top: 10px; }
  .large .actions > * { margin: 0; white-space: nowrap; }
  .large .actions .btn { flex: 1; width: auto; font-size: 15px; padding: 12px 6px; }
  .large .actions .btn-text { flex: none; font-size: 14px; }
  .large .spacer { display: none; }

  /* What to do, as numbered lines. */
  .steps { list-style: none; margin: 14px 0 0; padding: 0; display: flex; flex-direction: column; gap: 10px; }
  .steps li { display: flex; gap: 10px; align-items: flex-start; font-size: 14px; line-height: 1.4; color: var(--muted); text-wrap: pretty; }
  .steps li b { color: var(--text); font-weight: 600; }
  .steps .n { flex: none; width: 22px; height: 22px; border-radius: 50%; background: var(--card-2); color: var(--text); font-size: 12px; font-weight: 700; display: grid; place-items: center; margin-top: -1px; }
  .lead { color: var(--muted); font-size: 14px; line-height: 1.45; margin: 8px 0 0; text-wrap: pretty; }
  .lead b { color: var(--text); font-weight: 600; }

  /* The phone facing the computer: the picture on the answer screen. */
  .hold { display: grid; place-items: center; height: 170px; margin: 10px 0 2px; }
  .hold svg { overflow: visible; }
  .hold .phone { animation: lift 2.4s var(--ease) infinite; transform-origin: 50% 100%; }
  @keyframes lift { 0%, 100% { transform: translateY(4px) rotate(-3deg); } 50% { transform: translateY(-6px) rotate(0deg); } }
  .hold .scan { animation: scan 2.4s ease-in-out infinite; }
  @keyframes scan { 0%, 100% { transform: translateY(0); opacity: 0.2; } 50% { transform: translateY(62px); opacity: 0.9; } }

  .spacer { flex: 1; min-height: 8px; }
  .btn { display: flex; align-items: center; justify-content: center; gap: 8px; width: 100%; font: inherit; font-weight: 600; font-size: 17px; padding: 14px; border-radius: 14px; border: 0; cursor: pointer; margin-top: 12px; background: var(--accent); color: var(--accent-ink); transition: transform 0.35s var(--spring), filter 0.2s, opacity 0.2s; }
  .btn:hover { filter: brightness(1.06); }
  .btn:active { transform: scale(0.97); }
  .btn:disabled { opacity: 0.45; cursor: default; transform: none; }
  .btn.quiet { background: var(--card-2); color: var(--text); }
  .btn-text { background: none; border: 0; color: var(--accent); font: inherit; font-size: 15px; cursor: pointer; display: block; margin: 8px auto 0; padding: 6px 10px; border-radius: 8px; }
  .btn-text:hover { background: rgba(52, 199, 150, 0.1); }
  .row { display: flex; justify-content: center; gap: 8px; }
  .row .btn-text { margin: 4px 0 0; }
  .linkish { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .nobreak { white-space: nowrap; }
  .alternatives { color: var(--muted); font-size: 13px; margin: 10px 0 0; text-align: center; }

  input, textarea { font: inherit; width: 100%; box-sizing: border-box; background: var(--card); color: var(--text); border: 1px solid transparent; border-radius: 12px; padding: 12px 14px; outline: none; transition: border-color 0.2s, box-shadow 0.2s; }
  input:focus, textarea:focus { border-color: var(--accent); box-shadow: 0 0 0 4px rgba(52, 199, 150, 0.15); }
  textarea.answer { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 13px; letter-spacing: 0.5px; text-transform: uppercase; min-height: 54px; resize: none; }
  textarea.copyable { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 13px; resize: none; word-break: break-all; }
  .error { color: var(--danger); font-size: 13.5px; margin: 10px 0 0; text-align: center; animation: nudge 0.4s var(--ease); }
  .error:empty { display: none; }
  @keyframes nudge { 20% { transform: translateX(-5px); } 45% { transform: translateX(4px); } 70% { transform: translateX(-2px); } }

  /* Lists and choices: iOS's inset grouped cells. */
  .list { display: flex; flex-direction: column; margin-top: 14px; background: var(--card); border-radius: 14px; overflow: hidden; }
  button.account { font: inherit; text-align: left; width: 100%; padding: 12px 14px; border: 0; background: none; color: var(--text); cursor: pointer; display: flex; align-items: center; gap: 10px; position: relative; transition: background 0.15s; }
  button.account + button.account::before { content: ""; position: absolute; top: 0; left: 14px; right: 0; border-top: 0.5px solid var(--line); }
  button.account:hover { background: var(--card-2); }
  .account-name { flex: 1; min-width: 0; font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 13px; overflow-wrap: anywhere; }
  .account-note { color: var(--muted); font-size: 12px; font-family: -apple-system, system-ui, sans-serif; display: block; margin-top: 2px; }
  .chevron { color: var(--faint); flex: none; font-size: 20px; line-height: 1; }
  details { margin-top: 14px; }
  summary { cursor: pointer; color: var(--muted); font-size: 14px; list-style: none; }
  summary::-webkit-details-marker { display: none; }
  summary::before { content: "\\203A"; display: inline-block; width: 14px; transition: transform 0.3s var(--spring); }
  details[open] summary::before { transform: rotate(90deg); }
  details[open] summary { margin-bottom: 8px; }
  details[open] > :not(summary) { animation: enter 0.4s var(--spring) both; }
  .field-label { font-size: 13px; color: var(--muted); margin: 10px 0 6px; display: block; }
  .choices { display: flex; flex-direction: column; background: var(--card); border-radius: 14px; overflow: hidden; }
  .choice { display: flex; align-items: flex-start; gap: 12px; padding: 13px 14px; cursor: pointer; position: relative; transition: background 0.15s; }
  .choice + .choice::before { content: ""; position: absolute; top: 0; left: 46px; right: 0; border-top: 0.5px solid var(--line); }
  .choice:hover { background: var(--card-2); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: -2px; }
  .choice input { flex: none; appearance: none; width: 20px; height: 20px; margin: 1px 0 0; padding: 0; border-radius: 50%; border: 2px solid var(--faint); cursor: pointer; transition: border 0.3s var(--spring); }
  .choice input:checked { border: 6px solid var(--accent); }
  .choice-text { flex: 1; min-width: 0; }
  .account-choice .account-name { display: block; font-size: 13.5px; line-height: 1.35; }
  .account-choice:has(input:checked) { background: rgba(52, 199, 150, 0.08); }
  .number-row { display: flex; align-items: center; gap: 12px; margin-top: 12px; padding: 10px 14px; background: var(--card); border-radius: 14px; }
  .number-row > label { flex: 1; min-width: 0; font-weight: 600; }
  .number-row .choice-line { font-weight: 400; }
  .stepper { display: flex; align-items: center; gap: 4px; flex: none; }
  .stepper button { width: 36px; height: 36px; padding: 0; border: 0; border-radius: 50%; background: var(--card-2); color: var(--text); font: inherit; font-size: 20px; line-height: 1; cursor: pointer; }
  .stepper button:disabled { opacity: 0.4; cursor: default; }
  .stepper button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .stepper input { width: 64px; padding: 6px 4px; text-align: center; font-weight: 600; background: none; }
  #list { max-height: 228px; overflow-y: auto; }
  .choice-title { display: flex; flex-wrap: wrap; align-items: center; gap: 4px 8px; font-weight: 600; }
  .choice-line { display: block; margin-top: 2px; color: var(--muted); font-size: 13px; line-height: 1.4; }
  .tag { font-size: 11px; font-weight: 600; line-height: 1; padding: 3px 7px; border-radius: 999px; background: rgba(52, 199, 150, 0.16); color: var(--accent); white-space: nowrap; }
  .muted { color: var(--muted); font-size: 12.5px; }

  /* Waiting: three dots that breathe, under what is happening. */
  .wait { flex: 1; min-height: 420px; display: flex; flex-direction: column; align-items: center; justify-content: center; text-align: center; gap: 6px; padding-bottom: 30px; }
  .dots { display: flex; gap: 8px; margin-bottom: 14px; }
  .dots i { width: 10px; height: 10px; border-radius: 50%; background: var(--accent); animation: dot 1.2s var(--ease) infinite; }
  .dots i:nth-child(2) { animation-delay: 0.15s; }
  .dots i:nth-child(3) { animation-delay: 0.3s; }
  @keyframes dot { 0%, 80%, 100% { transform: scale(0.6); opacity: 0.35; } 40% { transform: scale(1); opacity: 1; } }
  .spinner.small { width: 22px; height: 22px; border: 2.5px solid var(--card-2); border-top-color: var(--accent); border-radius: 50%; margin: 14px auto 0; animation: spin 0.8s linear infinite; }
  @keyframes spin { to { transform: rotate(360deg); } }

  /* The outcome: a check that draws itself in a ring that springs in, or a cross that shakes. */
  .result { flex: 1; min-height: 440px; display: flex; flex-direction: column; align-items: center; justify-content: center; text-align: center; padding: 0 8px 24px; }
  .badge { width: 96px; height: 96px; border-radius: 50%; display: grid; place-items: center; position: relative; animation: badge 0.7s var(--spring) both; }
  .badge.ok { background: rgba(48, 209, 88, 0.16); color: var(--ok); }
  .badge.fail { background: rgba(255, 69, 58, 0.16); color: var(--danger); animation: badge 0.6s var(--spring) both, shake 0.5s var(--ease) 0.45s; }
  .badge::after { content: ""; position: absolute; inset: 0; border-radius: 50%; border: 2px solid currentColor; opacity: 0; animation: ripple 0.9s var(--ease) 0.25s; }
  .badge svg path { stroke-dasharray: 40; stroke-dashoffset: 40; animation: draw 0.45s var(--ease) 0.28s forwards; }
  @keyframes badge { from { transform: scale(0.4); opacity: 0; } }
  @keyframes ripple { from { opacity: 0.6; transform: scale(1); } to { opacity: 0; transform: scale(1.7); } }
  @keyframes draw { to { stroke-dashoffset: 0; } }
  @keyframes shake { 20% { transform: translateX(-8px); } 40% { transform: translateX(7px); } 60% { transform: translateX(-4px); } 80% { transform: translateX(2px); } }
  .result .title { margin-top: 20px; }
  .result .subtitle { max-width: 320px; }

  @media (prefers-reduced-motion: reduce) {
    *, *::before, *::after { animation-duration: 0.01ms !important; animation-iteration-count: 1 !important; transition-duration: 0.01ms !important; }
    .panel, .slide-in, .slide-back { animation: fade 0.2s ease both !important; }
    @keyframes fade { from { opacity: 0; } }
    .badge svg path { stroke-dashoffset: 0; }
  }
</style>`;

function showScreen(html) {
    document.body.innerHTML = `${STYLE}<div class="panel">${html}</div>`;
    return (id) => document.getElementById(id);
}

/// A title and a muted line under it.
function header(title, subtitle = "") {
    return `<div class="header"><h2 class="title">${escapeHtml(title)}</h2>${subtitle ? `<p class="subtitle">${subtitle}</p>` : ""}</div>`;
}

// MARK: - The steps

/// Where the person is in what the app asked for, counted across every screen of it: a
/// connection, a sign-in with a message, a batch of transactions. A choice made on this screen is
/// one step; each request to the phone is two, its code (scanned and approved on the phone) and
/// the phone's answer. `at` is the step on the screen, 1-based; past `total` once the last step is
/// done. `total` is 0 outside a flow. An account that turns out to need activating adds its steps
/// on the way (`addSteps`).
const flow = { total: 0, at: 0 };

/// Runs `body` as a flow of `total` steps, or as part of the flow already running (a batch's
/// transactions).
async function inFlow(total, body) {
    if (flow.total > 0) return body();
    flow.total = total;
    flow.at = 1;
    try {
        return await body();
    } finally {
        flow.total = 0;
        flow.at = 0;
        // A Bluetooth link lasts as long as the flow: the phone is free again once it is done.
        bleLink?.disconnect();
        bleLink = null;
    }
}

function addSteps(count) {
    if (flow.total > 0) flow.total += count;
}

function stepDone(count = 1) {
    if (flow.total > 0) flow.at += count;
}

/// "Step 2 of 4" for the step `offset` after the current one.
function stepLabel(offset = 0) {
    return `Step ${Math.min(flow.at + offset, flow.total)} of ${flow.total}`;
}

/// One bar per step: done ("on"), the current one ("now", breathing), or to come (""). A long
/// batch keeps the words only: a bar per step would be a dash.
function stepBars(offset = 0) {
    const current = flow.at + offset;
    return Array.from({ length: flow.total }, (_, i) => (i + 1 < current ? "on" : i + 1 === current ? "now" : ""));
}

/// The step and Cancel, over the bars. `cancel: false` keeps the line's height for a screen
/// that can't be cancelled (the network is busy). Outside a flow, the wallet's name.
function topbar({ offset = 0, cancel = true } = {}) {
    const inside = flow.total > 0;
    const bars = inside && flow.total <= 12 ? stepBars(offset) : [];
    return `
        <div class="topbar"><span class="step" id="step">${inside ? stepLabel(offset) : "NEAR Signer"}</span><button class="pill" id="cancel" type="button"${cancel ? "" : ' style="visibility:hidden" tabindex="-1" aria-hidden="true"'}>Cancel</button></div>
        <div class="bars" id="bars" aria-hidden="true">${bars.map((state) => `<i class="${state}"></i>`).join("")}</div>`;
}

/// Something is happening that the person can't influence: say what, with dots that breathe,
/// under the step it belongs to.
async function showLoading(title, hint = "") {
    await window.selector.ui.showIframe();
    showScreen(
        `${flow.total > 0 ? topbar({ cancel: false }) : ""}<div class="wait"><div class="dots" aria-hidden="true"><i></i><i></i><i></i></div>${header(title, escapeHtml(hint))}</div>`,
    );
}

const CHECK = `<svg width="44" height="44" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>`;
const CROSS = `<svg width="40" height="40" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" aria-hidden="true"><path d="M7 7l10 10M17 7L7 17"/></svg>`;

/// How long a success stays up before the window closes: long enough to see the check draw.
const SUCCESS_MS = 1300;

/// The end of a request that went through: a check that draws itself, a line that says what
/// happened, then near-connect's window closes by itself, or the flow's next step comes up.
async function showSuccess(title, line = "") {
    await window.selector.ui.showIframe();
    const next =
        flow.total > 0 && flow.at <= flow.total
            ? `Next: ${stepLabel().toLowerCase()}.`
            : "This window closes by itself.";
    showScreen(`
        <div class="result" role="status">
            <div class="badge ok">${CHECK}</div>
            ${header(title, escapeHtml(line))}
            <p class="muted" style="margin-top:14px">${next}</p>
        </div>`);
    await new Promise((resolve) => setTimeout(resolve, SUCCESS_MS));
}

/// The end of a request that did not go through, said calmly: a cross that shakes once, what
/// happened in plain words, and a button to close. Resolves when it is pressed.
async function showFailure(title, line) {
    await window.selector.ui.showIframe();
    return new Promise((resolve) => {
        const $ = showScreen(`
            <div class="result" role="alert">
                <div class="badge fail">${CROSS}</div>
                ${header(title, escapeHtml(line))}
            </div>
            <button class="btn quiet" id="close" type="button">Close</button>`);
        $("close").addEventListener("click", resolve);
        $("close").focus();
    });
}

/// "ed25519:EHk3…2iSz", the whole key as a tooltip.
function shortKey(publicKey) {
    const [prefix, key] = publicKey.split(":");
    return key && key.length > 14 ? `${prefix}:${key.slice(0, 6)}…${key.slice(-4)}` : publicKey;
}

function escapeHtml(text) {
    return String(text).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
}

async function sha256(bytes) {
    return new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
}

/// Checks the phone's signature before it is used. A browser without Ed25519 in WebCrypto can't
/// check it, so nothing is signed there: the signature is never passed on unchecked.
async function verifySignature(publicKey, digest, signature) {
    let key;
    try {
        key = await crypto.subtle.importKey("raw", publicKey, { name: "Ed25519" }, false, ["verify"]);
    } catch {
        throw new Error(
            "This browser can't check the phone's signature (it has no Ed25519). Use a current Chrome, Edge, Firefox or Safari.",
        );
    }
    if (!(await crypto.subtle.verify("Ed25519", key, signature, digest))) {
        throw new Error("The phone's signature does not verify against the account's key.");
    }
}

/// The key type of a key's string form, which is the tree a request for it names: "ml-dsa-65"
/// for an `ml-dsa-65:` key, "ed25519" otherwise.
function phoneKeyType(publicKey) {
    return publicKey.startsWith("ml-dsa-65:") ? "ml-dsa-65" : "ed25519";
}

/// The phone's refusal in words. A wallet on the phone that holds one key type only (an imported
/// key, the Secure Enclave key) answers a request for the other with a bad path, which says
/// nothing to the person about the quantum-safe choice; that one gets its own sentence.
function phoneVerdict(status, keyType) {
    if (status === 0xb00b && keyType === "ml-dsa-65") {
        return "the phone has no quantum-safe key for this wallet. Connect again and choose Classic (ed25519), or use a wallet made from a recovery phrase.";
    }
    return statusMessage(status);
}

// MARK: - The transfer

/// Shows `request` to the phone and resolves with the response's result bytes: as QR codes, or
/// over Bluetooth in a browser that has it. Each screen offers the other way, and the way the
/// request went is remembered for the next one. Rejects with a readable error on cancel,
/// rejection or any other status. `keyType` ("ed25519" or "ml-dsa-65") names the phone's key at
/// `path`. `account` is the account the request is about (receiver, app), shown on its own line
/// in monospace so a 64-character implicit id wraps instead of running off the screen.
/// The request takes two steps of the flow (a request on its own is a flow of two). With the
/// camera: the code, which the phone scans and the person approves there (this side can't see
/// which, as the codes go one way), then the phone's answer. Over Bluetooth: connecting, then the
/// approval on the phone, whose answer comes back by itself.
async function requestFromPhone(request) {
    await window.selector.ui.showIframe();
    return inFlow(2, async () => {
        let transport = await preferredTransport();
        for (;;) {
            const outcome =
                transport === "bluetooth" ? await requestOverBluetooth(request) : await requestOverCamera(request);
            if (outcome.switchTo) {
                transport = outcome.switchTo;
                await window.selector.storage.set(STORAGE_TRANSPORT, transport);
                continue;
            }
            await window.selector.storage.set(STORAGE_TRANSPORT, transport);
            stepDone(2);
            return outcome.result;
        }
    });
}

/// The way the last request went, when this browser still has it; the camera otherwise.
async function preferredTransport() {
    const stored = await window.selector.storage.get(STORAGE_TRANSPORT);
    return stored === "bluetooth" && bleAvailable() ? "bluetooth" : "camera";
}

/// The marks of the code screen's two lines: scan, then approve.
const ICON_SCAN = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" aria-hidden="true"><path d="M4 9V5h4M16 5h4v4M20 15v4h-4M8 19H4v-4"/></svg>`;
const ICON_APPROVE = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>`;

/// A phone held up with its screen to the computer, a code on it and a line that reads it.
const PHONE_FACING = `<svg width="120" height="150" viewBox="0 0 120 150" fill="none" aria-hidden="true">
    <g class="phone">
        <rect x="30" y="6" width="60" height="124" rx="14" fill="#1c1c1e" stroke="#48484a" stroke-width="2"/>
        <rect x="50" y="12" width="20" height="6" rx="3" fill="#000"/>
        <rect x="38" y="34" width="44" height="44" rx="6" fill="#fff"/>
        <path d="M43 39h10v10H43zM67 39h10v10H67zM43 63h10v10H43zM58 44h4v4h-4zM58 56h8v4h-8zM67 63h4v4h-4zM73 69h4v4h-4zM58 66h4v7h-4z" fill="#000"/>
        <rect x="38" y="90" width="44" height="6" rx="3" fill="#34c796" opacity="0.8"/>
        <rect x="44" y="102" width="32" height="5" rx="2.5" fill="#48484a"/>
    </g>
    <rect class="scan" x="18" y="34" width="84" height="2" rx="1" fill="#34c796"/>
</svg>`;

/// The phone said no: in plain words, with nothing to worry about when the person declined.
async function showRefusal(status, message) {
    if (status === 0x6985) {
        await showFailure("You declined on your phone", "Nothing was signed, and nothing has moved.");
    } else {
        await showFailure(
            "Your phone couldn't sign this",
            `${message.charAt(0).toUpperCase()}${message.slice(1)}.`.replace(/\.\.$/, "."),
        );
    }
}

/// The camera transfer: the request as QR codes, the answer read back. Resolves with
/// `{ result }`, or with `{ switchTo: "bluetooth" }` when the person would rather use Bluetooth.
async function requestOverCamera({ kind, path, keyType, payload = new Uint8Array(0), title, detail, account }) {
    const deflated = await deflateIfSmaller(payload);
    return new Promise((resolve, reject) => {
        const message = encodeRequest({ kind, path, keyType, payload, deflated });
        let sender;
        let sequence = 0;
        let timer = null;
        let panel = null; // the camera page's window, while it is open
        let done = false;

        // Two screens, one thing to do on each. First the code alone, with what to do on the phone
        // and Continue. Then the phone's answer, read by a camera first: Continue itself opens the
        // camera page in a window of its own on a computer (this iframe has none, see the top of
        // the file), or takes a photo in place on a phone or tablet. Reading a photo and typing the
        // letters stay as the other ways under it, and Back brings the code up again.
        const touch = isTouchDevice();
        const cameraPage = cameraPageUrl();
        const live = Boolean(cameraPage) && !touch;
        const others = [
            !live && cameraPage ? `<button class="linkish" id="camera-link" type="button">scan it live</button>` : "",
            live ? `read it <button class="linkish" id="photo-link" type="button">from a photo</button>` : "",
            `<button class="linkish" id="type" type="button">type the letters under the code</button>`,
        ].filter(Boolean);
        // Each way on one line, its full stop with it: a line never breaks before the ".".
        const alternatives = others
            .map((item, i) => `<span class="nobreak">${item}${i === others.length - 1 ? "." : ""}</span>`)
            .join(" or ");
        const $ = showScreen(`
            ${topbar()}
            <div id="show">
                ${header(title, `${escapeHtml(detail)}${account ? `<span class="account-id">${escapeHtml(account)}</span>` : ""}`)}
                <div class="code-wrap"><div class="code-card" id="card"><canvas id="code" width="800" height="800"></canvas></div></div>
                <p class="progress" id="counter"></p>
                <ol class="steps">
                    <li><span class="n">${ICON_SCAN}</span><span>Scan this code with <b>NEAR Signer</b> on your phone.</span></li>
                    <li><span class="n">${ICON_APPROVE}</span><span>Check the details there, then approve.</span></li>
                </ol>
                <div class="spacer"></div>
                <div class="actions">
                    <button class="btn" id="continue" type="button">I approved it on my phone</button>
                    ${bleAvailable() ? `<button class="btn-text" id="bluetooth" type="button">Use Bluetooth instead</button>` : ""}
                </div>
            </div>
            <div id="answer" hidden>
                ${header("Show your phone to this computer", "Your phone shows a code now.")}
                <div class="hold" id="hold" aria-hidden="true">${PHONE_FACING}</div>
                <div class="spinner small" id="waiting" hidden></div>
                <p class="lead" id="lead"></p>
                <input id="file" type="file" accept="image/*" capture="environment" hidden aria-label="A photo of the phone's QR code">
                <div id="typing" hidden>
                    <textarea id="typed" class="answer" rows="2" placeholder="ABCDE FGHIJ …" autocomplete="off" spellcheck="false" autocapitalize="characters" aria-label="The phone's answer"></textarea>
                    <button class="btn" id="confirm" type="button">Confirm</button>
                </div>
                <div class="spacer"></div>
                <button class="btn" id="camera" type="button" hidden>Open the Camera</button>
                <button class="btn" id="photo" type="button" hidden>${touch ? "Take a Photo" : "Choose a Photo"}</button>
                <p class="alternatives">Camera not working? You can ${alternatives}</p>
            </div>
            <p class="error" id="error" aria-live="polite"></p>
            <div class="row"><button class="btn-text" id="back" type="button" hidden>Back to the code</button></div>
        `);
        // Restarts a part's entrance, forwards or back.
        const slide = (element, back = false) => {
            element.classList.remove("slide-in", "slide-back");
            void element.offsetWidth;
            element.classList.add(back ? "slide-back" : "slide-in");
        };
        // The answer is the step after the code's.
        const setStep = (offset) => {
            $("step").textContent = stepLabel(offset);
            const bars = stepBars(offset);
            [...$("bars").children].forEach((bar, i) => (bar.className = bars[i]));
        };
        const canvas = $("code");
        const context = canvas.getContext("2d");

        const draw = () => {
            const matrix = qrMatrix(sender.frame(sequence));
            // The canvas holds whole modules, up to 800 pixels: the code fills it to its quiet
            // zone, with no rim of white left over from rounding.
            const modules = matrix.size + 8;
            const side = modules * Math.max(1, Math.floor(800 / modules));
            if (canvas.width !== side) canvas.width = canvas.height = side;
            drawCanvas(context, matrix, { size: side });
            sequence += 1;
        };
        const start = () => {
            if (timer) clearInterval(timer);
            sequence = 0;
            draw();
            // One code stands still: every frame would carry the same piece.
            if (sender.fragmentCount > 1) timer = setInterval(draw, Math.round(1000 / FPS));
        };
        // The code's size follows the width there is and the payload: the most bytes per code
        // whose code the card fits at the camera's density, and a small request gets a small code
        // instead of a wall of white. Called again when the width changes (a rotation, a narrower
        // browser): a change of bytes per code re-cuts the request, and the phone starts over.
        const card = $("card");
        let available = 0;
        const fit = () => {
            // Off the screen (the answer screen is up) there is no width to fit: the code waits.
            const width = card.parentElement.clientWidth || (sender ? 0 : 340);
            if (!width || (width === available && sender)) return;
            available = width;
            const wanted = fittingFragmentSize(available);
            if (!sender || Math.min(wanted, message.length) !== sender.fragmentSize) {
                sender = new Sender(message, { sessionId: sender?.sessionId, fragmentSize: wanted });
                start();
            }
            const modules = qrMatrix(sender.frame(0)).size;
            const loop = sender.fragmentCount > 1;
            const side = codeWidth(modules, available);
            const large = loop || side > LARGE_CODE;
            $("show").classList.toggle("large", large);
            // Four pixels a module and no more: on a 2× screen each is then 8 whole pixels, sharp.
            card.style.width = `${large ? Math.min(available, (modules + 8) * 4) : side}px`;
            $("counter").textContent = loop
                ? "Scan with NEAR Signer. The code keeps changing: that's normal."
                : large
                  ? "Scan this code with NEAR Signer, then approve there."
                  : "";
        };
        let settle = null;
        const observer =
            typeof ResizeObserver === "function"
                ? new ResizeObserver(() => {
                      clearTimeout(settle);
                      settle = setTimeout(fit, 300);
                  })
                : null;
        // The camera page hears how its last code fared; `done` tells it to close.
        const tell = (finished, message) => {
            try {
                panel?.postMessage({ method: "near-signer-qr:result", done: finished, message }, "*");
            } catch {
                // The window is gone.
            }
        };
        const finish = (callback, note = "Answer received.") => {
            if (done) return;
            done = true;
            clearInterval(timer);
            clearTimeout(settle);
            observer?.disconnect();
            window.removeEventListener("message", onMessage);
            document.removeEventListener("keydown", onKeydown);
            document.removeEventListener("paste", onPaste);
            // The camera page closes itself once it has shown the outcome.
            tell(true, note);
            panel = null;
            callback();
        };

        fit();
        observer?.observe(card.parentElement);

        // The answer screen follows the state: which way comes first, and whether the camera
        // window is up (`opening`: it is on its way, no button in the meantime).
        const syncAnswer = (opening = false) => {
            const open = live && (panel !== null || opening);
            $("waiting").hidden = !open;
            $("lead").textContent = open
                ? "Hold your phone up to the camera window. It closes by itself once it has read the code."
                : live
                  ? "A camera window opens: hold your phone up to it."
                  : touch
                    ? "Take a photo of the code on your phone."
                    : "Choose a photo of the code on your phone.";
            $("camera").hidden = !live || open;
            $("photo").hidden = live;
        };
        // The code's loop pauses while the code is off the screen; Back starts it again.
        const showAnswer = (opening = false) => {
            if (!$("answer").hidden) return;
            $("show").hidden = true;
            $("answer").hidden = false;
            $("back").hidden = false;
            setStep(1);
            slide($("answer"));
            clearInterval(timer);
            timer = null;
            syncAnswer(opening);
        };
        const showCode = () => {
            $("answer").hidden = true;
            $("back").hidden = true;
            $("show").hidden = false;
            $("error").textContent = "";
            setStep(0);
            slide($("show"), true);
            start();
        };
        const showTyping = () => {
            showAnswer();
            $("hold").hidden = true;
            $("typing").hidden = false;
            $("typed").focus();
        };
        // Checked as it is typed: a complete, correct code goes through by itself (its checksum
        // and session id make a false accept all but impossible); an old error clears on edit.
        $("typed").addEventListener("input", () => {
            $("error").textContent = "";
            const text = $("typed").value;
            const response = parseResponse(text);
            if (response && response.sessionId === sender.sessionId) accept(text);
        });
        $("typed").addEventListener("keydown", (event) => {
            if (event.key === "Enter") {
                event.preventDefault();
                accept($("typed").value);
            }
        });
        const onKeydown = (event) => {
            if (!done && event.key === "Escape") finish(() => reject(new Error("User cancelled")), "Cancelled.");
        };
        document.addEventListener("keydown", onKeydown);
        // A code pasted anywhere on the screen counts, typed or not.
        const onPaste = (event) => {
            if (done || event.target === $("typed")) return;
            const text = event.clipboardData?.getData("text") ?? "";
            if (!parseResponse(text)) return;
            showTyping();
            $("typed").value = text;
            accept(text);
        };
        document.addEventListener("paste", onPaste);

        const accept = (text) => {
            const response = parseResponse(text);
            if (!response) {
                $("error").textContent = "Not a NEAR Signer response code. Check for typos and try again.";
                return false;
            }
            if (response.sessionId !== sender.sessionId) {
                $("error").textContent = "This answer is for another request.";
                return false;
            }
            if (response.status !== 0x9000) {
                const message = phoneVerdict(response.status, keyType);
                finish(async () => {
                    await showRefusal(response.status, message);
                    reject(new Error(`NEAR Signer: ${message}`));
                }, `The phone says: ${message}`);
                return true;
            }
            finish(() => resolve({ result: response.result }));
            return true;
        };

        $("confirm").addEventListener("click", () => accept($("typed").value));
        $("cancel").addEventListener("click", () => finish(() => reject(new Error("User cancelled")), "Cancelled."));
        // Codes read by the camera page or found in a photo: the first that is an answer goes
        // through `accept`, which also catches an answer to another request. The camera page
        // assembles a loop of answer frames itself and posts the whole answer's text; a photo
        // holds one frame of such a loop at best, which is no answer.
        const readCodes = (codes) => {
            const reader = new ResponseReceiver();
            let outcome = { kind: "ignored" };
            for (const code of codes) {
                outcome = reader.receive(code);
                if (outcome.kind === "complete") break;
            }
            if (outcome.kind !== "complete") {
                $("error").textContent =
                    outcome.kind === "progress"
                        ? "This answer is longer than one code: use the camera, or paste the text."
                        : codes.length > 0
                          ? "That QR code isn't a NEAR Signer answer."
                          : "No QR code in that photo. Get the whole code in the frame, in focus, and try again.";
                return;
            }
            $("typed").value = outcome.text;
            accept(outcome.text);
        };
        $("file").addEventListener("change", async () => {
            const [file] = $("file").files;
            $("file").value = ""; // the same photo can be chosen again
            if (!file) return;
            $("error").textContent = "";
            try {
                readCodes(await codesInPhoto(file));
            } catch (error) {
                $("error").textContent = error.message;
            }
        });
        // The camera page's codes arrive through near-connect, which relays what the window posts
        // to its opener (the dapp's page) into this iframe; so does the note that it was closed.
        const onMessage = (event) => {
            if (done || event.source !== window.parent || typeof event.data !== "object" || !event.data) return;
            if (event.data.method === "near-signer-qr:code" && typeof event.data.text === "string") {
                $("error").textContent = "";
                readCodes([event.data.text]);
                if (!done) tell(false, $("error").textContent);
            } else if (event.data.method === "proxy-window:closed") {
                panel = null;
                syncAnswer();
            }
        };
        window.addEventListener("message", onMessage);
        // Brings the camera window up, or to the front when it is up already.
        const openCamera = async () => {
            $("error").textContent = "";
            if (panel) {
                try {
                    await panel.focus();
                } catch {
                    panel = null;
                }
            }
            if (!panel) {
                try {
                    panel = await openCameraWindow(cameraPage);
                } catch (error) {
                    $("error").textContent = error.message;
                }
            }
            syncAnswer();
        };
        $("continue").addEventListener("click", () => {
            showAnswer(live);
            if (live) openCamera();
            else $("file").click();
        });
        $("back").addEventListener("click", showCode);
        $("answer").addEventListener("click", (event) => {
            const id = event.target.closest("button")?.id;
            if (id === "camera" || id === "camera-link") openCamera();
            else if (id === "photo" || id === "photo-link") $("file").click();
            else if (id === "type") showTyping();
        });
        $("bluetooth")?.addEventListener("click", () =>
            finish(() => resolve({ switchTo: "bluetooth" }), "Switched to Bluetooth."),
        );
    });
}

/// The Bluetooth link to the phone, kept between the requests of one flow (a sign-in with a
/// message, a batch, an activation) while it is up, and the phone it went to, which connects
/// again without the chooser when the link dropped. near-connect opens a new iframe for each
/// thing the app asks, so a new flow chooses the phone again.
let bleLink = null;
let bleDevice = null;

/// A phone with radio waves: the picture of the Bluetooth screen's steps.
const ICON_BLUETOOTH = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 7l10 10-5 5V2l5 5L7 17"/></svg>`;
const ICON_PHONE = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="7" y="2" width="10" height="20" rx="2.5"/><path d="M11 18h2"/></svg>`;

/// Bluetooth: the request goes to the phone's Ledger Mode (ble.js) and the answer comes back the
/// same way, with no code to scan. Two parts, one step each. First connecting: what to do on the
/// phone and Connect over Bluetooth (the browser's device chooser opens only from a click), which
/// a link still up from the last request skips. Then the approval on the phone, waited for
/// here. The phone's verdict (a rejection, a request it refuses) ends the request as it does with
/// the camera; a link that failed (no phone chosen, disconnected) is said on the first part, with
/// the button back for another try. Resolves with `{ result }`, or with `{ switchTo: "camera" }`.
async function requestOverBluetooth({ kind, path, keyType, payload = new Uint8Array(0), title, detail, account }) {
    return new Promise((resolve, reject) => {
        const asking = kind === "publicKey";
        const $ = showScreen(`
            ${topbar()}
            <div id="connecting">
                ${header(title, `${escapeHtml(detail)}${account ? `<span class="account-id">${escapeHtml(account)}</span>` : ""}`)}
                <ol class="steps">
                    <li><span class="n">${ICON_PHONE}</span><span>On your phone, open <b>NEAR Signer</b> and turn on <b>Ledger Mode</b> in Settings.</span></li>
                    <li><span class="n">${ICON_BLUETOOTH}</span><span>Connect, then choose <b>NEAR Signer</b> in the browser's list.</span></li>
                </ol>
                <div class="spacer"></div>
                <p class="progress" id="linking" aria-live="polite"></p>
                <button class="btn" id="connect" type="button">Connect over Bluetooth</button>
                <button class="btn-text" id="camera-instead" type="button">Use the camera instead</button>
            </div>
            <div id="approving" class="wait" hidden>
                <div class="dots" aria-hidden="true"><i></i><i></i><i></i></div>
                ${header(asking ? "Allow it on your phone" : "Approve on your phone", asking ? "If NEAR Signer asks, allow it to share the address." : "Check the details in NEAR Signer, then approve.")}
                <p class="progress" id="sending" aria-live="polite"></p>
            </div>
            <p class="error" id="error" aria-live="polite"></p>
        `);
        let done = false;
        const setStep = (offset) => {
            $("step").textContent = stepLabel(offset);
            const bars = stepBars(offset);
            [...$("bars").children].forEach((bar, i) => (bar.className = bars[i]));
        };
        const dropLink = () => {
            bleLink?.disconnect();
            bleLink = null;
        };
        const finish = (callback) => {
            if (done) return;
            done = true;
            document.removeEventListener("keydown", onKeydown);
            callback();
        };
        const cancel = () =>
            finish(() => {
                // The phone's question goes away with the link.
                dropLink();
                reject(new Error("User cancelled"));
            });
        const onKeydown = (event) => {
            if (!done && event.key === "Escape") cancel();
        };
        document.addEventListener("keydown", onKeydown);
        const showConnecting = (error = "") => {
            $("approving").hidden = true;
            $("connecting").hidden = false;
            $("connect").disabled = false;
            $("linking").textContent = "";
            $("error").textContent = error;
            setStep(0);
        };
        const showApproving = () => {
            if (!$("approving").hidden) return;
            $("connecting").hidden = true;
            $("approving").hidden = false;
            $("error").textContent = "";
            setStep(1);
            $("approving").classList.add("slide-in");
        };
        const send = async () => {
            showApproving();
            try {
                const result = await bleRequest(bleLink, {
                    kind,
                    path,
                    keyType,
                    payload,
                    onProgress: (sent, total) => {
                        if (total > 1 && sent < total)
                            $("sending").textContent = `Sending the request: ${sent} of ${total}…`;
                        else $("sending").textContent = "";
                    },
                });
                finish(() => resolve({ result }));
            } catch (error) {
                if (done) return;
                if (error instanceof BleStatusError) {
                    const message = phoneVerdict(error.status, keyType);
                    finish(async () => {
                        await showRefusal(error.status, message);
                        reject(new Error(`NEAR Signer: ${message}`, { cause: error }));
                    });
                    return;
                }
                dropLink();
                showConnecting(error.message);
            }
        };
        $("connect").addEventListener("click", async () => {
            $("error").textContent = "";
            $("connect").disabled = true;
            $("linking").textContent = bleDevice ? "Connecting…" : "Choose NEAR Signer in the browser's list.";
            try {
                try {
                    bleLink = await bleConnect({
                        device: bleDevice,
                        onStatus: (text) => ($("linking").textContent = text),
                    });
                } catch (error) {
                    // The phone chosen before is gone (out of range, another phone): choose again.
                    if (!bleDevice) throw error;
                    bleDevice = null;
                    $("linking").textContent = "Choose NEAR Signer in the browser's list.";
                    bleLink = await bleConnect({ onStatus: (text) => ($("linking").textContent = text) });
                }
                bleDevice = bleLink.device;
            } catch (error) {
                if (!done) showConnecting(error.message);
                return;
            }
            // Cancelled while connecting: the link that came up stays for the next request.
            if (done) return;
            send();
        });
        $("camera-instead").addEventListener("click", () => finish(() => resolve({ switchTo: "camera" })));
        $("cancel").addEventListener("click", cancel);
        if (bleLink?.connected()) send();
        else bleLink = null;
    });
}

/// The camera page's URL: the first entry of the manifest's `permissions.allowsOpen`, the one
/// window near-connect lets this executor open. A manifest that names none gets the page next
/// to the executor, which near-connect then refuses to open, with a message that says so: better
/// than a camera button that is silently missing. Null only without a manifest at all.
function cameraPageUrl() {
    const manifest = window.selector.wallet?.manifest;
    const [allowed] = manifest?.permissions?.allowsOpen ?? [];
    if (typeof allowed === "string" && /^https?:\/\//.test(allowed)) return allowed;
    try {
        return new URL("near-signer-qr-camera.html", manifest.executor).href;
    } catch {
        return null;
    }
}

/// Window features for the camera page: a small window over the middle of the dapp's window
/// (near-connect tells the executor where that is), where a sheet would sit. A browser in
/// full-screen mode may open it as a tab instead.
function cameraWindowFeatures() {
    const width = 480;
    const height = 580;
    const host = window.selector;
    const features = ["popup=yes", `width=${width}`, `height=${height}`];
    if ([host.screenX, host.screenY, host.outerWidth, host.outerHeight].every(Number.isFinite)) {
        features.push(`left=${Math.round(host.screenX + Math.max(0, (host.outerWidth - width) / 2))}`);
        features.push(`top=${Math.round(host.screenY + Math.max(0, (host.outerHeight - height) / 2))}`);
    }
    return features.join(",");
}

/// Opens the camera page in a window of its own. Inside near-connect `window.open` is its proxy:
/// the dapp's page opens the window and relays its messages. Rejects, in words for the screen,
/// when the browser blocked the window or the manifest does not allow the URL.
async function openCameraWindow(url) {
    let panel;
    try {
        panel = window.open(url, "_blank", cameraWindowFeatures());
        // The proxy resolves its window id once the dapp has opened the window: null when blocked.
        if (panel && typeof panel.id === "function" && (await panel.id()) == null) panel = null;
    } catch (error) {
        const why = error instanceof Error ? error.message : String(error);
        const detail = /permission denied/i.test(why)
            ? "this wallet's manifest doesn't list the camera page under allowsOpen"
            : why;
        throw new Error(`The camera page can't open (${detail}). Read a photo of the code, or type it.`, {
            cause: error,
        });
    }
    if (!panel) {
        throw new Error(
            "The browser blocked the camera window. Allow pop-ups for this site, or read a photo of the code.",
        );
    }
    return panel;
}

// MARK: - RPC

async function rpc(network, method, params) {
    const response = await fetch(RPC_URLS[network] ?? RPC_URLS.mainnet, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ jsonrpc: "2.0", id: "near-signer-qr", method, params }),
    });
    const json = await response.json();
    if (json.error) {
        // `rpcCause` is the error's name (UNKNOWN_ACCOUNT, …), for callers that expect one.
        const error = new Error(rpcErrorMessage(json.error, network));
        error.rpcCause = json.error.cause?.name;
        throw error;
    }
    if (json.result?.error) {
        throw new Error(typeof json.result.error === "string" ? json.result.error : JSON.stringify(json.result.error));
    }
    return json.result;
}

/// A sentence for the person instead of the RPC's "Server error": the nested error object names
/// the cause, and the common ones get plain words.
function rpcErrorMessage(error, network) {
    if (typeof error.data === "string") return error.data;
    const names = [];
    let node = error.data;
    while (node && typeof node === "object" && !Array.isArray(node) && Object.keys(node).length === 1) {
        const key = Object.keys(node)[0];
        names.push(key);
        node = node[key];
    }
    const cause = names[names.length - 1];
    const info = node && typeof node === "object" ? node : {};
    switch (cause) {
        case "NotEnoughBalance":
            return `${info.signer_id ?? "The account"} doesn't have enough NEAR for this: balance ${yoctoToNear(info.balance)}, needed ${yoctoToNear(info.cost)}.`;
        case "SignerDoesNotExist":
            return `Account ${info.signer_id ?? ""} doesn't exist on ${network}.`;
        case "InvalidNonce":
            return "The transaction's nonce is stale. Try again.";
        case "Expired":
            return "The transaction expired before it was sent. Try again.";
        case "InvalidAccessKeyError":
            return `This key can't sign that transaction: ${JSON.stringify(info)}.`;
    }
    if (names.length > 0) return `${names.join(" › ")}${Object.keys(info).length ? " " + JSON.stringify(info) : ""}`;
    return error.cause?.name ? `${error.cause.name}: ${error.message}` : (error.message ?? JSON.stringify(error));
}

function yoctoToNear(yocto) {
    if (yocto === undefined || yocto === null) return "?";
    const text = String(yocto).padStart(25, "0");
    const whole = text.slice(0, -24).replace(/^0+(?=\d)/, "");
    const fraction = text.slice(-24, -19).replace(/0+$/, "");
    return `${whole}${fraction ? "." + fraction : ""} NEAR`;
}

async function accessKeyAndBlock(network, accountId, publicKey) {
    const accessKey = await rpc(network, "query", {
        request_type: "view_access_key",
        finality: "final",
        account_id: accountId,
        public_key: publicKey,
    });
    const block = await rpc(network, "block", { finality: "final" });
    return { accessKey, block };
}

async function sendTransaction(network, signedTransaction) {
    return rpc(network, "send_tx", {
        signed_tx_base64: bytesToBase64(signedTransaction),
        wait_until: "EXECUTED_OPTIMISTIC",
    });
}

/// Named accounts that list the key (FastNEAR's index), and whether the index answered at all. The chain
/// lists an ML-DSA-65 key by its handle, so that is asked too when the full key gives nothing.
async function accountsForKey(network, publicKey) {
    const keys = [publicKey];
    if (publicKey.startsWith("ml-dsa-65:")) {
        keys.push(`ml-dsa-65-hash:${base58Encode(mlDsa65Handle(publicKeyBytes(publicKey).subarray(1)))}`);
    }
    const found = new Set();
    let answered = false;
    for (const key of keys) {
        try {
            const response = await fetch(`${ACCOUNT_APIS[network] ?? ACCOUNT_APIS.mainnet}/v0/public_key/${key}`);
            if (!response.ok) continue;
            for (const id of (await response.json()).account_ids ?? []) found.add(id);
            answered = true;
        } catch {
            // The index is down, or refuses the key: the next form, or none.
        }
    }
    return { ids: [...found], answered };
}

/// What the chain says of a universal account: `missing` (never funded: it does not exist),
/// `uninitialized` (funded, waiting for its first transaction to set it up; `bootstrapNonce` is
/// the nonce that transaction must follow) or `active`. `view_account` of an uninitialized
/// account answers with `state: "uninitialized"` and `bootstrap_nonce`; a missing one with
/// UNKNOWN_ACCOUNT.
async function universalAccountState(network, accountId) {
    let account;
    try {
        account = await rpc(network, "query", {
            request_type: "view_account",
            finality: "final",
            account_id: accountId,
        });
    } catch (error) {
        if (error.rpcCause === "UNKNOWN_ACCOUNT" || /does not exist/.test(error.message)) return { state: "missing" };
        throw error;
    }
    if (account.state === "uninitialized" || (account.state === undefined && account.bootstrap_nonce != null)) {
        return { state: "uninitialized", bootstrapNonce: BigInt(account.bootstrap_nonce) };
    }
    return { state: "active" };
}

/// The access key's nonce once the chain lists the key on the account at final blocks: a freshly
/// activated account's key takes a few seconds to get there.
async function waitForAccessKey(network, accountId, publicKey, attempts = 20) {
    for (let attempt = 0; ; attempt++) {
        try {
            return await rpc(network, "query", {
                request_type: "view_access_key",
                finality: "final",
                account_id: accountId,
                public_key: publicKey,
            });
        } catch (error) {
            if (attempt + 1 >= attempts) throw error;
            await new Promise((resolve) => setTimeout(resolve, 1000));
        }
    }
}

// MARK: - Account sponsor

// On mainnet, the account sponsor contract on helper.trezu.near
// (https://github.com/NEAR-DevHub/near-account-sponsor) creates an ML-DSA-65 key's universal
// account ("0u…") and activates it, with the key as its only access key and no deposit: its
// create_universal_account takes the account's key-only state init (the account id is derived
// from it, so the sponsor can only create the account those bytes describe). It is called with a
// function-call key that is public on purpose: it can only call create_universal_account on
// helper.trezu.near, the contract attaches no deposit and rate-limits creations. The call burns
// about 10 TGas. A sponsor that can't (the rate limit, a network error) leaves the deposit and the
// phone's own activation transaction.
const SPONSOR_NETWORK = "mainnet";
const SPONSOR_ACCOUNT_ID = "helper.trezu.near";
const SPONSOR_PRIVATE_KEY =
    "ed25519:2YWzc5xTm4FkjVNpxEPJQkTAm24TAHJ9QmWpR92cARoLHvkx9LmVMzNiVJYgnE4XMchfymxAdVHSuZC7mbGNmoWL";
const SPONSOR_CALL_GAS = 30_000_000_000_000n; // 30 TGas

function base64Url(bytes) {
    return bytesToBase64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/// The sponsor key's signature of a transaction (WebCrypto Ed25519).
async function signWithSponsorKey(transaction) {
    const keyBytes = base58Decode(SPONSOR_PRIVATE_KEY.slice("ed25519:".length));
    const key = await crypto.subtle.importKey(
        "jwk",
        { kty: "OKP", crv: "Ed25519", d: base64Url(keyBytes.subarray(0, 32)), x: base64Url(keyBytes.subarray(32, 64)) },
        { name: "Ed25519" },
        false,
        ["sign"],
    );
    return new Uint8Array(await crypto.subtle.sign({ name: "Ed25519" }, key, await sha256(transaction)));
}

/// Calls a method of the sponsor contract with its key; resolves to the execution outcome.
async function callSponsor(methodName, args) {
    const publicKey = `ed25519:${base58Encode(base58Decode(SPONSOR_PRIVATE_KEY.slice("ed25519:".length)).subarray(32, 64))}`;
    // Everyone shares this key, so a nonce can be taken between reading and sending it: re-read
    // and try again a few times.
    for (let attempt = 0; ; attempt++) {
        const { accessKey, block } = await accessKeyAndBlock(SPONSOR_NETWORK, SPONSOR_ACCOUNT_ID, publicKey);
        const transaction = buildTransaction({
            signerId: SPONSOR_ACCOUNT_ID,
            publicKey,
            nonce: BigInt(accessKey.nonce) + 1n + BigInt(Math.floor(Math.random() * 1000)),
            receiverId: SPONSOR_ACCOUNT_ID,
            blockHash: block.header.hash,
            actions: [{ type: "FunctionCall", params: { methodName, args, gas: SPONSOR_CALL_GAS, deposit: 0n } }],
        });
        try {
            return await sendTransaction(
                SPONSOR_NETWORK,
                withSignature(transaction, await signWithSponsorKey(transaction)),
            );
        } catch (error) {
            if (attempt < 3 && /nonce/i.test(error.message)) continue;
            throw error;
        }
    }
}

/// Has the sponsor create and activate the universal account of a key-only state init (missing,
/// or funded and uninitialized); true once the call succeeded. Mainnet only. False, never an
/// error, when it couldn't: the caller goes on without it.
async function activateThroughSponsor(network, stateInit) {
    if (network !== SPONSOR_NETWORK) return false;
    try {
        const outcome = await callSponsor("create_universal_account", { state_init: bytesToBase64(stateInit) });
        const failure = outcomeFailure(outcome, network);
        if (failure) {
            console.warn("[NEAR Signer] the account sponsor could not activate the account:", failure);
            return false;
        }
        return true;
    } catch (error) {
        console.warn("[NEAR Signer] the account sponsor is unreachable:", error);
        return false;
    }
}

/// The failure in a transaction's outcome, as a sentence, or null when it succeeded.
function outcomeFailure(outcome, network) {
    const failure = outcome?.status?.Failure;
    if (!failure) return null;
    return rpcErrorMessage({ data: failure }, network);
}

async function hasFullAccessKey(network, accountId, publicKey) {
    const accessKey = await rpc(network, "query", {
        request_type: "view_access_key",
        finality: "final",
        account_id: accountId,
        public_key: publicKey,
    });
    return accessKey.permission === "FullAccess";
}

// MARK: - Sign-in screens

/// The account types, the recommended one first: the tree of the phone's keys every request then
/// names. Both trees hold a key at every path of the phone's recovery phrase (NEP-649).
const ACCOUNT_TYPES = [
    {
        keyType: "ml-dsa-65",
        title: "Quantum-safe",
        tag: "Recommended",
        line: "Protected against quantum computers. Address starts with 0u.",
    },
    { keyType: "ed25519", title: "Classic (ed25519)", line: "Works with every NEAR app and Ledger." },
];

/// The connect screen: the account type, one card per type with a line under its name (real radio
/// inputs, so the arrow keys move the choice), and the account's number on the phone. The number
/// writes the derivation path, the same for either type, which people who need a key outside the
/// numbered accounts edit under Advanced; the number is then empty ("Custom"). Resolves with
/// `{ path, keyType }`, both stored.
async function promptForConnection(currentPath, currentKeyType) {
    await window.selector.ui.showIframe();
    return new Promise((resolve, reject) => {
        const checked = ACCOUNT_TYPES.some((type) => type.keyType === currentKeyType)
            ? currentKeyType
            : DEFAULT_KEY_TYPE;
        const choice = ({ keyType, title, tag, line }) => `
            <label class="choice" for="type-${keyType}">
                <input type="radio" name="account-type" id="type-${keyType}" value="${keyType}"${keyType === checked ? " checked" : ""} aria-labelledby="type-${keyType}-title" aria-describedby="type-${keyType}-line">
                <span class="choice-text">
                    <span class="choice-title" id="type-${keyType}-title">${escapeHtml(title)}${tag ? ` <span class="tag">${escapeHtml(tag)}</span>` : ""}</span>
                    <span class="choice-line" id="type-${keyType}-line">${escapeHtml(line)}</span>
                </span>
            </label>`;
        const $ = showScreen(`
            ${topbar()}
            ${header("Connect your phone", "Your phone keeps the keys. Choose the kind of account, then your phone shares its address with this site.")}
            <p class="field-label" id="type-label">Kind of account</p>
            <div class="choices" role="radiogroup" aria-labelledby="type-label">
                ${ACCOUNT_TYPES.map(choice).join("")}
            </div>
            <div class="number-row">
                <label for="number">Account number<span class="choice-line">3 for Account 3 on your phone</span></label>
                <div class="stepper">
                    <button id="number-down" type="button" aria-label="Previous account">\u2212</button>
                    <input id="number" inputmode="numeric" autocomplete="off" placeholder="Custom" value="${accountNumber(currentPath) ?? ""}">
                    <button id="number-up" type="button" aria-label="Next account">+</button>
                </div>
            </div>
            <details${accountNumber(currentPath) === null ? " open" : ""}>
                <summary>Advanced</summary>
                <label class="field-label" for="path">Derivation path</label>
                <input id="path" value="${escapeHtml(currentPath)}" autocomplete="off" spellcheck="false">
                <p class="muted" style="margin:6px 0 0">Set by the account number. Change it only for a key at a custom path.</p>
            </details>
            <p class="error" id="error" aria-live="polite"></p>
            <div class="spacer"></div>
            <button class="btn" id="next" type="button">Continue</button>
        `);
        const showSteps = () => {
            $("number-down").disabled = accountNumber($("path").value) === 1;
        };
        const setNumber = (number) => {
            $("number").value = number;
            $("path").value = accountPath(number);
            showSteps();
        };
        // From a custom path either button goes to Account 1.
        $("number-down").addEventListener("click", () =>
            setNumber(Math.max(1, (accountNumber($("path").value) ?? 2) - 1)),
        );
        $("number-up").addEventListener("click", () =>
            setNumber(Math.min(2 ** 31 - 1, (accountNumber($("path").value) ?? 0) + 1)),
        );
        // What is typed goes into the path as it is: Continue refuses one that is no number.
        $("number").addEventListener("input", () => {
            $("path").value = accountPath($("number").value.trim());
            showSteps();
        });
        $("path").addEventListener("input", () => {
            $("number").value = accountNumber($("path").value) ?? "";
            showSteps();
        });
        showSteps();
        $("next").addEventListener("click", () => {
            try {
                // The number field, unless it is empty because the path is a custom one.
                const standard = accountPath($("number").value.trim());
                if ($("path").value === standard && accountNumber(standard) === null) {
                    throw new Error("Enter the account's number from your phone, such as 1.");
                }
                pathBytes($("path").value);
                $("error").textContent = "";
                const keyType = document.querySelector('input[name="account-type"]:checked')?.value ?? DEFAULT_KEY_TYPE;
                resolve({ path: $("path").value.trim(), keyType });
            } catch (error) {
                $("error").textContent = error.message;
            }
        });
        $("cancel").addEventListener("click", () => reject(new Error("User cancelled")));
    });
}

/// The account to connect, one step of the flow. The accounts the index lists for the key, and
/// the key's own account (the implicit account of an ed25519 key, the universal account of an
/// ML-DSA-65 key), which always exists as an address: the first is chosen already, and Continue
/// says which account it connects. Typing an account in is the way out when the list is not the
/// one wanted: folded away under the list, and open when the index didn't answer (`lookedUp`
/// false), as the list may then be missing accounts.
async function promptForAccount(network, publicKey, ownAccountId, named, lookedUp = true) {
    await window.selector.ui.showIframe();
    return new Promise((resolve, reject) => {
        const ids = [...named, ownAccountId];
        const row = (id, i) => {
            const note =
                id === ownAccountId
                    ? isUniversalAccountId(id)
                        ? "Quantum-safe account of this key"
                        : "Implicit account of this key"
                    : "";
            return `
            <label class="choice account account-choice" for="account-${i}" data-account="${escapeHtml(id)}">
                <input type="radio" name="account" id="account-${i}" value="${escapeHtml(id)}"${i === 0 ? " checked" : ""}>
                <span class="choice-text"><span class="account-name">${escapeHtml(id)}</span>${note ? `<span class="choice-line account-note">${note}</span>` : ""}</span>
            </label>`;
        };
        const subtitle =
            ids.length > 1
                ? `Your phone's key opens ${ids.length} accounts on ${escapeHtml(network)}. Pick the one to use here.`
                : `Your phone's key opens this account on ${escapeHtml(network)}.`;
        const $ = showScreen(`
            ${topbar()}
            ${header(ids.length > 1 ? "Choose your account" : "Your account", subtitle)}
            <div class="choices" id="list" role="radiogroup" aria-label="Accounts" style="margin-top:14px">
                ${ids.map(row).join("")}
            </div>
            ${lookedUp ? "" : `<p class="muted" style="margin:10px 0 0">Your other accounts couldn't be loaded. If yours isn't listed, enter it below.</p>`}
            <details id="other"${lookedUp ? "" : " open"}>
                <summary>${lookedUp ? "My account isn't listed" : "Enter an account"}</summary>
                <label class="field-label" for="manual">An account that has your phone's key as a full-access key</label>
                <input id="manual" placeholder="${network === "testnet" ? "name.testnet" : "name.near"}" autocomplete="off" spellcheck="false">
            </details>
            <p class="error" id="error" aria-live="polite"></p>
            <div class="spacer"></div>
            <button class="btn" id="use" type="button"></button>
            <p class="muted" style="margin:8px 0 0;text-align:center" title="${escapeHtml(publicKey)}">Phone key ${escapeHtml(shortKey(publicKey))}</p>
        `);
        const short = (id) => (id.length > 22 ? `${id.slice(0, 8)}…${id.slice(-6)}` : id);
        const typed = () => ($("other").open ? $("manual").value.trim() : "");
        const chosen = () => typed() || document.querySelector('input[name="account"]:checked')?.value;
        // Continue names the account it connects: a typed one wins over the list.
        const sync = () => {
            const id = chosen();
            $("use").textContent = id ? `Continue as ${short(id)}` : "Continue";
            $("use").disabled = !id;
        };
        sync();
        $("list").addEventListener("change", () => {
            $("other").open = false;
            $("error").textContent = "";
            sync();
        });
        // Folded away again, the list's choice counts again.
        $("other").addEventListener("toggle", () => {
            if ($("other").open) $("manual").focus();
            else if (listed && !document.querySelector('input[name="account"]:checked')) listed.checked = true;
            sync();
        });
        // A typed account replaces the list's choice, which comes back when the field is cleared.
        let listed = document.querySelector('input[name="account"]:checked');
        $("manual").addEventListener("input", () => {
            $("error").textContent = "";
            const checked = document.querySelector('input[name="account"]:checked');
            if (checked) listed = checked;
            if (typed()) {
                if (checked) checked.checked = false;
            } else if (listed) {
                listed.checked = true;
            }
            sync();
        });
        $("manual").addEventListener("keydown", (event) => {
            if (event.key === "Enter") $("use").click();
        });
        $("use").addEventListener("click", async () => {
            const accountId = typed();
            if (!accountId) {
                resolve(chosen());
                return;
            }
            $("error").textContent = "";
            $("use").disabled = true;
            try {
                if (!(await hasFullAccessKey(network, accountId, publicKey))) {
                    throw new Error("Your phone's key isn't a full-access key of this account.");
                }
                resolve(accountId);
            } catch (error) {
                $("error").textContent = /does not exist/.test(error.message)
                    ? `${accountId} doesn't have your phone's key, or doesn't exist on ${network}. Add the key to the account as a full-access key first, or choose another account.`
                    : error.message;
                $("use").disabled = false;
            }
        });
        $("cancel").addEventListener("click", () => reject(new Error("User cancelled")));
    });
}

/// Copies a text field's whole text, from a click; false when the browser refuses. near-connect's
/// sandbox has no Clipboard API (its permission is the manifest's to give, and the iframe's origin
/// is opaque), but the older copy command works there.
async function copyFrom(field) {
    field.focus();
    field.select();
    try {
        if (document.execCommand("copy")) return true;
    } catch {
        // Not in this browser: the Clipboard API, then.
    }
    try {
        await navigator.clipboard.writeText(field.value);
        return true;
    } catch {
        return false;
    }
}

/// What to do when the copy button can't: the address is already selected.
function copyByHand() {
    if (isTouchDevice()) return "Touch and hold the address, then tap Copy.";
    const keys = /Mac/.test(navigator.platform) ? "⌘C" : "Ctrl+C";
    return `Your browser blocked the button. Press ${keys} to copy the address.`;
}

/// A universal account that does not exist yet: its first deposit creates it. The id is there to
/// copy; "Check again" resolves once the person says the deposit was sent (the caller looks the
/// account up again), Cancel rejects with the explanation.
async function promptForDeposit(network, accountId) {
    await window.selector.ui.showIframe();
    return new Promise((resolve, reject) => {
        const $ = showScreen(`
            ${topbar()}
            ${header("Fund the account first", "A quantum-safe account is created by its first deposit. Its first transaction then activates it with your phone's key.")}
            <ol class="steps">
                <li><span class="n">1</span><span><b>Copy</b> the account's address below.</span></li>
                <li><span class="n">2</span><span><b>Send NEAR</b> to it on ${escapeHtml(network)} from any wallet or exchange. 0.1 NEAR covers its storage.</span></li>
                <li><span class="n">3</span><span>Come back and press <b>I've sent it</b>.</span></li>
            </ol>
            <textarea id="account" class="copyable" rows="2" readonly aria-label="The account's address" style="margin-top:14px">${escapeHtml(accountId)}</textarea>
            <button class="btn quiet" id="copy" type="button">Copy the address</button>
            <p class="progress" id="note" aria-live="polite"></p>
            <div class="spacer"></div>
            <button class="btn" id="check" type="button">I've sent it</button>
        `);
        let copied = null;
        $("copy").addEventListener("click", async () => {
            const done = await copyFrom($("account"));
            $("note").textContent = done ? "" : copyByHand();
            $("copy").textContent = done ? "Copied" : "Copy the address";
            clearTimeout(copied);
            if (!done) return;
            copied = setTimeout(() => {
                const button = $("copy");
                if (button) button.textContent = "Copy the address";
            }, 2000);
        });
        $("check").addEventListener("click", () => resolve());
        $("cancel").addEventListener("click", () =>
            reject(
                new Error(
                    `Send NEAR to ${accountId} first: the account is created by its first deposit, then it activates itself.`,
                ),
            ),
        );
    });
}

// MARK: - The wallet

class NearSignerQRWallet {
    async getDerivationPath() {
        return (await window.selector.storage.get(STORAGE_PATH)) || DEFAULT_PATH;
    }

    /// The account type the connect screen starts with: the last one chosen, quantum-safe for a
    /// new connection. Requests for a connected account follow its key instead (signBytes).
    async getKeyType() {
        return (await window.selector.storage.get(STORAGE_KEY_TYPE)) || DEFAULT_KEY_TYPE;
    }

    async getAccounts() {
        const json = await window.selector.storage.get(STORAGE_ACCOUNTS);
        if (!json) return [];
        try {
            return JSON.parse(json);
        } catch {
            return [];
        }
    }

    async ensureAccounts() {
        const accounts = await this.getAccounts();
        if (accounts.length === 0) throw new Error("No account connected");
        return accounts;
    }

    async connect(params) {
        const network = params?.network || "mainnet";
        const { path, keyType } = await promptForConnection(await this.getDerivationPath(), await this.getKeyType());
        stepDone();
        const keyBytes = await requestFromPhone({
            kind: "publicKey",
            path,
            keyType,
            title: "Share the address",
            detail: "Your iPhone shares the account's address with this site.",
        });
        // 32 bytes of ed25519 key, or 1952 of ML-DSA-65, of the type asked for: a phone that does
        // not know the flag answers with its classic key.
        if (keyBytes.length !== 32 && keyBytes.length !== 1952) {
            throw new Error("The phone did not answer with a public key.");
        }
        const publicKey = publicKeyString(keyBytes);
        if (phoneKeyType(publicKey) !== keyType) {
            throw new Error(
                keyType === "ml-dsa-65"
                    ? "The phone answered with a classic key: its NEAR Signer has no quantum-safe accounts yet. Update the app, or connect with Classic (ed25519)."
                    : "The phone answered with a quantum-safe key, not the classic one asked for.",
            );
        }
        const ownAccountId = accountIdForPublicKey(publicKey);
        await showLoading("Finding your accounts…", `Accounts on ${network} that your phone's key opens`);
        const { ids, answered } = await accountsForKey(network, publicKey);
        const named = ids.filter((id) => id !== ownAccountId);
        const accountId = await promptForAccount(network, publicKey, ownAccountId, named, answered);
        stepDone();
        const accounts = [{ accountId, publicKey }];
        await window.selector.storage.set(STORAGE_ACCOUNTS, JSON.stringify(accounts));
        await window.selector.storage.set(STORAGE_PATH, path);
        await window.selector.storage.set(STORAGE_KEY_TYPE, keyType);
        if (params?.addFunctionCallKey) {
            await this.addFunctionCallKey(params.addFunctionCallKey, accountId, publicKey, path, network);
        }
        return { accounts, path };
    }

    /// Apps ask for a key limited to their contract at sign-in; the phone shows the AddKey.
    async addFunctionCallKey(keyParams, accountId, publicKey, path, network) {
        const { contractId, publicKey: appKey, allowMethods, gasAllowance } = keyParams;
        const methodNames = allowMethods?.anyMethod ? [] : (allowMethods?.methodNames ?? []);
        await this.ensureActivated(network, { accountId, publicKey }, path);
        const { accessKey, block } = await accessKeyAndBlock(network, accountId, publicKey);
        const transaction = buildTransaction({
            signerId: accountId,
            publicKey,
            nonce: BigInt(accessKey.nonce) + 1n,
            receiverId: accountId,
            blockHash: block.header.hash,
            actions: [
                {
                    type: "AddKey",
                    params: {
                        publicKey: appKey,
                        accessKey: {
                            permission: { receiverId: contractId, methodNames, allowance: gasAllowance ?? null },
                        },
                    },
                },
            ],
        });
        const signature = await this.signBytes(
            "transaction",
            transaction,
            path,
            publicKey,
            "Add the app's key",
            "A key limited to this contract, for the app:",
            contractId,
        );
        await sendTransaction(network, withSignature(transaction, signature));
    }

    /// Asks the phone for a signature over `bytes` by the account's key, `publicKey`, whose type
    /// names the tree at `path`, and checks it: 64 bytes for an ed25519 key, verified here when
    /// the browser can; 3309 for an ML-DSA-65 key, which WebCrypto cannot verify, so the phone is
    /// trusted and the network verifies.
    async signBytes(kind, bytes, path, publicKey, title, detail, account) {
        const signature = await requestFromPhone({
            kind,
            path,
            keyType: phoneKeyType(publicKey),
            payload: bytes,
            title,
            detail,
            account,
        });
        const key = publicKeyBytes(publicKey);
        const expected = key[0] === 2 ? 3309 : 64;
        if (signature.length !== expected) throw new Error("The phone did not answer with a signature for this key.");
        const prefix = kind === "nep413" ? NEP413_PREFIX : kind === "nep366" ? NEP366_PREFIX : new Uint8Array(0);
        if (key[0] === 0) await verifySignature(key.subarray(1), await sha256(concat(prefix, bytes)), signature);
        return signature;
    }

    /// Before a universal account's first transaction or delegate action: nothing for any other
    /// account, or for one that is active. On mainnet the account sponsor creates or activates it
    /// first (activateThroughSponsor). Otherwise, one that does not exist yet needs a deposit, asked
    /// for on the screen; one that is funded but uninitialized gets its bootstrap transaction (NEP-655):
    /// signer and receiver the account itself, the key the phone's, the nonce the one the deposit
    /// set, and one action, UniversalStateInit with the key-only state init the id was derived
    /// from. The phone shows it as "Activate the account"; once it is final, the app's request
    /// goes on with a fresh nonce.
    async ensureActivated(network, account, path) {
        if (!isUniversalAccountId(account.accountId)) return;
        await showLoading("Checking the account…");
        let state = await universalAccountState(network, account.accountId);
        if (state.state === "active") return;
        const stateInit = keyOnlyStateInit(publicKeyHandleBytes(account.publicKey));
        if (universalAccountId(stateInit) !== account.accountId) {
            throw new Error(`${account.accountId} is not the account of the phone's key: it can't activate it.`);
        }
        await showLoading("Activating the account…", "Free, through the NEAR account sponsor");
        if (await activateThroughSponsor(network, stateInit)) {
            await waitForAccessKey(network, account.accountId, account.publicKey);
            return;
        }
        // A deposit to wait for is a step of its own; the activation that follows, two more.
        const unfunded = state.state === "missing";
        if (unfunded) addSteps(1);
        while (state.state === "missing") {
            await promptForDeposit(network, account.accountId);
            await showLoading("Checking the account…");
            state = await universalAccountState(network, account.accountId);
        }
        if (unfunded) stepDone();
        if (state.state !== "uninitialized") return;
        addSteps(2);
        const block = await rpc(network, "block", { finality: "final" });
        const transaction = buildTransaction({
            signerId: account.accountId,
            publicKey: account.publicKey,
            nonce: state.bootstrapNonce + 1n,
            receiverId: account.accountId,
            blockHash: block.header.hash,
            actions: [{ type: "UniversalStateInit", params: { stateInit, deposit: 0n } }],
        });
        const signature = await this.signBytes(
            "transaction",
            transaction,
            path,
            account.publicKey,
            "Activate the account",
            "The account's first transaction sets it up with the phone's key, once. The app's request comes next.",
            account.accountId,
        );
        await showLoading("Activating the account…", "Waiting for the network");
        const outcome = await sendTransaction(network, withSignature(transaction, signature));
        const failure = outcomeFailure(outcome, network);
        if (failure) throw new Error(`Activating the account failed: ${failure}`);
        await waitForAccessKey(network, account.accountId, account.publicKey);
    }

    /// Each method runs as one flow: its steps are counted across all its screens (`inFlow`).
    /// A connection is the account type, the phone's address (two steps) and the account; the
    /// app's key, when it asks for one, two more.
    async signIn(params) {
        try {
            return await inFlow(params?.addFunctionCallKey ? 6 : 4, async () => {
                const { accounts } = await this.connect(params);
                await showSuccess("Connected", accounts[0].accountId);
                return accounts;
            });
        } finally {
            window.selector.ui.hideIframe();
        }
    }

    async signInAndSignMessage(params) {
        // A message the phone could not sign is refused before the phone is asked for its key.
        const { message, recipient, nonce } = params.messageParams ?? {};
        const payload = nep413Payload({ message, recipient, nonce: nep413Nonce(nonce) });
        try {
            return await inFlow(params?.addFunctionCallKey ? 8 : 6, async () => {
                const { accounts, path } = await this.connect(params);
                const signature = await this.signBytes(
                    "nep413",
                    payload,
                    path,
                    accounts[0].publicKey,
                    "Sign in",
                    "The app's sign-in message, for",
                    recipient,
                );
                await showSuccess("Signed in", accounts[0].accountId);
                return accounts.map((account) => ({
                    ...account,
                    signedMessage: {
                        accountId: account.accountId,
                        publicKey: account.publicKey,
                        signature: bytesToBase64(signature),
                    },
                }));
            });
        } finally {
            window.selector.ui.hideIframe();
        }
    }

    async signOut() {
        await window.selector.storage.remove(STORAGE_ACCOUNTS);
        await window.selector.storage.remove(STORAGE_PATH);
        await window.selector.storage.remove(STORAGE_KEY_TYPE);
        return true;
    }

    async signAndSendTransaction(params) {
        const [account] = await this.ensureAccounts();
        const network = params.network || "mainnet";
        try {
            return await inFlow(2, async () => {
                const path = await this.getDerivationPath();
                await this.ensureActivated(network, account, path);
                await showLoading("Preparing the transaction…");
                const { accessKey, block } = await accessKeyAndBlock(network, account.accountId, account.publicKey);
                return this.signAndSend(network, account, path, {
                    receiverId: params.receiverId,
                    actions: params.actions,
                    nonce: BigInt(accessKey.nonce) + 1n,
                    blockHash: block.header.hash,
                });
            });
        } finally {
            window.selector.ui.hideIframe();
        }
    }

    /// A batch: two steps per transaction, one flow. Each is sent before the next is shown, and
    /// a success says which step is next.
    async signAndSendTransactions(params) {
        const [account] = await this.ensureAccounts();
        const network = params.network || "mainnet";
        try {
            return await inFlow(2 * params.transactions.length, async () => {
                const path = await this.getDerivationPath();
                await this.ensureActivated(network, account, path);
                await showLoading("Preparing the transactions…");
                const { accessKey, block } = await accessKeyAndBlock(network, account.accountId, account.publicKey);
                let nonce = BigInt(accessKey.nonce);
                const results = [];
                for (const [i, transaction] of params.transactions.entries()) {
                    nonce += 1n;
                    results.push(
                        await this.signAndSend(
                            network,
                            account,
                            path,
                            {
                                receiverId: transaction.receiverId,
                                actions: transaction.actions,
                                nonce,
                                blockHash: block.header.hash,
                            },
                            params.transactions.length > 1
                                ? `Transaction ${i + 1} of ${params.transactions.length}`
                                : "",
                        ),
                    );
                }
                return results;
            });
        } finally {
            window.selector.ui.hideIframe();
        }
    }

    /// One transaction: signed on the phone, sent, and its outcome returned.
    async signAndSend(network, account, path, { receiverId, actions, nonce, blockHash }, label = "") {
        const transaction = buildTransaction({
            signerId: account.accountId,
            publicKey: account.publicKey,
            nonce,
            receiverId,
            blockHash,
            actions,
        });
        const signature = await this.signBytes(
            "transaction",
            transaction,
            path,
            account.publicKey,
            label ? `Sign the transaction (${label.replace("Transaction ", "")})` : "Sign the transaction",
            "To",
            receiverId,
        );
        await showLoading("Sending the transaction…", "Usually a few seconds");
        const outcome = await sendTransaction(network, withSignature(transaction, signature));
        if (!outcomeFailure(outcome, network)) await showSuccess(label ? `${label} sent` : "Sent", `To ${receiverId}`);
        return outcome;
    }

    async signDelegateActions(params) {
        const [account] = await this.ensureAccounts();
        const network = params.network || "mainnet";
        const count = params.delegateActions.length;
        try {
            return await inFlow(2 * count, async () => {
                const path = await this.getDerivationPath();
                // A relayer's transaction carries the delegate action, but the account's key must
                // be on the chain for it: an uninitialized universal account activates first.
                await this.ensureActivated(network, account, path);
                const { accessKey, block } = await accessKeyAndBlock(network, account.accountId, account.publicKey);
                let nonce = BigInt(accessKey.nonce);
                const maxBlockHeight = BigInt(block.header.height) + MAX_BLOCK_HEIGHT_INCREMENT;
                const signedDelegateActions = [];
                for (const [i, { receiverId, actions }] of params.delegateActions.entries()) {
                    nonce += 1n;
                    const delegate = buildDelegateAction({
                        senderId: account.accountId,
                        receiverId,
                        actions,
                        nonce,
                        maxBlockHeight,
                        publicKey: account.publicKey,
                    });
                    const signature = await this.signBytes(
                        "nep366",
                        delegate,
                        path,
                        account.publicKey,
                        count > 1 ? `Sign the transaction (${i + 1} of ${count})` : "Sign the transaction",
                        "Relayed by the app, which pays the fee. To",
                        receiverId,
                    );
                    signedDelegateActions.push(bytesToBase64(withSignature(delegate, signature)));
                }
                await showSuccess("Signed", "The app sends it on for you.");
                return { signedDelegateActions };
            });
        } finally {
            window.selector.ui.hideIframe();
        }
    }

    async signMessage(params) {
        const [account] = await this.ensureAccounts();
        const path = await this.getDerivationPath();
        const payload = nep413Payload({
            message: params.message,
            recipient: params.recipient,
            nonce: nep413Nonce(params.nonce),
            callbackUrl: params.callbackUrl,
        });
        try {
            return await inFlow(2, async () => {
                const signature = await this.signBytes(
                    "nep413",
                    payload,
                    path,
                    account.publicKey,
                    "Sign the message",
                    "For",
                    params.recipient,
                );
                await showSuccess("Signed", `The app has your signature as ${account.accountId}.`);
                return {
                    accountId: account.accountId,
                    publicKey: account.publicKey,
                    signature: bytesToBase64(signature),
                };
            });
        } finally {
            window.selector.ui.hideIframe();
        }
    }
}

window.selector.ready(new NearSignerQRWallet());

/// Raw DEFLATE of a payload worth compressing (64 bytes or more, and smaller once compressed),
/// or undefined: contract code shrinks about three times, a transfer not at all. Browsers without
/// CompressionStream send the payload as it is.
async function deflateIfSmaller(payload) {
    if (payload.length < 64 || typeof CompressionStream === "undefined") return undefined;
    try {
        const stream = new Blob([payload]).stream().pipeThrough(new CompressionStream("deflate-raw"));
        const deflated = new Uint8Array(await new Response(stream).arrayBuffer());
        // Four bytes of the message hold the inflated length.
        return deflated.length + 4 < payload.length ? deflated : undefined;
    } catch {
        return undefined;
    }
}
