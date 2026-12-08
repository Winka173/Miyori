import jpeg from "npm:jpeg-js@0.4.4";

const bucket = "miyori-shared-photos";
const maxBytes = 6_000_000;
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const api = Deno.env.get("SUPABASE_URL") ?? "";
const publicKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

function headers(token: string) {
  return {
    apikey: token === serviceKey ? serviceKey : publicKey,
    authorization: `Bearer ${token}`,
    "content-type": "application/json",
  };
}

function rpc(name: string, input: object, token = serviceKey) {
  return fetch(`${api}/rest/v1/rpc/miyori_v3_${name}`, {
    method: "POST", headers: headers(token), body: JSON.stringify(input),
    signal: AbortSignal.timeout(8_000),
  });
}

async function equalSecret(candidate: string, secret: string) {
  const encoder = new TextEncoder();
  const [first, second] = await Promise.all([candidate, secret].map(async (value) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)))
  ));
  let difference = 0;
  for (let index = 0; index < first.length; index++) difference |= first[index] ^ second[index];
  return difference === 0;
}

function photoBytesAreSafe(bytes: Uint8Array, maxEdge: number) {
  if (bytes.length < 32 || bytes.length > maxBytes ||
    bytes[0] !== 0xff || bytes[1] !== 0xd8 ||
    bytes.at(-2) !== 0xff || bytes.at(-1) !== 0xd9) return false;
  // Accept the pixels and structural JPEG segments used by the app's baseline
  // encoder. Keep metadata segments and comments out of published objects.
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
      // Baseline JPEG entropy data may contain stuffed FF bytes and restarts.
      while (offset < bytes.length - 1) {
        if (bytes[offset++] !== 0xff) continue;
        const sentinel = bytes[offset++];
        if (sentinel === 0 || (sentinel >= 0xd0 && sentinel <= 0xd7)) continue;
        if (sentinel !== 0xd9 || offset !== bytes.length) return false;
        try {
          jpeg.decode(bytes, {
            useTArray: true,
            tolerantDecoding: false,
            maxResolutionInMP: maxEdge === 4096 ? 17 : 5,
            maxMemoryUsageInMB: maxEdge === 4096 ? 128 : 64,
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

async function publish(request: Request) {
  const token = request.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token || token === serviceKey) return new Response(null, { status: 401 });
  const profile = await fetch(`${api}/auth/v1/user`, {
    headers: headers(token), signal: AbortSignal.timeout(6_000),
  });
  if (!profile.ok) return new Response(null, { status: 401 });
  const { id: actor } = await profile.json();
  const input = await request.json().catch(() => null);
  if (!input || typeof input.room !== "string" || typeof input.photo !== "string" ||
    !uuid.test(input.room) || !uuid.test(input.photo)) return new Response(null, { status: 400 });
  const { room, photo } = input;
  const approval = await rpc("photo_verification_claim", { room, photo }, token);
  if (!approval.ok) return new Response(null, { status: approval.status === 403 ? 403 : 503 });
  const claim = await approval.json();
  if (claim.status === "ready") return Response.json({ status: "ready" });
  if (claim.status === "expired") return Response.json({ status: "expired" }, { status: 409 });
  if (claim.status !== "reserved" || claim.path !== `${room}/${photo}.jpg`) {
    return new Response(null, { status: 403 });
  }
  const object = await fetch(`${api}/storage/v1/object/authenticated/${bucket}/${claim.path}`, {
    headers: headers(serviceKey), signal: AbortSignal.timeout(10_000),
  });
  if (object.status === 404 || object.status === 400) {
    return Response.json({ status: "waiting" }, { status: 409 });
  }
  if (!object.ok) return new Response(null, { status: 503 });
  const declared = Number(object.headers.get("content-length"));
  if (declared < 32 || declared > maxBytes) {
    await object.body?.cancel();
    return Response.json({ status: "invalid" }, { status: 422 });
  }
  const bytes = new Uint8Array(await object.arrayBuffer());
  if (declared !== bytes.byteLength || !photoBytesAreSafe(bytes, claim.max_edge === 4096 ? 4096 : 2048)) {
    return Response.json({ status: "invalid" }, { status: 422 });
  }
  const digest = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
    (byte) => byte.toString(16).padStart(2, "0")).join("");
  if (digest !== claim.sha256) return Response.json({ status: "invalid" }, { status: 422 });
  const finalized = await rpc("photo_publish", { room, photo, actor, verified_size: bytes.byteLength });
  if (!finalized.ok) return new Response(null, { status: finalized.status === 403 ? 403 : 503 });
  return await finalized.json()
    ? Response.json({ status: "ready" })
    : Response.json({ status: "expired" }, { status: 409 });
}

async function cleanup(request: Request) {
  const secret = Deno.env.get("MIYORI_PHOTO_CRON_SECRET") ?? "";
  if (secret.length < 32 || !await equalSecret(request.headers.get("x-miyori-cron") ?? "", secret)) {
    return new Response(null, { status: 403 });
  }
  const batch = await rpc("photo_cleanup_batch", {});
  if (!batch.ok) return new Response(null, { status: 503 });
  const items = (await batch.json()) as { id: string; path: string }[];
  if (!items.length) return Response.json({ deleted: 0 });
  const removed = await fetch(`${api}/storage/v1/object/${bucket}`, {
    method: "DELETE", headers: headers(serviceKey),
    body: JSON.stringify({ prefixes: items.map((item) => item.path) }),
    signal: AbortSignal.timeout(12_000),
  });
  if (!removed.ok) return new Response(null, { status: 503 });
  let deleted = 0;
  for (const item of items) {
    const ack = await rpc("photo_cleanup_ack", { photo: item.id });
    if (ack.ok && await ack.json()) deleted++;
  }
  return Response.json({ deleted }, { status: deleted === items.length ? 200 : 503 });
}

Deno.serve({
  hostname: Deno.env.get("MIYORI_PHOTOS_BIND") ?? "0.0.0.0",
  port: Number(Deno.env.get("MIYORI_PHOTOS_PORT") ?? 8000),
}, async (request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  if (!api || !publicKey || !serviceKey) return new Response(null, { status: 503 });
  try {
    return await (request.headers.has("x-miyori-cron") ? cleanup(request) : publish(request));
  } catch {
    // HTTP statuses are enough for retry. Keep object identifiers, digests and
    // content out of console logs.
    return new Response(null, { status: 503 });
  }
});
