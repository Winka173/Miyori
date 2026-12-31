// Store and database calls shared by verify-miyori-purchase and
// miyori-store-notifications. Server-only: it reads service secrets.
// Never log tokens, transactions, account ids or provider responses.
import {
  accountId,
  appleEnvironment,
  base64Decode,
  base64UrlEncode,
  buffer,
  linkedKey,
  mapAppleTransaction,
  mapMicrosoftItems,
  mapPlayProduct,
  mapPlaySubscription,
  microsoftKeyOwner,
  parseEnvironments,
  parseProducts,
  purchaseKey,
  seal,
  verifyAppleJws,
} from "./billing_core.ts";
import type {
  AppleRenewal,
  AppleTransaction,
  Environment,
  Mapped,
  Plan,
  PlayProduct,
  PlaySubscription,
  StoreRecord,
} from "./billing_core.ts";

export type GoogleConfig = {
  packageName: string;
  products: Map<string, Plan>;
  serviceAccount: { client_email: string; private_key: string };
};
export type AppleConfig = {
  bundleId: string;
  appId: string | null;
  products: Map<string, Plan>;
  issuerId: string;
  keyId: string;
  privateKey: string;
};
export type MicrosoftConfig = {
  tenant: string;
  clientId: string;
  clientSecret: string;
  products: Map<string, Plan>;
};
export type BillingConfig = {
  sealKey: string;
  environments: Set<Environment>;
  unboundLifetime: boolean;
  google: GoogleConfig | null;
  apple: AppleConfig | null;
  microsoft: MicrosoftConfig | null;
};

const encoder = new TextEncoder();
const guidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const oauthEndpoint = "https://oauth2.googleapis.com/token";
const playApi = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications";
const appleApi = {
  production: "https://api.storekit.itunes.apple.com",
  sandbox: "https://api.storekit-sandbox.itunes.apple.com",
};

