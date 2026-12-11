// Byte-level checks shared by the media Edge Function. They run on bytes that
// the service role downloaded from private Storage and never log them.
import jpeg from "npm:jpeg-js@0.4.4";

/** Baseline JPEG with JFIF APP0 only: no EXIF, XMP, ICC or comments. */
export function jpegBytesAreSafe(bytes: Uint8Array, maxBytes: number, maxEdge: number) {
  if (bytes.length < 32 || bytes.length > maxBytes ||
    bytes[0] !== 0xff || bytes[1] !== 0xd8 ||
    bytes.at(-2) !== 0xff || bytes.at(-1) !== 0xd9) return false;
  let offset = 2;
  let scan = false;
  let frame = false;
  while (offset < bytes.length) {
    if (bytes[offset++] !== 0xff) return false;
    while (bytes[offset] === 0xff) offset++;
    const marker = bytes[offset++];
    if (scan && (marker === 0 || (marker >= 0xd0 && marker <= 0xd7))) continue;
    if (marker === 0xd9) break;
    if (scan || offset + 2 > bytes.length ||
      ![0xe0, 0xdb, 0xc0, 0xc4, 0xdd, 0xda].includes(marker)) return false;
    const length = (bytes[offset] << 8) | bytes[offset + 1];
    if (length < 2 || offset + length > bytes.length) return false;
    if (marker === 0xe0 &&
      (length !== 16 || bytes.subarray(offset + 2, offset + 7).join() !== "74,70,73,70,0")) return false;
    if (marker === 0xc0) {
      if (frame || length < 11 || bytes[offset + 2] !== 8) return false;
      const height = (bytes[offset + 3] << 8) | bytes[offset + 4];
      const width = (bytes[offset + 5] << 8) | bytes[offset + 6];
      if (width < 1 || height < 1 || width > maxEdge || height > maxEdge) return false;
      frame = true;
    }
    offset += length;
    if (marker === 0xda) {
      if (!frame) return false;
      scan = true;
    }
    if (scan) {
      while (offset < bytes.length - 1) {
        if (bytes[offset++] !== 0xff) continue;
        const sentinel = bytes[offset++];
        if (sentinel === 0 || (sentinel >= 0xd0 && sentinel <= 0xd7)) continue;
        if (sentinel !== 0xd9 || offset !== bytes.length) return false;
        try {
          jpeg.decode(bytes, {
            useTArray: true,
            tolerantDecoding: false,
            maxResolutionInMP: Math.ceil((maxEdge * maxEdge) / 1_000_000) + 1,
            maxMemoryUsageInMB: 96,
          });
          return true;
        } catch {
          return false;
        }
      }
      return false;
    }
  }
  return false;
}

type Box = { type: string; start: number; header: number; end: number };

// Fragmented files (moof, mfra, sidx, styp) are refused: the app shares
// plain MPEG-4 files, and fragments could carry a longer timeline or metadata.
const topLevel = new Set(["ftyp", "moov", "mdat", "free", "skip", "wide", "pdin"]);
const containers = new Set(["moov", "trak", "mdia", "minf", "stbl", "edts", "dinf", "mvex"]);
// Metadata boxes can hold location, device and editing details. The app
// turns them into `free` boxes before upload; anything left is rejected.
const forbidden = new Set(["udta", "meta", "uuid", "XMP_", "ilst", "keys"]);
const brands = new Set([
  "M4A ", "M4B ", "mp41", "mp42", "isom", "iso2", "iso4", "iso5", "iso6", "avc1", "3gp4", "3gp5", "dash", "MSNV",
]);

function ascii(bytes: Uint8Array, at: number) {
  return String.fromCharCode(bytes[at], bytes[at + 1], bytes[at + 2], bytes[at + 3]);
}

function boxes(bytes: Uint8Array, view: DataView, start: number, end: number): Box[] | null {
  const out: Box[] = [];
  let offset = start;
  while (offset < end) {
    if (offset + 8 > end) return null;
    let size = view.getUint32(offset);
    let header = 8;
    if (size === 1) {
      if (offset + 16 > end || view.getUint32(offset + 8) !== 0) return null;
      size = view.getUint32(offset + 12);
      header = 16;
    } else if (size === 0) {
      size = end - offset;
    }
    if (size < header || offset + size > end) return null;
    out.push({ type: ascii(bytes, offset + 4), start: offset, header, end: offset + size });
    if (out.length > 4096) return null;
    offset += size;
  }
  return out;
}

/**
 * Checks an MPEG-4 audio (m4a) or video (mp4) file: a well-formed box tree,
 * a known brand, no metadata boxes and the expected tracks. Returns the
 * duration in milliseconds from `mvhd`, or null when the file is unsafe.
 */
export function isoMediaDuration(bytes: Uint8Array, kind: "audio" | "video"): number | null {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const top = boxes(bytes, view, 0, bytes.length);
  if (!top || top.length < 2 || top[0].type !== "ftyp" || top[0].end - top[0].start < 16) return null;
  if (!brands.has(ascii(bytes, top[0].start + top[0].header))) return null;
  if (top.some((box) => !topLevel.has(box.type))) return null;
  const movies = top.filter((box) => box.type === "moov");
  if (movies.length !== 1 || !top.some((box) => box.type === "mdat")) return null;
  let duration: number | null = null;
  const handlers = new Set<string>();
  let ok = true;
  const walk = (box: Box, depth: number) => {
    if (!ok) return;
    if (depth > 8) {
      ok = false;
      return;
    }
    const children = boxes(bytes, view, box.start + box.header, box.end);
    if (!children) {
      ok = false;
      return;
    }
    for (const child of children) {
      const body = child.start + child.header;
      if (forbidden.has(child.type)) {
        ok = false;
        return;
      }
      if (child.type === "mvhd") {
        if (duration !== null || child.end - body < 32) {
          ok = false;
          return;
        }
        const version = bytes[body];
        const scale = view.getUint32(body + (version === 1 ? 20 : 12));
        const length = version === 1
          ? view.getUint32(body + 24) * 2 ** 32 + view.getUint32(body + 28)
          : view.getUint32(body + 16);
        if (scale === 0 || (version !== 0 && version !== 1)) {
          ok = false;
          return;
        }
        duration = Math.round(length * 1000 / scale);
      } else if (child.type === "hdlr") {
        if (child.end - body < 12) {
          ok = false;
          return;
        }
        if (box.type === "mdia") handlers.add(ascii(bytes, body + 8));
      } else if (containers.has(child.type)) {
        walk(child, depth + 1);
      }
    }
  };
  walk(movies[0], 0);
  if (!ok || duration === null || duration < 1) return null;
  if (kind === "audio" && (!handlers.has("soun") || handlers.has("vide"))) return null;
  if (kind === "video" && !handlers.has("vide")) return null;
  return duration;
}

export async function sha256Hex(bytes: Uint8Array) {
  return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
    (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export async function equalSecret(candidate: string, secret: string) {
  const encoder = new TextEncoder();
  const [first, second] = await Promise.all([candidate, secret].map(async (value) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)))
  ));
  let difference = 0;
  for (let index = 0; index < first.length; index++) difference |= first[index] ^ second[index];
  return difference === 0;
}
