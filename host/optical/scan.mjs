// Reading the phone's answer on the computer. The phone shows one QR code, or a loop of them for
// an answer longer than one holds (optical.mjs's ResponseReceiver assembles what is read here);
// this reads them from a live camera, or from a photo: a file input with `capture` opens the
// camera on a phone or tablet, so the photo is taken in place, and needs no camera permission
// (near-connect's sandbox grants none). Browser only. The browser's BarcodeDetector decodes where
// it reads QR codes (Chrome, Edge, Android); elsewhere jsQR does (vendor/jsQR.js, loaded as a
// script before this module), so Safari and Firefox read codes too. Shared by index.html and the
// near-connect executor.

/// A phone or tablet runs this: a photo taken in place beats a live stream there.
export function isTouchDevice() {
    return typeof matchMedia === "function" && matchMedia("(pointer: coarse)").matches;
}

let detectorPromise = null;

/// The decoder: from an image source (a video, a canvas, an ImageBitmap) to the QR codes in it,
/// each `{ text, corners }`, the corners four `{ x, y }` in the source's pixels (top left, top
/// right, bottom right, bottom left) or null when the decoder gives none. `thorough` tries more
/// sizes, for a photo. Resolved once per page; null when the browser has neither BarcodeDetector
/// nor jsQR.
export function codeDetector() {
    detectorPromise ??= (async () => {
        try {
            const Detector = globalThis.BarcodeDetector;
            if (typeof Detector === "function" && (await Detector.getSupportedFormats()).includes("qr_code")) {
                const detector = new Detector({ formats: ["qr_code"] });
                return async (source) =>
                    (await detector.detect(source)).map((code) => ({
                        text: code.rawValue,
                        corners:
                            code.cornerPoints?.length === 4 ? code.cornerPoints.map(({ x, y }) => ({ x, y })) : null,
                    }));
            }
        } catch {
            // No usable BarcodeDetector; jsQR below.
        }
        return typeof globalThis.jsQR === "function"
            ? async (source, options) => decodeWithJsQR(source, options)
            : null;
    })();
    return detectorPromise;
}

/// Where black starts, as a share of the picture's white, tried in turn until a code reads. A webcam
/// exposes for the room, so a phone's bright screen is washed out: its black squares come out light,
/// and only the top of the range tells them from white. 0 leaves the picture as it is.
const BLACK_POINTS = [0.55, 0.8, 0.25, 0];
/// The one that read last: the next picture is most likely lit the same.
let blackPoint = BLACK_POINTS[0];
/// Kept between looks: a new canvas for each is slow in Safari.
let scratch = null;

/// jsQR over the pixels of `source`, scaled to at most `side` pixels on the long side, one size
/// after another until a code reads. A 12-megapixel photo takes seconds at full size and reads as
/// well around 1 000; a code small in the frame wants more; a video frame gets one size, the one
/// `openCamera` asks for: the squares of a long answer's codes are too small at less.
function decodeWithJsQR(source, { thorough = false } = {}) {
    const width = source.videoWidth ?? source.naturalWidth ?? source.width;
    const height = source.videoHeight ?? source.naturalHeight ?? source.height;
    if (!width || !height) return [];
    const sides = thorough ? [1000, 1600, 640] : [1280];
    const scales = [...new Set(sides.map((side) => Math.min(1, side / Math.max(width, height))))];
    scratch ??= document.createElement("canvas").getContext("2d", { willReadFrequently: true });
    const { canvas } = scratch;
    for (const scale of scales) {
        const [w, h] = [Math.round(width * scale), Math.round(height * scale)];
        if (canvas.width !== w) canvas.width = w;
        if (canvas.height !== h) canvas.height = h;
        scratch.drawImage(source, 0, 0, w, h);
        const image = scratch.getImageData(0, 0, w, h);
        const { darkest, white } = darkestChannel(image.data);
        for (const share of [blackPoint, ...BLACK_POINTS.filter((other) => other !== blackPoint)]) {
            stretch(darkest, white * share, white, image.data);
            // The phone never shows a light code on a dark ground; a photo may be of anything.
            const code = globalThis.jsQR(image.data, w, h, {
                inversionAttempts: thorough ? "attemptBoth" : "dontInvert",
            });
            if (!code?.data) continue;
            blackPoint = share;
            const { topLeftCorner, topRightCorner, bottomRightCorner, bottomLeftCorner } = code.location ?? {};
            const corners = [topLeftCorner, topRightCorner, bottomRightCorner, bottomLeftCorner];
            return [
                {
                    text: code.data,
                    corners: corners.every(Boolean)
                        ? corners.map(({ x, y }) => ({ x: x / scale, y: y / scale }))
                        : null,
                },
            ];
        }
    }
    return [];
}