/** Reads billing secrets. Null when the shared ones are missing or invalid. */
export function billingConfig(): BillingConfig | null {
  try {
    const env = (name: string) => Deno.env.get(name)?.trim() ?? "";
    const sealKey = env("MIYORI_BILLING_SEAL_KEY");
    if (base64Decode(sealKey).length !== 32) return null;
    let google: GoogleConfig | null = null;
    const packageName = env("MIYORI_PLAY_PACKAGE_NAME");
    const account = env("MIYORI_PLAY_SERVICE_ACCOUNT");
    if (packageName && account) {
      const parsed = JSON.parse(account);
      if (!/^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$/.test(packageName) ||
        typeof parsed.client_email !== "string" || typeof parsed.private_key !== "string") return null;
      google = {
        packageName,
        products: parseProducts(env("MIYORI_PLAY_PRODUCTS")),
        serviceAccount: { client_email: parsed.client_email, private_key: parsed.private_key },
      };
    }
    let apple: AppleConfig | null = null;
    const bundleId = env("MIYORI_APPLE_BUNDLE_ID");
    if (bundleId) {
      const issuerId = env("MIYORI_APPLE_ISSUER_ID");
      const keyId = env("MIYORI_APPLE_KEY_ID");
      const privateKey = env("MIYORI_APPLE_PRIVATE_KEY");
      const appId = env("MIYORI_APPLE_APP_ID");
      if (!/^[A-Za-z0-9.-]{3,155}$/.test(bundleId) || !issuerId || !/^[A-Z0-9]{10}$/.test(keyId) ||
        !privateKey.includes("PRIVATE KEY") || (appId && !/^\d{1,20}$/.test(appId))) return null;
      apple = {
        bundleId,
        appId: appId || null,
        products: parseProducts(env("MIYORI_APPLE_PRODUCTS")),
        issuerId,
        keyId,
        privateKey,
      };
    }
    let microsoft: MicrosoftConfig | null = null;
    const clientId = env("MIYORI_MICROSOFT_CLIENT_ID");
    if (clientId) {
      const tenant = env("MIYORI_MICROSOFT_TENANT_ID");
      const clientSecret = env("MIYORI_MICROSOFT_CLIENT_SECRET");
      if (!guidPattern.test(clientId) || !guidPattern.test(tenant) || !clientSecret) return null;
      microsoft = { tenant, clientId, clientSecret, products: parseProducts(env("MIYORI_MICROSOFT_PRODUCTS")) };
    }
    return {
      sealKey,
      environments: parseEnvironments(env("MIYORI_BILLING_ENVIRONMENTS")),
      // Off unless explicitly allowed: an unbound proof can be claimed by
      // whoever presents it first.
      unboundLifetime: env("MIYORI_BILLING_UNBOUND_LIFETIME") === "allow",
      google,
      apple,
      microsoft,
    };
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- database

export async function rpc<T>(name: string, args: Record<string, unknown>, userToken?: string): Promise<T> {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceRole = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const publicKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !serviceRole || !publicKey) throw new StoreError("config");
  const token = userToken ?? serviceRole;
  const response = await fetch(`${url}/rest/v1/rpc/miyori_v3_${name}`, {
    method: "POST",
    headers: {
      apikey: userToken ? publicKey : serviceRole,
      authorization: `Bearer ${token}`,
      "content-type": "application/json",
    },
    body: JSON.stringify(args),
    signal: AbortSignal.timeout(8_000),
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new StoreError(response.status === 401 || response.status === 403 ? "forbidden" : "database",
      response.status);
  }
  return await response.json() as T;
}

export class StoreError extends Error {
  constructor(readonly kind: "config" | "store" | "gone" | "invalid" | "forbidden" | "database", readonly status = 0) {
    super(kind);
  }
}

/** Writes a store answer from a notification or reconciliation.
 * `observed` is when the store lookup started (stale answers are ignored). */
export async function applyRecord(config: BillingConfig, record: StoreRecord, observed: number): Promise<string> {
  return await rpc<string>("billing_update", {
    store: record.platform,
    key_hex: await purchaseKey(record.platform, record.reference),
    product: record.product,
    purchase_plan: record.plan,
    purchase_state: record.state,
    env: record.environment,
    expiry: record.expiresAt === null ? null : new Date(record.expiresAt).toISOString(),
    renewing: record.renewing,
    observed: new Date(observed).toISOString(),
    owner: accountId(record.account),
    sealed: await seal(record.reference, config.sealKey),
    linked_hex: await linkedKey(record),
  });
}

/** Reads a request body, refusing more than `max` bytes without buffering it. */
export async function readLimited(request: Request, max: number): Promise<string | null> {
  if (Number(request.headers.get("content-length") ?? "0") > max || !request.body) return null;
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > max) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
  } catch {
    return null;
  }
  const all = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    all.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(all);
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- Google

let googleAccess: { value: string; until: number } | undefined;

async function googleToken(config: GoogleConfig): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (googleAccess && googleAccess.until > now + 60) return googleAccess.value;
  const encode = (value: object) => base64UrlEncode(encoder.encode(JSON.stringify(value)));
  const assertion = [
    encode({ alg: "RS256", typ: "JWT" }),
    encode({
      iss: config.serviceAccount.client_email,
      aud: oauthEndpoint,
      scope: "https://www.googleapis.com/auth/androidpublisher",
      iat: now,
      exp: now + 300,
    }),
  ].join(".");
  const pem = config.serviceAccount.private_key.replace(/-----[^\n]+-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", buffer(base64Decode(pem)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, encoder.encode(assertion)));
  const response = await fetch(oauthEndpoint, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${assertion}.${base64UrlEncode(signature)}`,
    }),
    signal: AbortSignal.timeout(7_000),
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new StoreError("store", response.status);
  }
  const token = await response.json();
  if (typeof token.access_token !== "string" || typeof token.expires_in !== "number") {
    throw new StoreError("store");
  }
  googleAccess = { value: token.access_token, until: now + token.expires_in };
  return googleAccess.value;
}

async function play<T>(config: GoogleConfig, path: string, method = "GET", body?: object): Promise<T> {
  const response = await fetch(`${playApi}/${encodeURIComponent(config.packageName)}/${path}`, {
    method,
    headers: {
      authorization: `Bearer ${await googleToken(config)}`,
      ...(body ? { "content-type": "application/json" } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(8_000),
  });
  if (response.status === 401) googleAccess = undefined;
  if (!response.ok) {
    await response.body?.cancel();
    if (response.status === 410) throw new StoreError("gone", 410);
    if (response.status === 400 || response.status === 404) throw new StoreError("invalid", response.status);
    throw new StoreError("store", response.status);
  }
  const text = await response.text();
  return (text ? JSON.parse(text) : {}) as T;
}

const playToken = /^[A-Za-z0-9._:-]{10,1024}$/;

/**
 * purchases.subscriptionsv2.get (Monthly) or purchases.products.get
 * (Lifetime). With `product` null the token is looked up as a subscription
 * and the product comes from Google's answer (RTDN subscription messages do
 * not carry one).
 */
export async function verifyPlay(
  config: GoogleConfig,
  product: string | null,
  token: string,
  knownEnvironment: Environment = "production",
): Promise<Mapped> {
  if (!playToken.test(token)) return { ok: false, reason: "malformed" };
  const plan = product === null ? "monthly" : config.products.get(product);
  if (!plan) return { ok: false, reason: "product" };
  if (plan === "monthly") {
    try {
      const sub = await play<PlaySubscription>(config, `purchases/subscriptionsv2/tokens/${encodeURIComponent(token)}`);
      const mapped = mapPlaySubscription(token, sub, config.products, Date.now());
      if (mapped.ok && product !== null && mapped.record.product !== product) return { ok: false, reason: "product" };
      return mapped;
    } catch (error) {
      // Google answers 410 for subscriptions that ended long ago.
      if (error instanceof StoreError && error.kind === "gone" && product !== null) {
        return {
          ok: true,
          record: {
            platform: "google", reference: token, product, plan, state: "expired", environment: knownEnvironment,
            expiresAt: null, renewing: false, account: null, acknowledged: true,
          },
        };
      }
      throw error;
    }
  }
  const sku = product as string;
  const purchase = await play<PlayProduct>(config,
    `purchases/products/${encodeURIComponent(sku)}/tokens/${encodeURIComponent(token)}`);
  return mapPlayProduct(token, sku, purchase, config.products);
}

/** Acknowledges a Play purchase server-side so Google does not refund it. */
export async function acknowledgePlay(config: GoogleConfig, record: StoreRecord): Promise<boolean> {
  if (record.platform !== "google" || record.acknowledged ||
    (record.state !== "active" && record.state !== "grace")) return true;
  const kind = record.plan === "monthly" ? "subscriptions" : "products";
  try {
    await play(config, `purchases/${kind}/${encodeURIComponent(record.product)}/tokens/${
      encodeURIComponent(record.reference)}:acknowledge`, "POST", {});
    return true;
  } catch {
    return false;
  }
}

/** Whether Google lists this token among voided purchases since `since`. */
export async function playVoided(config: GoogleConfig, token: string, since: number): Promise<boolean> {
  let page: string | undefined;
  for (let round = 0; round < 5; round++) {
    const query = new URLSearchParams({ startTime: String(Math.max(0, since)), type: "1", maxResults: "1000" });
    if (page) query.set("token", page);
    const result = await play<{ voidedPurchases?: { purchaseToken?: string }[]; tokenPagination?: { nextPageToken?: string } }>(
      config,
      `purchases/voidedpurchases?${query}`,
    );
    if (result.voidedPurchases?.some((item) => item.purchaseToken === token)) return true;
    page = result.tokenPagination?.nextPageToken;
    if (!page) return false;
  }
  return false;
}

// ---------------------------------------------------------------- Apple

let appleAccess: { value: string; until: number } | undefined;

async function appleToken(config: AppleConfig): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (appleAccess && appleAccess.until > now + 60) return appleAccess.value;
  const encode = (value: object) => base64UrlEncode(encoder.encode(JSON.stringify(value)));
  const unsigned = [
    encode({ alg: "ES256", kid: config.keyId, typ: "JWT" }),
    encode({ iss: config.issuerId, iat: now, exp: now + 1200, aud: "appstoreconnect-v1", bid: config.bundleId }),
  ].join(".");
  const pem = config.privateKey.replace(/-----[^\n]+-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", buffer(base64Decode(pem)), { name: "ECDSA", namedCurve: "P-256" },
    false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key,
    encoder.encode(unsigned)));
  appleAccess = { value: `${unsigned}.${base64UrlEncode(signature)}`, until: now + 1200 };
  return appleAccess.value;
}

async function apple<T>(config: AppleConfig, environment: Environment, path: string): Promise<T> {
  const response = await fetch(`${appleApi[environment]}${path}`, {
    headers: { authorization: `Bearer ${await appleToken(config)}` },
    signal: AbortSignal.timeout(8_000),
  });
  if (response.status === 401) appleAccess = undefined;
  if (!response.ok) {
    await response.body?.cancel();
    if (response.status === 400 || response.status === 404) throw new StoreError("invalid", response.status);
    throw new StoreError("store", response.status);
  }
  return await response.json() as T;
}

async function verified<T>(jws: unknown): Promise<T | null> {
  return typeof jws === "string" ? await verifyAppleJws(jws, { now: Date.now() }) as T | null : null;
}

/**
 * Asks the App Store Server API for the current state of a purchase:
 * Get All Subscription Statuses for Monthly, Get Transaction Info for
 * Lifetime. Every signed answer is verified against the Apple root.
 */
export async function verifyAppleReference(
  config: AppleConfig,
  environments: Set<Environment>,
  environment: Environment,
  originalTransactionId: string,
  plan: Plan,
): Promise<Mapped> {
  if (!/^\d{1,40}$/.test(originalTransactionId)) return { ok: false, reason: "malformed" };
  if (!environments.has(environment)) return { ok: false, reason: "environment" };
  const expected = { bundleId: config.bundleId, products: config.products, environments };
  if (plan === "lifetime") {
    const info = await apple<{ signedTransactionInfo?: string }>(config, environment,
      `/inApps/v1/transactions/${originalTransactionId}`);
    const tx = await verified<AppleTransaction>(info.signedTransactionInfo);
    if (!tx || tx.originalTransactionId !== originalTransactionId) return { ok: false, reason: "malformed" };
    return mapAppleTransaction(tx, expected);
  }
  const statuses = await apple<{
    bundleId?: string;
    data?: { lastTransactions?: { originalTransactionId?: string; status?: number; signedTransactionInfo?: string;
      signedRenewalInfo?: string }[] }[];
  }>(config, environment, `/inApps/v1/subscriptions/${originalTransactionId}`);
  if (statuses.bundleId !== config.bundleId) return { ok: false, reason: "bundle" };
  const last = (statuses.data ?? []).flatMap((group) => group.lastTransactions ?? [])
    .find((item) => item.originalTransactionId === originalTransactionId);
  if (!last) return { ok: false, reason: "malformed" };
  const tx = await verified<AppleTransaction>(last.signedTransactionInfo);
  const renewal = last.signedRenewalInfo ? await verified<AppleRenewal>(last.signedRenewalInfo) : undefined;
  if (!tx || tx.originalTransactionId !== originalTransactionId || renewal === null) {
    return { ok: false, reason: "malformed" };
  }
  return mapAppleTransaction(tx, expected, last.status, renewal);
}

/** Verifies a client-sent signed transaction, then asks the API. */
export async function verifyAppleTransaction(config: AppleConfig, environments: Set<Environment>, jws: string):
  Promise<Mapped> {
  const tx = await verified<AppleTransaction>(jws);
  if (!tx) return { ok: false, reason: "malformed" };
  const local = mapAppleTransaction(tx, { bundleId: config.bundleId, products: config.products, environments });
  if (!local.ok) return local;
  return verifyAppleReference(config, environments, appleEnvironment(tx.environment)!, local.record.reference,
    local.record.plan);
}

// ---------------------------------------------------------------- Google OIDC keys

let googleKeys: { keys: { kid: string; kty: string; n: string; e: string }[]; until: number } | undefined;

export async function googleOidcKeys(): Promise<{ kid: string; kty: string; n: string; e: string }[]> {
  if (googleKeys && googleKeys.until > Date.now()) return googleKeys.keys;
  const response = await fetch("https://www.googleapis.com/oauth2/v3/certs", { signal: AbortSignal.timeout(6_000) });
  if (!response.ok) {
    await response.body?.cancel();
    throw new StoreError("store", response.status);
  }
  const body = await response.json();
  const keys = Array.isArray(body.keys) ? body.keys.filter((key: Record<string, unknown>) =>
    typeof key.kid === "string" && key.kty === "RSA" && typeof key.n === "string" && typeof key.e === "string"
  ) : [];
  googleKeys = { keys, until: Date.now() + 60 * 60 * 1000 };
  return keys;
}

// ---------------------------------------------------------------- Microsoft
// https://learn.microsoft.com/windows/uwp/monetize/view-and-grant-products-from-a-service

const microsoftService = "https://onestore.microsoft.com";
const microsoftKeys = `${microsoftService}/b2b/keys/create/collections`;
const microsoftAccess = new Map<string, { value: string; until: number }>();

async function microsoftToken(config: MicrosoftConfig, resource: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const known = microsoftAccess.get(resource);
  if (known && known.until > now + 300) return known.value;
  const response = await fetch(`https://login.microsoftonline.com/${config.tenant}/oauth2/token`, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "client_credentials",
      client_id: config.clientId,
      client_secret: config.clientSecret,
      resource,
    }),
    signal: AbortSignal.timeout(7_000),
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new StoreError("store", response.status);
  }
  const token = await response.json();
  const life = Number(token.expires_in);
  if (typeof token.access_token !== "string" || !Number.isFinite(life)) throw new StoreError("store");
  microsoftAccess.set(resource, { value: token.access_token, until: now + life });
  return token.access_token;
}

