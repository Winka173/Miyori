// Verifies and finalizes shared media uploads (V3 §9) and runs the scheduled
// cleanup of abandoned reservations, removed media and orphans.
//
// POST {room, asset} with the uploader's access token: checks the reservation
// through an RPC that runs as the user, downloads the private objects with
// the service role, checks size, digest, structure, metadata and duration,
// then finalizes with the service role.
// POST with x-miyori-cron: removes a batch of objects scheduled for deletion.
import { equalSecret, isoMediaDuration, jpegBytesAreSafe, sha256Hex } from "../_shared/media_checks.ts";

const bucket = "miyori-media";
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const kinds: Record<string, { extension: string; maxBytes: number }> = {
  image: { extension: "jpg", maxBytes: 6_000_000 },
  audio: { extension: "m4a", maxBytes: 6_000_000 },
  video: { extension: "mp4", maxBytes: 50_000_000 },
};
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

async function removeObjects(paths: string[]) {
  const removed = await fetch(`${api}/storage/v1/object/${bucket}`, {
    method: "DELETE", headers: headers(serviceKey),
    body: JSON.stringify({ prefixes: paths }),
    signal: AbortSignal.timeout(20_000),
  });
  await removed.body?.cancel();
  return removed.ok;
}

type Fetched = Uint8Array | "missing" | "invalid" | "unavailable";

async function download(path: string, size: number): Promise<Fetched> {
  const object = await fetch(`${api}/storage/v1/object/authenticated/${bucket}/${path}`, {
    headers: headers(serviceKey), signal: AbortSignal.timeout(40_000),
  });
  if (object.status === 404 || object.status === 400) {
    await object.body?.cancel();
    return "missing";
  }
  if (!object.ok) {
    await object.body?.cancel();
    return "unavailable";
  }
  const declared = Number(object.headers.get("content-length"));
  if (!Number.isFinite(declared) || declared !== size) {
    await object.body?.cancel();
    return "invalid";
  }
  const bytes = new Uint8Array(await object.arrayBuffer());
  return bytes.byteLength === size ? bytes : "invalid";
}

type Claim = {
  status: string;
  id?: string;
  kind?: string;
  path?: string;
  thumb_path?: string | null;
  bytes?: number;
  thumb?: number;
  sha256?: string;
  thumb_sha256?: string | null;
  max_duration_ms?: number | null;
};

