import { pushDelivery } from "../_shared/push_delivery.ts";

type PushLease = {
  notification_id: string;
  device_id: string;
  lease_id: string;
  category: string;
};

type PushPayload = {
  notification_id: string;
  token: string;
  locale: "en" | "vi";
  kind: string;
  category: string;
  record_kind: string | null;
  preview: "generic" | "safe";
  badge: number;
};

type Text = { en: string; vi: string };
const generic: Text = {
  en: "Your shared space has an update.",
  vi: "Không gian chung có cập nhật.",
};

// Safe previews name the kind of update only. They never include titles,
// messages, answers, moods, places or any record content.
const recordTexts: Record<string, Text> = {
  virtual_gift: { en: "Your partner sent you a gift", vi: "Người ấy đã gửi bạn một món quà" },
  coupon: { en: "Your partner updated a love coupon", vi: "Người ấy đã cập nhật một phiếu yêu thương" },
  date_idea: { en: "Your partner added a date idea", vi: "Người ấy đã thêm một ý tưởng hẹn hò" },
  date_jar: { en: "Your partner updated the Date Jar", vi: "Người ấy đã cập nhật Hũ hẹn hò" },
  event: { en: "Your partner updated the calendar", vi: "Người ấy đã cập nhật lịch" },
  counter: { en: "Your relationship date was updated", vi: "Ngày bắt đầu yêu đã được cập nhật" },
  first_moment: { en: "Your partner saved a first moment", vi: "Người ấy đã lưu một lần đầu tiên" },
  memory: { en: "Your partner updated a memory", vi: "Người ấy đã cập nhật một kỷ niệm" },
  album: { en: "Your partner updated an album", vi: "Người ấy đã cập nhật một album" },
  avatar: { en: "Your partner has a new look", vi: "Người ấy có diện mạo mới" },
  passport: { en: "Your partner added a passport stamp", vi: "Người ấy đã thêm một con dấu hộ chiếu" },
};
// A plan the partner has just shared names what it is.
const addedTexts: Record<string, Text> = {
  event: { en: "Your partner added to the calendar", vi: "Người ấy đã thêm một mục vào lịch" },
  memory: { en: "Your partner shared a memory", vi: "Người ấy đã chia sẻ một kỷ niệm" },
  album: { en: "Your partner shared an album", vi: "Người ấy đã chia sẻ một album" },
  goal: { en: "Your partner shared a goal", vi: "Người ấy đã chia sẻ một mục tiêu" },
  milestone: { en: "Your partner shared a milestone", vi: "Người ấy đã chia sẻ một cột mốc" },
  wishlist: { en: "Your partner shared a wish", vi: "Người ấy đã chia sẻ một điều ước" },
  notes: { en: "Your partner shared a note", vi: "Người ấy đã chia sẻ một ghi chú" },
  playlist: { en: "Your partner shared a playlist", vi: "Người ấy đã chia sẻ một playlist" },
  expense: { en: "Your partner added a shared expense", vi: "Người ấy đã thêm một khoản chi chung" },
};
const kindTexts: Record<string, Text> = {
  partner_joined: { en: "Your partner joined your space", vi: "Người ấy đã vào không gian chung" },
  question_answered: { en: "Your partner answered today's question", vi: "Người ấy đã trả lời câu hỏi hôm nay" },
  love_ping: { en: "Your partner sent a Love Ping", vi: "Người ấy đã gửi một Love Ping" },
  booth_invited: { en: "Your partner invited you to Photobooth", vi: "Người ấy mời bạn vào Photobooth" },
  booth_review: { en: "Your Photobooth print is ready to review", vi: "Ảnh Photobooth đã sẵn sàng để duyệt" },
  booth_progress: { en: "Your partner is ready in Photobooth", vi: "Người ấy đã sẵn sàng trong Photobooth" },
  booth_completed: { en: "Your Photobooth print is finished", vi: "Ảnh Photobooth đã hoàn tất" },
  memory_comment: { en: "Your partner commented on a memory", vi: "Người ấy đã bình luận một kỷ niệm" },
  memory_reaction: { en: "Your partner reacted to a memory", vi: "Người ấy đã thả cảm xúc cho một kỷ niệm" },
  anniversary: { en: "Happy anniversary!", vi: "Chúc mừng ngày kỷ niệm!" },
  security_sign_in: { en: "New sign-in to your Miyori account", vi: "Có lần đăng nhập mới vào tài khoản Miyori" },
  security_couple_closed: { en: "Your shared space was closed", vi: "Không gian chung đã đóng" },
};
const pingTexts: Record<string, Text> = {
  heartbeat: { en: "Your partner sent you a heartbeat ♥", vi: "Người ấy gửi bạn một nhịp tim ♥" },
  thumbkiss: { en: "Your partner is waiting in Thumb kiss", vi: "Người ấy đang chờ bạn ở Chạm ngón" },
};
const moodTexts: Record<string, Text> = {
  angry: { en: "Your partner is upset today. Maybe say sorry?", vi: "Người ấy đang giận đó. Dỗ dành chút nhé?" },
  sad: { en: "Your partner feels sad today", vi: "Hôm nay người ấy thấy buồn" },
  tired: { en: "Your partner is tired today", vi: "Hôm nay người ấy mệt rồi" },
  stressed: { en: "Your partner feels stressed today", vi: "Hôm nay người ấy căng thẳng" },
  lonely: { en: "Your partner feels lonely today", vi: "Hôm nay người ấy thấy cô đơn" },
  missing: { en: "Your partner misses you", vi: "Người ấy đang nhớ bạn" },
};
const sootheTexts: Record<string, Text> = {
  sorry: { en: "Your partner bowed and said sorry", vi: "Người ấy cúi đầu xin lỗi bạn" },
  sign: { en: "Your partner is holding up a sorry sign", vi: "Người ấy giơ bảng xin lỗi bạn" },
  flowers: { en: "Your partner brought you flowers", vi: "Người ấy mang hoa tới dỗ bạn" },
  boba: { en: "Your partner brought you bubble tea", vi: "Người ấy mang trà sữa tới dỗ bạn" },
  gift: { en: "Your partner knelt with a gift", vi: "Người ấy quỳ xuống tặng quà xin lỗi" },
  hug: { en: "Your partner sent you a hug", vi: "Người ấy gửi bạn một cái ôm" },
  tea: { en: "Your partner made you a warm tea", vi: "Người ấy pha cho bạn tách trà ấm" },
  visit: { en: "Your partner came over to be with you", vi: "Người ấy chạy sang ở bên bạn" },
};
const answerTexts: Record<string, Text> = {
  forgive: { en: "You're forgiven! Time for a hug", vi: "Người ấy hết giận rồi! Ôm một cái nào" },
  notyet: { en: "Not yet... try something bigger", vi: "Chưa đâu... dỗ thêm chút nữa nhé" },
  thanks: { en: "Your partner says thank you", vi: "Người ấy cảm ơn bạn" },
};
const releaseTexts: Record<string, Text> = {
  letter: { en: "A letter is ready to open", vi: "Có một lá thư đã đến lúc mở" },
  capsule: { en: "A time capsule unlocked", vi: "Một hộp thời gian đã mở khóa" },
};