/// Each pixel's darkest channel, and the picture's white (the level only 1% of pixels pass). Where
/// glare fills a black square, it fills one channel last, so that one still shows the square.
function darkestChannel(rgba) {
    const darkest = new Uint8Array(rgba.length / 4);
    const histogram = new Uint32Array(256);
    for (let i = 0; i < darkest.length; i++) {
        const level = Math.min(rgba[4 * i], rgba[4 * i + 1], rgba[4 * i + 2]);
        darkest[i] = level;
        histogram[level] += 1;
    }
    let white = 255;
    for (let above = histogram[255]; white > 1 && above < darkest.length / 100; above += histogram[white]) white -= 1;
    return { darkest, white };
}

/// Writes `levels` to `rgba` as grays, with `black` and below at 0 and `white` and above at 255.
function stretch(levels, black, white, rgba) {
    const gain = 255 / (white - black);
    for (let i = 0; i < levels.length; i++) {
        // A clamped array: what falls outside 0 to 255 stops there.
        rgba[4 * i] = rgba[4 * i + 1] = rgba[4 * i + 2] = (levels[i] - black) * gain;
    }
}

/// The texts of the QR codes in a photo (a File or Blob from a file input).
export async function codesInPhoto(file) {
    const detect = await codeDetector();
    if (!detect) throw new Error("This browser can't read QR codes from a photo. Type the code instead.");
    const bitmap = await createImageBitmap(file);
    try {
        return (await detect(bitmap, { thorough: true })).map((code) => code.text);
    } finally {
        bitmap.close();
    }
}

/// Asked of every camera. Left alone, browsers give 640 × 480, where a quantum-safe answer's codes
/// often don't read. "ideal" never fails: a camera without the size gives its nearest.
const CAMERA_SIZE = { width: { ideal: 1280 }, height: { ideal: 720 } };

/// Opens the camera: the one facing away on a phone or tablet (the NEAR Signer phone is held in
/// front of it), the one facing the user on a computer (the phone is held up to the screen), or the
/// one with `deviceId`. The error's message is for the screen: no camera, permission refused, or a
/// host that gives the page no camera, as near-connect's sandbox does; a photo or typing is the way
/// then.
export async function openCamera(deviceId) {
    if (!navigator.mediaDevices?.getUserMedia) {
        throw new Error("This browser gives the page no camera. Read a photo of the code, or type it.");
    }
    try {
        return await navigator.mediaDevices.getUserMedia({
            video: {
                ...(deviceId
                    ? { deviceId: { exact: deviceId } }
                    : { facingMode: isTouchDevice() ? "environment" : "user" }),
                ...CAMERA_SIZE,
            },
        });
    } catch (error) {
        const why =
            error.name === "NotAllowedError"
                ? "the camera isn't allowed here"
                : error.name === "NotFoundError"
                  ? "there is no camera"
                  : error.message;
        throw new Error(`Camera: ${why}. Read a photo of the code, or type it.`, { cause: error });
    }
}

/// Reads the codes in a playing video, resting `every` ms between looks (short: a loop's codes change
/// several times a second), and calls `onCodes(texts, codes)` with each non-empty batch (the texts, and
/// the codes with their corners), until the returned function is called.
export function scanVideo(video, onCodes, every = 30) {
    let stopped = false;
    (async () => {
        const detect = await codeDetector();
        while (!stopped && detect) {
            try {
                if (video.readyState >= 2) {
                    const codes = await detect(video, { thorough: false });
                    if (codes.length > 0 && !stopped)
                        onCodes(
                            codes.map((code) => code.text),
                            codes,
                        );
                }
            } catch {
                // A frame that could not be read; the next one will do.
            }
            await new Promise((resolve) => setTimeout(resolve, every));
        }
    })();
    return () => {
        stopped = true;
    };
}