async function finalize(request: Request) {
  const token = request.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token || token === serviceKey) return new Response(null, { status: 401 });
  const profile = await fetch(`${api}/auth/v1/user`, {
    headers: headers(token), signal: AbortSignal.timeout(6_000),
  });
  if (!profile.ok) return new Response(null, { status: 401 });
  const { id: actor } = await profile.json();
  const input = await request.json().catch(() => null);
  if (!input || typeof input.room !== "string" || typeof input.asset !== "string" ||
    !uuid.test(input.room) || !uuid.test(input.asset) || typeof actor !== "string" || !uuid.test(actor)) {
    return new Response(null, { status: 400 });
  }
  const { room, asset } = input as { room: string; asset: string };
  const approval = await rpc("media_verification_claim", { room, asset }, token);
  if (!approval.ok) return new Response(null, { status: approval.status === 403 ? 403 : 503 });
  const claim = await approval.json() as Claim;
  if (claim.status === "ready") return Response.json({ status: "ready" });
  if (claim.status === "expired") return Response.json({ status: "expired" }, { status: 409 });
  // Another verification of this upload is running; the app retries later.
  if (claim.status === "busy") return Response.json({ status: "waiting" }, { status: 409 });
  const kind = kinds[claim.kind ?? ""];
  const thumbSize = claim.thumb ?? 0;
  const { path, thumb_path: thumbPath } = claim;
  if (claim.status !== "reserved" || !kind || path !== `${room}/${asset}.${kind.extension}` ||
    (thumbSize > 0 ? thumbPath !== `${room}/${asset}.thumb.jpg` : thumbPath != null) ||
    typeof claim.bytes !== "number" || claim.bytes < 32 || claim.bytes > kind.maxBytes ||
    typeof claim.sha256 !== "string" || thumbSize < 0 || thumbSize > 400_000) {
    return new Response(null, { status: 403 });
  }

  // Mark the reservation removed before deleting its immutable paths. The
  // scheduled worker retries deletion and releases the quota after checking.
  const reject = async () => {
    const rejected = await rpc("media_reject", { room, asset, actor });
    if (!rejected.ok) return new Response(null, { status: 503 });
    if (!await rejected.json()) return Response.json({ status: "expired" }, { status: 409 });
    const paths = thumbPath ? [path, thumbPath] : [path];
    await removeObjects(paths).catch(() => false);
    return Response.json({ status: "invalid" }, { status: 422 });
  };
  const original = await download(path, claim.bytes);
  if (original === "missing") return Response.json({ status: "waiting" }, { status: 409 });
  if (original === "unavailable") return new Response(null, { status: 503 });
  if (original === "invalid" || await sha256Hex(original) !== claim.sha256) {
    return await reject();
  }
  let duration: number | null = null;
  if (claim.kind === "image") {
    if (!jpegBytesAreSafe(original, kind.maxBytes, 2048)) return await reject();
  } else {
    duration = isoMediaDuration(original, claim.kind as "audio" | "video");
    if (duration === null || !claim.max_duration_ms || duration > claim.max_duration_ms) {
      return await reject();
    }
  }
  if (thumbPath) {
    const thumb = await download(thumbPath, thumbSize);
    if (thumb === "missing") return Response.json({ status: "waiting" }, { status: 409 });
    if (thumb === "unavailable") return new Response(null, { status: 503 });
    if (thumb === "invalid" || await sha256Hex(thumb) !== claim.thumb_sha256 ||
      !jpegBytesAreSafe(thumb, 400_000, 480)) {
      return await reject();
    }
  }
  const finalized = await rpc("media_finalize", {
    room, asset, actor, verified_size: claim.bytes, verified_thumb: thumbSize, verified_duration: duration,
  });
  if (!finalized.ok) return new Response(null, { status: finalized.status === 403 ? 403 : 503 });
  return await finalized.json()
    ? Response.json({ status: "ready" })
    : Response.json({ status: "expired" }, { status: 409 });
}

async function cleanup(request: Request) {
  const secret = Deno.env.get("MIYORI_MEDIA_CRON_SECRET") ?? "";
  if (secret.length < 32 || !await equalSecret(request.headers.get("x-miyori-cron") ?? "", secret)) {
    return new Response(null, { status: 403 });
  }
  const batch = await rpc("media_cleanup_batch", {});
  if (!batch.ok) return new Response(null, { status: 503 });
  const { assets: items, strays } = (await batch.json()) as {
    assets: { id: string; paths: string[] }[];
    strays: string[];
  };
  if (!items.length && !strays.length) return Response.json({ deleted: 0 });
  if (!await removeObjects([...items.flatMap((item) => item.paths), ...strays])) {
    return new Response(null, { status: 503 });
  }
  let deleted = 0;
  for (const item of items) {
    const ack = await rpc("media_cleanup_ack", { asset: item.id });
    if (ack.ok && await ack.json()) deleted++;
  }
  return Response.json({ deleted }, { status: deleted === items.length ? 200 : 503 });
}

Deno.serve({
  hostname: Deno.env.get("MIYORI_MEDIA_BIND") ?? "0.0.0.0",
  port: Number(Deno.env.get("MIYORI_MEDIA_PORT") ?? 8000),
}, async (request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  if (!api || !publicKey || !serviceKey) return new Response(null, { status: 503 });
  try {
    return await (request.headers.has("x-miyori-cron") ? cleanup(request) : finalize(request));
  } catch {
    // Statuses are enough for retry. Keep identifiers, digests and bytes out
    // of logs.
    return new Response(null, { status: 503 });
  }
});