export function previewText(job: PushPayload): string {
  const language = job.locale === "vi" ? "vi" : "en";
  if (job.preview !== "safe") return generic[language];
  const kind = job.kind;
  const record = job.record_kind ?? "";
  const text = kind === "content_released"
    ? releaseTexts[record] ?? { en: "Something is ready to open", vi: "Có điều bất ngờ đã đến lúc mở" }
    : kind === "plan_added"
    ? addedTexts[record] ?? recordTexts[record] ??
      { en: "Your partner shared something new", vi: "Người ấy đã chia sẻ một điều mới" }
    : kind === "love_ping" && pingTexts[record]
    ? pingTexts[record]
    : kind === "mood_shared"
    ? moodTexts[record] ?? { en: "Your partner shared today's mood", vi: "Người ấy đã chia sẻ cảm xúc hôm nay" }
    : kind === "mood_soothed"
    ? sootheTexts[record] ?? { en: "Your partner is cheering you up", vi: "Người ấy đang dỗ dành bạn" }
    : kind === "mood_answered"
    ? answerTexts[record] ?? { en: "Your partner answered", vi: "Người ấy đã trả lời" }
    : kind.startsWith("plan_")
    ? recordTexts[record] ?? { en: "Your partner updated a plan", vi: "Người ấy đã cập nhật một kế hoạch" }
    : kindTexts[kind] ?? generic;
  return text[language];
}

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

async function send(job: PushPayload, project: string, token: string): Promise<Outcome> {
  const badge = Number.isInteger(job.badge) && job.badge >= 0 ? Math.min(job.badge, 999) : undefined;
  const delivery = pushDelivery(job.category);
  const result = await fetch(`https://fcm.googleapis.com/v1/projects/${project}/messages:send`, {
    method: "POST",
    headers: { "authorization": `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({
      message: {
        token: job.token,
        notification: { title: "Miyori", body: previewText(job) },
        // No identifiers or content: the app reloads the inbox through the API.
        data: { miyori: "partner_updates" },
        android: {
          priority: delivery.priority,
          collapse_key: delivery.collapseKey,
          ttl: `${delivery.lifetime}s`,
          notification: {
            channel_id: "miyori_partner_updates",
            tag: job.notification_id,
            visibility: "PRIVATE",
            ...(badge === undefined ? {} : { notification_count: badge }),
          },
        },
        apns: {
          headers: {
            "apns-collapse-id": job.notification_id,
            "apns-expiration": String(Math.floor(Date.now() / 1000) + delivery.lifetime),
          },
          payload: { aps: { "thread-id": "miyori", ...(badge === undefined ? {} : { badge }) } },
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
    const jobs = await rpc<PushLease[]>("claim_push", { quantity: 12 });
    if (!jobs.length) return Response.json({ processed: 0 });
    jobs.sort((a, b) => Number(b.category === "security") - Number(a.category === "security"));
    const googleToken = await accessToken(JSON.parse(source) as Credentials).catch(() => undefined);
    let processed = 0;
    for (let index = 0; index < jobs.length; index += 4) {
      const results = await Promise.allSettled(jobs.slice(index, index + 4).map(async (job) => {
        const key = { notification: job.notification_id, device: job.device_id, lease: job.lease_id };
        const fresh = await rpc<PushPayload | null>("authorize_push_payload", key);
        const outcome = !fresh ? "cancelled" : googleToken
          ? await send(fresh, project, googleToken).catch(() => "retry" as const)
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
