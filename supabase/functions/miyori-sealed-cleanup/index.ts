// Scheduled cleanup for expired and removed encrypted attachments.
import { equalSecret } from "../_shared/cron_secret.ts";

const api = Deno.env.get("SUPABASE_URL") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const cronSecret = Deno.env.get("MIYORI_SEALED_CLEANUP_CRON_SECRET") ?? "";
const headers = {
  apikey: serviceKey,
  authorization: `Bearer ${serviceKey}`,
  "content-type": "application/json",
};

async function rpc<T>(name: string, body: object): Promise<T> {
  const response = await fetch(`${api}/rest/v1/rpc/miyori_v3_sealed_file_cleanup_${name}`, {
    method: "POST", headers, body: JSON.stringify(body), signal: AbortSignal.timeout(8_000),
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new Error("Sealed file cleanup RPC failed");
  }
  return await response.json();
}

Deno.serve({
  hostname: Deno.env.get("MIYORI_SEALED_CLEANUP_BIND") ?? "0.0.0.0",
  port: Number(Deno.env.get("MIYORI_SEALED_CLEANUP_PORT") ?? 8000),
}, async (request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  if (cronSecret.length < 32 || !await equalSecret(request.headers.get("x-miyori-cron") ?? "", cronSecret)) {
    return new Response(null, { status: 403 });
  }
  if (!api || !serviceKey) return new Response(null, { status: 503 });
  try {
    const files = await rpc<{ id: string; path: string }[]>("batch", {});
    if (!files.length) return Response.json({ deleted: 0 });

    const removed = await fetch(`${api}/storage/v1/object/miyori-sealed-files`, {
      method: "DELETE", headers, body: JSON.stringify({ prefixes: files.map((file) => file.path) }),
      signal: AbortSignal.timeout(20_000),
    });
    await removed.body?.cancel();
    if (!removed.ok) return new Response(null, { status: 503 });

    const acknowledgements = await Promise.allSettled(files.map(({ id }) => rpc<boolean>("ack", { file: id })));
    const deleted = acknowledgements.filter((ack) => ack.status === "fulfilled" && ack.value === true).length;
    return Response.json({ deleted }, { status: deleted === files.length ? 200 : 503 });
  } catch {
    // The next scheduled run retries. Object paths stay out of function logs.
    return new Response(null, { status: 503 });
  }
});
