// Pure store-verification helpers shared by verify-miyori-purchase and
// miyori-store-notifications. No network and no Deno globals: only Web Crypto,
// so the same file runs under `deno test` and `node --experimental-strip-types`.

export type Plan = "monthly" | "lifetime";
export type State = "pending" | "active" | "grace" | "on_hold" | "paused" | "expired" | "revoked";
export type Environment = "production" | "sandbox";
export type Platform = "google" | "apple" | "microsoft";

/** A store answer normalized for the database. */
export type StoreRecord = {
  platform: Platform;
  reference: string; // Play purchase token, Apple originalTransactionId, or Microsoft transactionId
  product: string;
  plan: Plan;
  state: State;
  environment: Environment;
  expiresAt: number | null;
  renewing: boolean;
  account: string | null; // obfuscatedAccountId / appAccountToken
  acknowledged: boolean;
  linkedReference?: string;
};

export type Rejection = { ok: false; reason: "product" | "environment" | "bundle" | "ownership" | "malformed" };
export type Mapped = { ok: true; record: StoreRecord } | Rejection;

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const productPattern = /^[A-Za-z0-9][A-Za-z0-9._-]{0,149}$/;
const day = 86_400_000;

// ---------------------------------------------------------------- encoding

export function base64UrlDecode(text: string): Uint8Array {
  if (!/^[A-Za-z0-9_-]*$/.test(text)) throw new Error("bad base64url");
  const padded = text.replaceAll("-", "+").replaceAll("_", "/") + "===".slice((text.length + 3) % 4);
  return base64Decode(padded);
}

export function base64Decode(text: string): Uint8Array {
  const clean = text.replace(/\s/g, "");
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(clean)) throw new Error("bad base64");
  const binary = atob(clean);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i);
  return out;
}

/** A copy as a plain ArrayBuffer, the input type Web Crypto accepts in every runtime. */
export function buffer(bytes: Uint8Array): ArrayBuffer {
  return bytes.slice().buffer as ArrayBuffer;
}

export function base64UrlEncode(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

export function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function json(bytes: Uint8Array): unknown {
  return JSON.parse(decoder.decode(bytes));
}

function object(value: unknown): Record<string, unknown> | null {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : null;
}

/** SHA-256 of `platform:reference`; the database's unique purchase key. */
export async function purchaseKey(platform: Platform, reference: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(`${platform}:${reference}`));
  return hex(new Uint8Array(digest));
}

/** Purchase key of the previous token on a verified Play subscription. */
export async function linkedKey(record: StoreRecord): Promise<string | null> {
  const { platform, plan, reference, linkedReference } = record;
  if (platform !== "google" || plan !== "monthly" || !linkedReference || linkedReference === reference) return null;
  return await purchaseKey(platform, linkedReference);
}

// ---------------------------------------------------------------- sealing

async function sealKey(secret: string): Promise<CryptoKey> {
  const raw = base64Decode(secret);
  if (raw.length !== 32) throw new Error("MIYORI_BILLING_SEAL_KEY must be 32 bytes");
  return crypto.subtle.importKey("raw", buffer(raw), "AES-GCM", false, ["encrypt", "decrypt"]);
}

/** Encrypts a store reference so the database never holds it in plain text. */
export async function seal(reference: string, secret: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = new Uint8Array(await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData: encoder.encode("miyori-billing-v1") },
    await sealKey(secret),
    encoder.encode(reference),
  ));
  const out = new Uint8Array(iv.length + data.length);
  out.set(iv);
  out.set(data, iv.length);
  return base64UrlEncode(out);
}

export async function unseal(sealed: string, secret: string): Promise<string> {
  const bytes = base64UrlDecode(sealed);
  if (bytes.length < 29) throw new Error("sealed reference too short");
  const plain = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: buffer(bytes.subarray(0, 12)), additionalData: encoder.encode("miyori-billing-v1") },
    await sealKey(secret),
    buffer(bytes.subarray(12)),
  );
  return decoder.decode(plain);
}

