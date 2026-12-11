const element = id => document.getElementById(id);
const status = element('status');
const receipt = element('receipt');
const storageKey = 'miyori-deletion-receipt';
const receiptPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const steps = ['start', 'factor', 'confirm'];
const verifierKey = 'miyori-deletion-verifier';
const translate = (english, vietnamese) => document.documentElement.lang === 'vi' ? vietnamese : english;
let project;
let session;
let pending = false;
let submittedReceipt = null;

function step(name) {
  for (const id of steps) element(id).hidden = id !== name;
  if (name) element(name).querySelector('input, select, button').focus();
}

async function request(path, body, token, method = 'POST') {
  const response = await fetch(new URL(path, project.url), {
    method,
    headers: {
      apikey: project.publishableKey,
      'Content-Type': 'application/json',
      ...(token && { Authorization: `Bearer ${token}` }),
    },
    body: body == null ? undefined : JSON.stringify(body),
    cache: 'no-store',
    redirect: 'error',
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error();
  return response.json();
}

function form(id, action, error) {
  const target = element(id);
  target.addEventListener('submit', async event => {
    event.preventDefault();
    if (pending) return;
    pending = true;
    const buttons = [...document.querySelectorAll('button')];
    for (const button of buttons) button.disabled = true;
    status.textContent = translate('Working…', 'Đang xử lý…');
    try {
      await action();
    } catch {
      status.textContent = error;
    } finally {
      pending = false;
      for (const button of buttons) button.disabled = false;
    }
  });
}

async function check(value) {
  if (!receiptPattern.test(value)) throw new Error();
  return request('/rest/v1/rpc/miyori_v3_account_deletion_status', { receipt: value });
}

function showStatus(value) {
  status.textContent = value === 'completed'
    ? translate('Your Miyori account deletion is complete.', 'Đã xóa tài khoản Miyori.')
    : value === 'queued'
      ? translate('Your deletion request is in progress. Cloud access has ended.',
        'Đang xóa tài khoản. Quyền truy cập đám mây đã bị thu hồi.')
      : translate('No deletion request was found for this receipt.',
        'Không tìm thấy yêu cầu xóa tương ứng.');
}

const base64url = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes)))
  .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const pagePath = () => `${location.origin}${location.pathname}`;

form('start', async () => {
  const verifier = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const challenge = base64url(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier)));
  sessionStorage.setItem(verifierKey, verifier);
  const target = new URL('/auth/v1/authorize', project.url);
  target.search = new URLSearchParams({
    provider: 'google',
    redirect_to: pagePath(),
    code_challenge: challenge,
    code_challenge_method: 's256',
  }).toString();
  location.assign(target.href);
}, translate('Google sign-in could not start. Check your connection and try again.',
  'Chưa mở được đăng nhập Google. Hãy kiểm tra kết nối rồi thử lại.'));

async function finishSignIn(code) {
  const verifier = sessionStorage.getItem(verifierKey);
  sessionStorage.removeItem(verifierKey);
  if (!verifier) throw new Error();
  session = await request('/auth/v1/token?grant_type=pkce', { auth_code: code, code_verifier: verifier });
  const user = await request('/auth/v1/user', null, session.access_token, 'GET');
  const factors = (user.factors ?? []).filter(factor =>
    factor.status === 'verified' && factor.factor_type === 'totp');
  element('authenticator').replaceChildren(...factors.map((factor, index) =>
    new Option(`${translate('Authenticator', 'Ứng dụng xác thực')} ${index + 1}`, factor.id)));
  step(factors.length ? 'factor' : 'confirm');
  status.textContent = translate('Signed in with Google.', 'Đã đăng nhập bằng Google.');
}

form('factor', async () => {
  const base = `/auth/v1/factors/${encodeURIComponent(element('authenticator').value)}`;
  const challenge = await request(`${base}/challenge`, {}, session.access_token);
  session = await request(`${base}/verify`, {
    challenge_id: challenge.id,
    code: element('factor-code').value,
  }, session.access_token);
  element('factor-code').value = '';
  step('confirm');
  status.textContent = translate('Authenticator verified.', 'Đã xác minh mã.');
}, translate('The authenticator code could not be verified. Try a new code.',
  'Chưa xác minh được mã. Hãy thử mã mới từ ứng dụng xác thực.'));

form('confirm', async () => {
  submittedReceipt ??= crypto.randomUUID();
  receipt.value = submittedReceipt;
  try { sessionStorage.setItem(storageKey, submittedReceipt); } catch {}
  const result = await request('/rest/v1/rpc/miyori_v3_request_account_deletion',
    { receipt: submittedReceipt }, session.access_token).catch(() => check(submittedReceipt));
  if (result === 'unknown') throw new Error();
  session = null;
  step(null);
  showStatus(result);
  receipt.focus();
}, translate('The request could not be confirmed. Check the receipt status or sign in with Google again.',
  'Chưa xác nhận được yêu cầu. Hãy kiểm tra biên nhận hoặc đăng nhập Google lại.'));

form('check', async () => showStatus(await check(receipt.value.trim())),
  translate('The receipt could not be checked. Confirm the receipt and try again.',
    'Chưa tra cứu được. Hãy kiểm tra mã biên nhận rồi thử lại.'));

try {
  const config = await fetch('./config.json', { cache: 'no-store' });
  project = await config.json();
  const url = new URL(project.url);
  if (url.protocol !== 'https:' || url.href !== `${url.origin}/` ||
      !/^sb_publishable_[A-Za-z0-9_-]+$/.test(project.publishableKey)) throw new Error();
  try { receipt.value = sessionStorage.getItem(storageKey) ?? ''; } catch {}
  element('tracking').hidden = false;
  const query = new URLSearchParams(location.search);
  const code = query.get('code');
  const failed = query.has('error');
  if (code || failed) history.replaceState(null, '', location.pathname);
  if (code) {
    try {
      await finishSignIn(code);
    } catch {
      step('start');
      status.textContent = translate('Google sign-in could not be confirmed. Try again.',
        'Chưa xác nhận được đăng nhập Google. Hãy thử lại.');
    }
  } else {
    step('start');
    if (failed) status.textContent = translate('Google sign-in was cancelled or failed. Try again.',
      'Đăng nhập Google đã bị hủy hoặc lỗi. Hãy thử lại.');
  }
} catch {
  status.textContent = translate(
    'Account deletion is temporarily unavailable on this page. You can open Our cloud space in Miyori to delete your account.',
    'Tạm thời chưa thể xóa tài khoản trên trang này. Hãy mở Không gian đám mây trong Miyori để xóa tài khoản.');
}