/**
 * The service ticket the app hands to Windows to get a Store ID key. This
 * audience is made to leave the server; the one used below never does.
 */
export const microsoftTicket = (config: MicrosoftConfig): Promise<string> => microsoftToken(config, microsoftKeys);

/** Asks Microsoft what the person behind a Store ID key owns. */
export async function verifyMicrosoft(config: MicrosoftConfig, key: string): Promise<Mapped> {
  const account = microsoftKeyOwner(key, config.clientId, Date.now());
  if (!account) return { ok: false, reason: "malformed" };
  const response = await fetch("https://collections.mp.microsoft.com/v6.0/collections/query", {
    method: "POST",
    headers: {
      authorization: `Bearer ${await microsoftToken(config, microsoftService)}`,
      "content-type": "application/json",
    },
    body: JSON.stringify({
      maxPageSize: 100,
      beneficiaries: [{ identityType: "b2b", identityValue: key, localTicketReference: account }],
      productTypes: ["Durable"],
      validityType: "All",
    }),
    signal: AbortSignal.timeout(8_000),
  });
  if (response.status === 401) microsoftAccess.delete(microsoftService);
  if (!response.ok) {
    await response.body?.cancel();
    throw new StoreError(response.status === 400 ? "invalid" : "store", response.status);
  }
  const answer = await response.json();
  return mapMicrosoftItems(answer?.items, account, config.products);
}
