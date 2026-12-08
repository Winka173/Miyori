type PushJob = {
  notification_id: string;
  device_id: string;
  lease_id: string;
  token: string;
  locale: "en" | "vi";
};

type Credentials = { client_email: string; private_key: string };
type Outcome = "provider_accepted" | "retry" | "failed" | "invalid_token" | "cancelled";
const textEncoder = new TextEncoder();
const oauthEndpoint = "https://oauth2.googleapis.com/token";
let cachedAccess: { value: string; until: number } | undefined;

async function sameSecret(candidate: string, secret: string) {
  const [a, b] = await Promise.all([candidate, secret].map(async (value) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", textEncoder.encode(value)))
  ));
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

function base64url(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-")
    .replaceAll("/", "_").replace(/=+$/, "");
}

async function accessToken(credentials: Credentials) {
  const now = Math.floor(Date.now() / 1000);
  if (cachedAccess && cachedAccess.until > now + 60) return cachedAccess.value;
  const encode = (value: object) => base64url(textEncoder.encode(JSON.stringify(value)));
  const assertion = [
    encode({ alg: "RS256", typ: "JWT" }),
    encode({
      iss: credentials.client_email,
      aud: oauthEndpoint,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      iat: now,
      exp: now + 300,
    }),
  ].join(".");
  const pem = credentials.private_key.replace(/-----[^\n]+-----|\s/g, "");
  const der = Uint8Array.from(atob(pem), (character) => character.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, textEncoder.encode(assertion));
  const response = await fetch(oauthEndpoint, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${assertion}.${base64url(new Uint8Array(signature))}`,
    }),
    signal: AbortSignal.timeout(7_000),
  });
  if (!response.ok) throw new Error("FCM authorization failed");
  const token = await response.json();
  if (typeof token.access_token !== "string" || typeof token.expires_in !== "number") {
    throw new Error("FCM authorization response invalid");
  }
  cachedAccess = { value: token.access_token, until: now + token.expires_in };
  return cachedAccess.value;
}

async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceRole = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceRole) throw new Error("Supabase dispatch credentials missing");
  const response = await fetch(`${url}/rest/v1/rpc/miyori_v3_${name}`, {
    method: "POST",
    headers: {
      "apikey": serviceRole,
      "authorization": `Bearer ${serviceRole}`,
      "content-type": "application/json",
    },
    body: JSON.stringify(args),
    signal: AbortSignal.timeout(6_000),
  });
  if (!response.ok) throw new Error("Dispatch database request failed");
  return await response.json() as T;
}

async function send(job: PushJob, project: string, token: string): Promise<Outcome> {
  const result = await fetch(`https://fcm.googleapis.com/v1/projects/${project}/messages:send`, {
    method: "POST",
    headers: { "authorization": `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({
      message: {
        token: job.token,
        notification: {
          title: "Miyori",
          body: job.locale === "vi" ? "Không gian chung có cập nhật." : "Your shared space has an update.",
        },
        data: { miyori: "partner_updates" },
        android: {
          priority: "NORMAL",
          collapse_key: "partner_updates",
          ttl: "600s",
          notification: { channel_id: "miyori_partner_updates", tag: job.notification_id },
        },
      },
    }),
    signal: AbortSignal.timeout(7_000),
  });
  if (result.ok) return "provider_accepted";
  const error = await result.json().catch(() => ({}));
  if (error.error?.details?.some((item: { errorCode?: string }) => item.errorCode === "UNREGISTERED")) {
    return "invalid_token";
  }
  if (result.status === 401) cachedAccess = undefined;
  return result.status === 429 || result.status === 401 || result.status >= 500 ? "retry" : "failed";
}

Deno.serve(async (request) => {
  const secret = Deno.env.get("MIYORI_PUSH_CRON_SECRET");
  if (request.method !== "POST" || !secret || secret.length < 32 ||
      !await sameSecret(request.headers.get("x-miyori-cron") ?? "", secret)) {
    return new Response(null, { status: 403 });
  }
  const source = Deno.env.get("MIYORI_FCM_SERVICE_ACCOUNT");
  const project = Deno.env.get("MIYORI_FCM_PROJECT_ID");
  if (!source || !project || !/^[a-z][a-z0-9-]{4,62}$/.test(project)) {
    return new Response(null, { status: 503 });
  }
  try {
    const jobs = await rpc<PushJob[]>("claim_push", { quantity: 12 });
    if (!jobs.length) return Response.json({ processed: 0 });
    const googleToken = await accessToken(JSON.parse(source) as Credentials).catch(() => undefined);
    let processed = 0;
    for (let index = 0; index < jobs.length; index += 4) {
      const results = await Promise.allSettled(jobs.slice(index, index + 4).map(async (job) => {
        const key = { notification: job.notification_id, device: job.device_id, lease: job.lease_id };
        const active = await rpc<boolean>("authorize_push", key);
        const outcome = !active ? "cancelled" : googleToken
          ? await send(job, project, googleToken).catch(() => "retry" as const)
          : "retry";
        return rpc<boolean>("finish_push", { ...key, outcome });
      }));
      processed += results.filter((result) => result.status === "fulfilled" && result.value).length;
    }
    return Response.json({ processed }, { status: processed === jobs.length ? 200 : 503 });
  } catch {
    // Report only aggregate failure. Never log provider responses or device tokens.
    return new Response(null, { status: 503 });
  }
});