// ---------------------------------------------------------------- config

/** Parses `monthly:<product id>,lifetime:<product id>` (several per plan allowed). */
export function parseProducts(value: string | undefined): Map<string, Plan> {
  const products = new Map<string, Plan>();
  for (const item of (value ?? "").split(",").map((part) => part.trim()).filter(Boolean)) {
    const [plan, product, extra] = item.split(":");
    if (extra !== undefined || (plan !== "monthly" && plan !== "lifetime") || !productPattern.test(product ?? "")) {
      throw new Error("Invalid product allow-list");
    }
    products.set(product, plan);
  }
  return products;
}

/** `production` or `production,sandbox`. Unset means production only. */
export function parseEnvironments(value: string | undefined): Set<Environment> {
  const allowed = new Set<Environment>();
  for (const item of (value || "production").split(",").map((part) => part.trim()).filter(Boolean)) {
    if (item !== "production" && item !== "sandbox") throw new Error("Invalid environment list");
    allowed.add(item);
  }
  return allowed;
}

/**
 * Compares the account id the store carries with the caller. Monthly is sold
 * only to signed-in accounts, so it must always be bound. A Lifetime bought
 * as a guest (no account id) may be claimed once when `allowUnboundLifetime`.
 */
export function ownership(
  storeAccount: string | null | undefined,
  actor: string,
  plan: Plan,
  allowUnboundLifetime: boolean,
): "bound" | "unbound" | "mismatch" {
  const account = storeAccount?.trim().toLowerCase();
  if (account) return account === actor.toLowerCase() ? "bound" : "mismatch";
  return plan === "lifetime" && allowUnboundLifetime ? "unbound" : "mismatch";
}

/** The store account id when it names a Miyori account (UUID), else null. */
export function accountId(value: unknown): string | null {
  return typeof value === "string" && uuid.test(value.toLowerCase()) ? value.toLowerCase() : null;
}

// ---------------------------------------------------------------- Google Play

export type PlaySubscription = {
  subscriptionState?: string;
  lineItems?: { productId?: string; expiryTime?: string; autoRenewingPlan?: { autoRenewEnabled?: boolean } }[];
  acknowledgementState?: string;
  externalAccountIdentifiers?: { obfuscatedExternalAccountId?: string };
  testPurchase?: unknown;
  linkedPurchaseToken?: string;
};

/** Maps purchases.subscriptionsv2.get. Grace keeps access for at least a day
 * beyond the reported expiry so reconciliation (every 6 hours) can catch up. */
export function mapPlaySubscription(
  token: string,
  sub: PlaySubscription,
  products: Map<string, Plan>,
  now: number,
): Mapped {
  const items = Array.isArray(sub.lineItems) ? sub.lineItems : [];
  const item = items.find((line) => typeof line?.productId === "string" && products.get(line.productId) === "monthly");
  if (!item?.productId) return { ok: false, reason: "product" };
  const expiry = typeof item.expiryTime === "string" ? Date.parse(item.expiryTime) : NaN;
  const renewing = item.autoRenewingPlan?.autoRenewEnabled === true;
  let state: State;
  let expiresAt: number | null = Number.isFinite(expiry) ? expiry : null;
  switch (sub.subscriptionState) {
    case "SUBSCRIPTION_STATE_ACTIVE":
      state = "active";
      break;
    case "SUBSCRIPTION_STATE_CANCELED": // cancelled renewal: entitled until expiry
      state = expiresAt !== null && expiresAt > now ? "active" : "expired";
      break;
    case "SUBSCRIPTION_STATE_IN_GRACE_PERIOD":
      state = "grace";
      expiresAt = Math.max(expiresAt ?? 0, now + day);
      break;
    case "SUBSCRIPTION_STATE_ON_HOLD":
      state = "on_hold";
      break;
    case "SUBSCRIPTION_STATE_PAUSED":
      state = "paused";
      break;
    case "SUBSCRIPTION_STATE_PENDING":
      state = "pending";
      break;
    case "SUBSCRIPTION_STATE_EXPIRED":
    case "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED":
      state = "expired";
      break;
    default:
      return { ok: false, reason: "malformed" };
  }
  if ((state === "active" || state === "grace") && expiresAt === null) return { ok: false, reason: "malformed" };
  return {
    ok: true,
    record: {
      platform: "google",
      reference: token,
      product: item.productId,
      plan: "monthly",
      state,
      environment: sub.testPurchase ? "sandbox" : "production",
      expiresAt,
      renewing: renewing && (state === "active" || state === "grace" || state === "on_hold"),
      account: sub.externalAccountIdentifiers?.obfuscatedExternalAccountId ?? null,
      acknowledged: sub.acknowledgementState === "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED",
      // A canceled pending purchase points to the still-current subscription.
      linkedReference: sub.subscriptionState !== "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED" &&
          typeof sub.linkedPurchaseToken === "string" ? sub.linkedPurchaseToken : undefined,
    },
  };
}

