const element = id => document.getElementById(id);
const status = element('status');
const receipt = element('receipt');
const storageKey = 'miyori-deletion-receipt';
const receiptPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const steps = ['send', 'verify', 'factor', 'confirm'];
const translate = (english, vietnamese) => document.documentElement.lang === 'vi' ? vietnamese : english;
let project;
let session;
let address;
let pending = false;
let submittedReceipt = null;

function step(name) {
  for (const id of steps) element(id).hidden = id !== name;
  if (name) element(name).querySelector('input, select').focus();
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

form('send', async () => {
  address = element('email').value.trim();
  await request('/auth/v1/otp', { email: address, create_user: false }).catch(() => {
    // Keep registered addresses private. The verification step handles delivery failures.
  });
  status.textContent = translate('If there is a Miyori account for this address, a code will arrive by email.',
    'Nếu địa chỉ đã đăng ký Miyori, mã xác minh sẽ được gửi qua email.');
  step('verify');
}, translate('The request failed. Check your connection and try again.',
  'Chưa gửi được yêu cầu. Hãy kiểm tra kết nối rồi thử lại.'));

element('restart').onclick = () => {
  session = null;
  element('email-code').value = '';
  status.textContent = '';
  step('send');
};

form('verify', async () => {
  session = await request('/auth/v1/verify', {
    email: address,
    token: element('email-code').value,
    type: 'email',
  });
  element('email-code').value = '';
  const user = await request('/auth/v1/user', null, session.access_token, 'GET');
  const factors = (user.factors ?? []).filter(factor =>
    factor.status === 'verified' && factor.factor_type === 'totp');
  element('authenticator').replaceChildren(...factors.map((factor, index) =>
    new Option(`${translate('Authenticator', 'Ứng dụng xác thực')} ${index + 1}`, factor.id)));
  step(factors.length ? 'factor' : 'confirm');
  status.textContent = translate('Email verified.', 'Đã xác minh email.');
}, translate('The email code could not be verified. Check the code or request a new one.',
  'Chưa xác minh được email. Hãy kiểm tra mã hoặc lấy mã mới.'));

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
  address = null;
  element('email').value = '';
  step(null);
  showStatus(result);
  receipt.focus();
}, translate('The request could not be confirmed. Check the receipt status or reload to verify your email again.',
  'Chưa xác nhận được yêu cầu. Hãy kiểm tra biên nhận hoặc tải lại trang để xác minh email.'));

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
  step('send');
} catch {
  status.textContent = translate(
    'Account deletion is temporarily unavailable on this page. You can open Our cloud space in Miyori to delete your account.',
    'Tạm thời chưa thể xóa tài khoản trên trang này. Hãy mở Không gian đám mây trong Miyori để xóa tài khoản.');
}
