const api = Deno.env.get("SUPABASE_URL") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const cronSecret = Deno.env.get("MIYORI_DELETION_CRON_SECRET") ?? "";
// Object paths start with the couple id, so one prefix list serves every bucket.
const buckets = ["miyori-shared-photos", "miyori-media", "miyori-sealed-files"];

async function authorized(request: Request) {
  if (cronSecret.length < 32) return false;
  const encoder = new TextEncoder();
  const [received, expected] = await Promise.all(
    [request.headers.get("x-miyori-cron") ?? "", cronSecret].map(async (value) =>
      new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))
    )),
  );
  let difference = 0;
  for (let index = 0; index < expected.length; index++) {
    difference |= received[index] ^ expected[index];
  }
  return difference === 0;
}

function call(path: string, method: string, body?: object) {
  return fetch(`${api}/${path}`, {
    method,
    headers: {
      apikey: serviceKey,
      authorization: `Bearer ${serviceKey}`,
      "content-type": "application/json",
    },
    body: body == null ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(8_000),
  });
}

async function rpc<T>(name: string, params: object): Promise<T> {
  const result = await call(`rest/v1/rpc/miyori_v3_account_deletion_${name}`, "POST", params);
  if (!result.ok) throw new Error("Deletion operation failed");
  return await result.json();
}

async function processRequest() {
  const actor = await rpc<string | null>("claim", {});
  if (actor == null) return "idle";
  const input = { actor };
  const objects = await rpc<{ path: string }[]>("objects", input);
  if (objects.length > 0) {
    const prefixes = objects.map((object) => object.path);
    for (const bucket of buckets) {
      const removed = await call(`storage/v1/object/${bucket}`, "DELETE", { prefixes });
      if (!removed.ok) throw new Error("Storage deletion failed");
      await removed.body?.cancel();
    }
    if (objects.length === 100) return "draining";
  }
  if (!await rpc<boolean>("clear", input)) return "draining";
  const deleted = await call(`auth/v1/admin/users/${actor}`, "DELETE", { should_soft_delete: false });
  if (!deleted.ok && deleted.status !== 404) throw new Error("Auth deletion failed");
  await deleted.body?.cancel();
  if (!await rpc<boolean>("finish", input)) throw new Error("Deletion acknowledgement failed");
  return "completed";
}

Deno.serve({
  hostname: Deno.env.get("MIYORI_DELETION_BIND") ?? "0.0.0.0",
  port: Number(Deno.env.get("MIYORI_DELETION_PORT") ?? 8000),
}, async (request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  if (!api || !serviceKey || !await authorized(request)) return new Response(null, { status: 403 });
  try {
    return Response.json({ status: await processRequest() });
  } catch {
    // Operational status is enough for retry. Account and object identifiers
    // must stay out of function logs.
    return new Response(null, { status: 503 });
  }
});