export type PlayProduct = {
  purchaseState?: number;
  acknowledgementState?: number;
  obfuscatedExternalAccountId?: string;
  purchaseType?: number;
};

/** Maps purchases.products.get for the one-time Lifetime product. */
export function mapPlayProduct(
  token: string,
  product: string,
  purchase: PlayProduct,
  products: Map<string, Plan>,
): Mapped {
  if (products.get(product) !== "lifetime") return { ok: false, reason: "product" };
  // purchaseType: absent = real purchase, 0 = license test, 1 = promo code,
  // 2 = rewarded (never a Lifetime).
  if (purchase.purchaseType === 2) return { ok: false, reason: "product" };
  const state: State | undefined = ({ 0: "active", 1: "revoked", 2: "pending" } as Record<number, State>)[
    purchase.purchaseState ?? -1
  ];
  if (!state) return { ok: false, reason: "malformed" };
  return {
    ok: true,
    record: {
      platform: "google",
      reference: token,
      product,
      plan: "lifetime",
      state,
      environment: purchase.purchaseType === 0 ? "sandbox" : "production",
      expiresAt: null,
      renewing: false,
      account: purchase.obfuscatedExternalAccountId ?? null,
      acknowledged: purchase.acknowledgementState === 1,
    },
  };
}

// ---------------------------------------------------------------- JWT / JWS

type Jws = { header: Record<string, unknown>; payload: Record<string, unknown>; signed: Uint8Array; signature: Uint8Array };

function splitJws(token: string, maxLength = 32_768): Jws {
  if (typeof token !== "string" || token.length > maxLength) throw new Error("token too long");
  const parts = token.split(".");
  if (parts.length !== 3) throw new Error("not a compact JWS");
  const header = object(json(base64UrlDecode(parts[0])));
  const payload = object(json(base64UrlDecode(parts[1])));
  if (!header || !payload) throw new Error("bad JWS");
  return {
    header,
    payload,
    signed: encoder.encode(`${parts[0]}.${parts[1]}`),
    signature: base64UrlDecode(parts[2]),
  };
}

export type GoogleJwk = { kid: string; kty: string; n: string; e: string; alg?: string };

/**
 * Verifies the OIDC token Pub/Sub push attaches: RS256 by a Google key,
 * issuer accounts.google.com, the configured audience and the configured
 * push service account (email verified), not expired.
 */
export async function verifyGoogleOidc(
  token: string,
  keys: GoogleJwk[],
  expected: { audience: string; email: string; now: number },
): Promise<boolean> {
  try {
    const jws = splitJws(token, 8_192);
    if (jws.header.alg !== "RS256" || typeof jws.header.kid !== "string") return false;
    const jwk = keys.find((key) => key.kid === jws.header.kid && key.kty === "RSA");
    if (!jwk) return false;
    const key = await crypto.subtle.importKey(
      "jwk",
      { kty: "RSA", n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
    if (!await crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, buffer(jws.signature), buffer(jws.signed))) return false;
    const claims = jws.payload;
    const seconds = expected.now / 1000;
    return (claims.iss === "https://accounts.google.com" || claims.iss === "accounts.google.com") &&
      claims.aud === expected.audience &&
      typeof claims.email === "string" && claims.email.toLowerCase() === expected.email.toLowerCase() &&
      claims.email_verified === true &&
      typeof claims.exp === "number" && claims.exp > seconds &&
      typeof claims.iat === "number" && claims.iat <= seconds + 300;
  } catch {
    return false;
  }
}

// ---------------------------------------------------------------- X.509 (DER)

type Der = { tag: number; start: number; header: number; end: number };

function readDer(bytes: Uint8Array, offset: number): Der {
  if (offset + 2 > bytes.length) throw new Error("DER truncated");
  const tag = bytes[offset];
  let length = bytes[offset + 1];
  let header = 2;
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count === 0 || count > 3) throw new Error("DER length unsupported");
    length = 0;
    for (let i = 0; i < count; i++) length = length * 256 + bytes[offset + 2 + i];
    header += count;
  }
  const end = offset + header + length;
  if (end > bytes.length) throw new Error("DER truncated");
  return { tag, start: offset, header, end };
}

function derChildren(bytes: Uint8Array, node: Der): Der[] {
  const out: Der[] = [];
  for (let offset = node.start + node.header; offset < node.end;) {
    const child = readDer(bytes, offset);
    out.push(child);
    offset = child.end;
  }
  return out;
}

const body = (bytes: Uint8Array, node: Der) => bytes.subarray(node.start + node.header, node.end);
const whole = (bytes: Uint8Array, node: Der) => bytes.subarray(node.start, node.end);

function oid(bytes: Uint8Array): string {
  const parts = [Math.floor(bytes[0] / 40), bytes[0] % 40];
  let value = 0;
  for (let i = 1; i < bytes.length; i++) {
    value = value * 128 + (bytes[i] & 0x7f);
    if (!(bytes[i] & 0x80)) {
      parts.push(value);
      value = 0;
    }
  }
  return parts.join(".");
}

function derTime(bytes: Uint8Array, node: Der): number {
  const text = decoder.decode(body(bytes, node));
  const match = node.tag === 0x17
    ? /^(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/.exec(text)
    : /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/.exec(text);
  if (!match) throw new Error("bad certificate time");
  let year = Number(match[1]);
  if (node.tag === 0x17) year += year < 50 ? 2000 : 1900;
  return Date.UTC(year, Number(match[2]) - 1, Number(match[3]), Number(match[4]), Number(match[5]), Number(match[6]));
}

type Certificate = {
  der: Uint8Array;
  tbs: Uint8Array;
  signatureAlgorithm: string;
  signature: Uint8Array; // DER ECDSA-Sig-Value
  issuer: string;
  subject: string;
  notBefore: number;
  notAfter: number;
  spki: Uint8Array;
  curve: string;
  extensions: Set<string>;
  ca: boolean;
};

const curves: Record<string, { name: string; size: number }> = {
  "1.2.840.10045.3.1.7": { name: "P-256", size: 32 },
  "1.3.132.0.34": { name: "P-384", size: 48 },
};
const hashes: Record<string, string> = {
  "1.2.840.10045.4.3.2": "SHA-256",
  "1.2.840.10045.4.3.3": "SHA-384",
};

function parseCertificate(der: Uint8Array): Certificate {
  const root = readDer(der, 0);
  if (root.tag !== 0x30 || root.end !== der.length) throw new Error("not a certificate");
  const [tbsNode, algorithmNode, signatureNode] = derChildren(der, root);
  if (!tbsNode || !algorithmNode || signatureNode?.tag !== 0x03) throw new Error("bad certificate");
  const fields = derChildren(der, tbsNode);
  let index = fields[0]?.tag === 0xa0 ? 1 : 0;
  index++; // serial number
  index++; // signature algorithm (repeated)
  const issuer = fields[index++];
  const validity = fields[index++];
  const subject = fields[index++];
  const spkiNode = fields[index++];
  if (!issuer || !validity || !subject || !spkiNode) throw new Error("bad certificate");
  const [notBefore, notAfter] = derChildren(der, validity);
  const [spkiAlgorithm] = derChildren(der, spkiNode);
  const [keyType, curveNode] = derChildren(der, spkiAlgorithm);
  if (oid(body(der, keyType)) !== "1.2.840.10045.2.1" || !curveNode) throw new Error("not an EC key");
  const extensions = new Set<string>();
  let ca = false;
  for (const field of fields.slice(index)) {
    if (field.tag !== 0xa3) continue;
    const [list] = derChildren(der, field);
    for (const extension of derChildren(der, list)) {
      const parts = derChildren(der, extension);
      const id = oid(body(der, parts[0]));
      extensions.add(id);
      if (id === "2.5.29.19") {
        const value = body(der, parts[parts.length - 1]);
        const sequence = readDer(value, 0);
        const inner = derChildren(value, sequence);
        ca = inner[0]?.tag === 0x01 && value[inner[0].start + inner[0].header] !== 0;
      }
    }
  }
  const signatureBits = body(der, signatureNode);
  if (signatureBits[0] !== 0) throw new Error("bad signature bits");
  return {
    der,
    tbs: whole(der, tbsNode),
    signatureAlgorithm: oid(body(der, derChildren(der, algorithmNode)[0])),
    signature: signatureBits.subarray(1),
    issuer: hex(whole(der, issuer)),
    subject: hex(whole(der, subject)),
    notBefore: derTime(der, notBefore),
    notAfter: derTime(der, notAfter),
    spki: whole(der, spkiNode),
    curve: oid(body(der, curveNode)),
    extensions,
    ca,
  };
}

/** DER ECDSA-Sig-Value to the fixed-size r||s form Web Crypto verifies. */
function rawSignature(der: Uint8Array, size: number): Uint8Array {
  const sequence = readDer(der, 0);
  if (sequence.tag !== 0x30 || sequence.end !== der.length) throw new Error("bad ECDSA signature");
  const parts = derChildren(der, sequence);
  if (parts.length !== 2 || parts.some((part) => part.tag !== 0x02)) throw new Error("bad ECDSA signature");
  const out = new Uint8Array(size * 2);
  parts.forEach((part, i) => {
    let value = body(der, part);
    while (value.length > size && value[0] === 0) value = value.subarray(1);
    if (value.length > size) throw new Error("bad ECDSA integer");
    out.set(value, (i + 1) * size - value.length);
  });
  return out;
}

async function publicKey(certificate: Certificate): Promise<CryptoKey> {
  const curve = curves[certificate.curve];
  if (!curve) throw new Error("unsupported curve");
  return crypto.subtle.importKey("spki", buffer(certificate.spki), { name: "ECDSA", namedCurve: curve.name }, false, [
    "verify",
  ]);
}

async function signedBy(child: Certificate, issuer: Certificate): Promise<boolean> {
  const hash = hashes[child.signatureAlgorithm];
  const curve = curves[issuer.curve];
  if (!hash || !curve || child.issuer !== issuer.subject) return false;
  return crypto.subtle.verify(
    { name: "ECDSA", hash },
    await publicKey(issuer),
    buffer(rawSignature(child.signature, curve.size)),
    buffer(child.tbs),
  );
}

/** SHA-256 of Apple Root CA - G3 (https://www.apple.com/certificateauthority/AppleRootCA-G3.cer). */
export const appleRootG3Sha256 = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
const appleLeafMarker = "1.2.840.113635.100.6.11.1";
const appleIntermediateMarker = "1.2.840.113635.100.6.2.1";

/**
 * Verifies an App Store signed payload (signedTransactionInfo,
 * signedRenewalInfo, or a Server Notification V2 signedPayload): ES256, an
 * x5c chain of exactly leaf, Apple intermediate and the pinned Apple root,
 * each signature and validity period checked, Apple's marker extensions
 * present. Returns the payload or null. Online revocation (OCSP) is not
 * checked here; the App Store Server API lookup that follows is the
 * authoritative answer.
 */
export async function verifyAppleJws(
  token: string,
  options: { now: number; rootSha256?: string },
): Promise<Record<string, unknown> | null> {
  try {
    const jws = splitJws(token);
    const chain = jws.header.x5c;
    if (jws.header.alg !== "ES256" || !Array.isArray(chain) || chain.length !== 3 ||
      chain.some((item) => typeof item !== "string" || item.length > 8_192)) return null;
    const [leaf, intermediate, root] = (chain as string[]).map((item) => parseCertificate(base64Decode(item)));
    const rootDigest = hex(new Uint8Array(await crypto.subtle.digest("SHA-256", buffer(root.der))));
    if (rootDigest !== (options.rootSha256 ?? appleRootG3Sha256)) return null;
    for (const certificate of [leaf, intermediate, root]) {
      if (options.now < certificate.notBefore || options.now > certificate.notAfter) return null;
    }
    if (!leaf.extensions.has(appleLeafMarker) || !intermediate.extensions.has(appleIntermediateMarker) ||
      !intermediate.ca || leaf.ca) return null;
    if (!await signedBy(intermediate, root) || !await signedBy(leaf, intermediate)) return null;
    if (curves[leaf.curve]?.name !== "P-256" || jws.signature.length !== 64) return null;
    const valid = await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      await publicKey(leaf),
      buffer(jws.signature),
      buffer(jws.signed),
    );
    return valid ? jws.payload : null;
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- App Store

export type AppleTransaction = {
  transactionId?: string;
  originalTransactionId?: string;
  bundleId?: string;
  productId?: string;
  type?: string;
  expiresDate?: number;
  revocationDate?: number;
  appAccountToken?: string;
  environment?: string;
  inAppOwnershipType?: string;
};
export type AppleRenewal = { autoRenewStatus?: number; gracePeriodExpiresDate?: number; autoRenewProductId?: string };

export function appleEnvironment(value: unknown): Environment | null {
  return value === "Production" ? "production" : value === "Sandbox" ? "sandbox" : null;
}

/**
 * Maps a verified App Store transaction (and, for Monthly, the subscription
 * status code from Get All Subscription Statuses: 1 active, 2 expired,
 * 3 billing retry, 4 grace period, 5 revoked).
 */
export function mapAppleTransaction(
  tx: AppleTransaction,
  expected: { bundleId: string; products: Map<string, Plan>; environments: Set<Environment> },
  status?: number,
  renewal?: AppleRenewal,
): Mapped {
  if (tx.bundleId !== expected.bundleId) return { ok: false, reason: "bundle" };
  const environment = appleEnvironment(tx.environment);
  if (!environment || !expected.environments.has(environment)) return { ok: false, reason: "environment" };
  const plan = typeof tx.productId === "string" ? expected.products.get(tx.productId) : undefined;
  if (!plan || !tx.productId) return { ok: false, reason: "product" };
  if (plan === "monthly" ? tx.type !== "Auto-Renewable Subscription" : tx.type !== "Non-Consumable") {
    return { ok: false, reason: "product" };
  }
  // Family Sharing is not offered: the couple grant is the sharing model.
  if (tx.inAppOwnershipType !== undefined && tx.inAppOwnershipType !== "PURCHASED") {
    return { ok: false, reason: "ownership" };
  }
  if (typeof tx.originalTransactionId !== "string" || !/^\d{1,40}$/.test(tx.originalTransactionId)) {
    return { ok: false, reason: "malformed" };
  }
  let state: State;
  let expiresAt: number | null = null;
  if (plan === "lifetime") {
    state = tx.revocationDate ? "revoked" : "active";
  } else {
    expiresAt = typeof tx.expiresDate === "number" ? tx.expiresDate : null;
    const states: Record<number, State> = { 1: "active", 2: "expired", 3: "on_hold", 4: "grace", 5: "revoked" };
    const mapped = status === undefined ? undefined : states[status];
    if (status !== undefined && !mapped) return { ok: false, reason: "malformed" };
    state = tx.revocationDate ? "revoked" : mapped ?? "expired";
    if (state === "grace" && typeof renewal?.gracePeriodExpiresDate === "number") {
      expiresAt = Math.max(expiresAt ?? 0, renewal.gracePeriodExpiresDate);
    }
    if ((state === "active" || state === "grace") && expiresAt === null) return { ok: false, reason: "malformed" };
  }
  return {
    ok: true,
    record: {
      platform: "apple",
      reference: tx.originalTransactionId,
      product: tx.productId,
      plan,
      state,
      environment,
      expiresAt,
      renewing: plan === "monthly" && renewal?.autoRenewStatus === 1 && state !== "revoked" && state !== "expired",
      account: tx.appAccountToken ?? null,
      acknowledged: true,
    },
  };
}

// ---------------------------------------------------------------- Microsoft

const microsoftClaims = "http://schemas.microsoft.com/marketplace/2015/08/claims/key/";
const guid = /^[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}$/i;

/**
 * Reads whom a Microsoft Store ID key was made for. The signature is not
 * checked here: the key only counts once Microsoft's collections service has
 * accepted it, and this must run together with that call.
 */
export function microsoftKeyOwner(key: string, clientId: string, now: number): string | null {
  const parts = key.split(".");
  if (parts.length !== 3 || key.length > 16_384) return null;
  try {
    const claims = object(JSON.parse(decoder.decode(base64UrlDecode(parts[1]))));
    const bare = (value: unknown) => typeof value === "string" ? value.replaceAll("-", "").toLowerCase() : "";
    if (!claims || bare(claims[`${microsoftClaims}clientId`]) !== bare(clientId) ||
      claims.aud !== "https://collections.mp.microsoft.com/v6.0/keys" ||
      typeof claims.exp !== "number" || claims.exp * 1000 <= now) return null;
    return accountId(claims[`${microsoftClaims}userId`]);
  } catch {
    return null;
  }
}

export type MicrosoftItem = {
  productId?: string;
  productType?: string;
  skuType?: string;
  ownershipType?: string;
  status?: string;
  transactionId?: string;
};

/** Maps the Durable the person owns; an active one wins over a revoked one. */
export function mapMicrosoftItems(items: unknown, account: string, products: Map<string, Plan>): Mapped {
  if (!Array.isArray(items)) return { ok: false, reason: "malformed" };
  const ours = (items as MicrosoftItem[]).filter((item) =>
    typeof item?.productId === "string" && products.get(item.productId) === "lifetime" &&
    item.productType === "Durable" && item.skuType === "Full"
  );
  const item = ours.find((one) => one.status === "Active") ?? ours[0];
  if (!item) return { ok: false, reason: "product" };
  if (item.ownershipType !== undefined && item.ownershipType !== "OwnedByBeneficiary") {
    return { ok: false, reason: "ownership" };
  }
  const states: Record<string, State> = { Active: "active", Expired: "expired", Revoked: "revoked", Banned: "revoked" };
  const state = states[item.status ?? ""];
  if (!state || !guid.test(item.transactionId ?? "")) return { ok: false, reason: "malformed" };
  return {
    ok: true,
    record: {
      platform: "microsoft",
      reference: item.transactionId!.replaceAll("-", "").toLowerCase(),
      product: item.productId!,
      plan: "lifetime",
      state,
      environment: "production",
      expiresAt: null,
      renewing: false,
      account,
      acknowledged: true,
    },
  };
}

/** Grants Premium right now (mirrors miyori_cloud.purchase_grants). */
export function grants(record: StoreRecord, now: number): boolean {
  return (record.state === "active" || record.state === "grace") &&
    (record.plan === "lifetime" || (record.expiresAt ?? 0) > now);
}
