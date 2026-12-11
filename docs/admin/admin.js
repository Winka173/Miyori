// Miyori operations page. Uses only the public URL and publishable key; every
// call is an admin RPC that checks the admin role and an aal2 session on the
// server. The session lives in memory only and ends when the tab closes.
const element = (id) => document.getElementById(id);
const status = element('status');
const steps = ['send', 'verify', 'factor'];
let sb;
let address;
let role = 'viewer';
let pending = false;

function say(text) { status.textContent = text; }

function step(name) {
  for (const id of steps) element(id).hidden = id !== name;
  element('dashboard').hidden = name !== 'dashboard';
  const field = name && name !== 'dashboard' ? element(name).querySelector('input, select') : null;
  field?.focus();
}

async function call(name, params) {
  const { data, error } = await sb.rpc(`miyori_v3_${name}`, params);
  if (error) throw Object.assign(new Error(error.message), { code: error.code });
  return data;
}

function guard(action, failure) {
  return async (event) => {
    event?.preventDefault();
    if (pending) return;
    pending = true;
    const buttons = [...document.querySelectorAll('button')];
    for (const button of buttons) button.disabled = true;
    say('Working…');
    try {
      await action();
    } catch (error) {
      say(error?.code === '42501'
        ? 'Access denied. An admin account with an authenticator verified in the last 12 hours is required.'
        : error?.code === '54000' ? 'Wait a few seconds before refreshing.' : failure);
    } finally {
      pending = false;
      for (const button of buttons) button.disabled = false;
    }
  };
}

function cell(row, value, number = false) {
  const td = document.createElement('td');
  td.textContent = value == null ? '' : String(value);
  if (number) td.className = 'number';
  row.append(td);
  return td;
}

function label(key) { return key.replaceAll('_', ' '); }

function card(title, values) {
  const section = document.createElement('section');
  section.className = 'card';
  const heading = document.createElement('h3');
  heading.textContent = label(title);
  const table = document.createElement('table');
  const add = (name, value) => {
    if (value && typeof value === 'object') {
      for (const [inner, innerValue] of Object.entries(value)) add(`${name} · ${inner}`, innerValue);
      return;
    }
    const row = document.createElement('tr');
    const th = document.createElement('th');
    th.textContent = label(name);
    row.append(th);
    cell(row, typeof value === 'number' ? value.toLocaleString() : value, true);
    table.append(row);
  };
  for (const [name, value] of Object.entries(values ?? {})) add(name, value);
  section.append(heading, table);
  return section;
}

async function loadOverview() {
  const overview = await call('admin_overview');
  element('generated').textContent = `Generated ${new Date(overview.generated_at).toLocaleString()}`;
  const cards = Object.entries(overview).filter(([name]) => name !== 'generated_at')
    .map(([name, values]) => card(name, values));
  element('overview').replaceChildren(...cards);
}

async function loadJobs() {
  const jobs = await call('admin_jobs', { status_filter: element('job-filter').value, page_limit: 100 });
  const rows = jobs.map((job) => {
    const row = document.createElement('tr');
    cell(row, job.kind);
    cell(row, job.status);
    cell(row, job.attempts, true);
    cell(row, job.lag_minutes, true);
    cell(row, job.error);
    const actions = cell(row, '');
    if (role === 'operator') {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'secondary';
      const retry = job.status === 'failed';
      button.textContent = retry ? 'Retry' : 'Cancel';
      button.addEventListener('click', guard(async () => {
        if (!retry && !confirm('Cancel this job? It will not run.')) { say(''); return; }
        const changed = await call(retry ? 'admin_retry_job' : 'admin_cancel_job', { job: job.id });
        say(changed ? 'Done.' : 'The job changed state. Reload to see it.');
        await loadJobs();
      }, 'The job action failed.'));
      if (retry || job.status === 'pending' || job.status === 'running') actions.append(button);
    }
    return row;
  });
  element('jobs').replaceChildren(...rows);
}

async function loadFlags() {
  const flags = await call('admin_flags');
  element('flags').replaceChildren(...flags.map((flag) => {
    const row = document.createElement('tr');
    cell(row, flag.key);
    cell(row, flag.client_visible ? 'Yes' : 'No');
    cell(row, flag.description);
    const toggle = document.createElement('input');
    toggle.type = 'checkbox';
    toggle.checked = flag.enabled;
    toggle.disabled = role !== 'operator';
    toggle.setAttribute('aria-label', `Enable ${flag.key}`);
    toggle.addEventListener('change', guard(async () => {
      await call('admin_set_flag', { flag: flag.key, value: toggle.checked });
      say(`${flag.key} is now ${toggle.checked ? 'on' : 'off'}.`);
    }, 'The flag could not be changed.'));
    cell(row, '').append(toggle);
    return row;
  }));
}

async function loadAudit() {
  const rows = await call('admin_audit', { page_limit: 50 });
  element('audit').replaceChildren(...rows.map((entry) => {
    const row = document.createElement('tr');
    cell(row, new Date(entry.at).toLocaleString());
    cell(row, entry.self ? 'You' : 'Another admin');
    cell(row, entry.action);
    cell(row, entry.target);
    cell(row, Object.keys(entry.details ?? {}).length ? JSON.stringify(entry.details) : '');
    return row;
  }));
}

async function openDashboard() {
  const me = await call('admin_whoami');
  role = me.role === 'operator' ? 'operator' : 'viewer';
  element('role').textContent = `Signed in as ${role}.`;
  step('dashboard');
  await loadOverview();
  await loadFlags();
  await loadAudit();
  say('');
}

element('send').addEventListener('submit', guard(async () => {
  address = element('email').value.trim();
  await sb.auth.signInWithOtp({ email: address, options: { shouldCreateUser: false } });
  say('If this address has an account, a code is on its way.');
  step('verify');
}, 'The code could not be sent. Try again.'));

element('verify').addEventListener('submit', guard(async () => {
  const { error } = await sb.auth.verifyOtp({ email: address, token: element('email-code').value, type: 'email' });
  element('email-code').value = '';
  if (error) throw error;
  const { data, error: listError } = await sb.auth.mfa.listFactors();
  if (listError) throw listError;
  const factors = (data?.totp ?? []).filter((factor) => factor.status === 'verified');
  if (!factors.length) {
    await sb.auth.signOut({ scope: 'local' });
    step('send');
    say('Admin access needs an authenticator. Enroll one in Miyori (Our cloud space → Two-step verification) and sign in again.');
    return;
  }
  element('authenticator').replaceChildren(...factors.map((factor, index) =>
    new Option(factor.friendly_name || `Authenticator ${index + 1}`, factor.id)));
  step('factor');
  say('Email verified.');
}, 'The email code could not be verified.'));

element('factor').addEventListener('submit', guard(async () => {
  const factorId = element('authenticator').value;
  const challenge = await sb.auth.mfa.challenge({ factorId });
  if (challenge.error) throw challenge.error;
  const verified = await sb.auth.mfa.verify({ factorId, challengeId: challenge.data.id, code: element('factor-code').value });
  element('factor-code').value = '';
  if (verified.error) throw verified.error;
  await openDashboard();
}, 'The authenticator code could not be verified.'));

element('reload').addEventListener('click', guard(async () => {
  await loadOverview();
  await loadFlags();
  await loadAudit();
  say('');
}, 'Could not refresh.'));

element('load-jobs').addEventListener('click', guard(async () => { await loadJobs(); say(''); },
  'Could not load jobs.'));

element('sign-out').addEventListener('click', guard(async () => {
  const { error } = await sb.auth.signOut({ scope: 'local' });
  for (const id of ['overview', 'jobs', 'flags', 'audit']) element(id).replaceChildren();
  step('send');
  say(error ? 'Signed out here, but the server did not confirm. Close this tab.' : 'Signed out.');
}, 'Sign-out failed. Close this tab.'));

try {
  // Refuse to run inside a frame (clickjacking on the flag switches).
  if (window.top !== window.self) throw new Error('framed');
  const response = await fetch('./config.json', { cache: 'no-store' });
  const project = await response.json();
  const url = new URL(project.url);
  if (url.protocol !== 'https:' || url.href !== `${url.origin}/` ||
      !/^sb_publishable_[A-Za-z0-9_-]+$/.test(project.publishableKey)) throw new Error('config');
  if (!globalThis.supabase?.createClient) throw new Error('library');
  sb = globalThis.supabase.createClient(url.origin, project.publishableKey, {
    auth: { persistSession: false, autoRefreshToken: true, detectSessionInUrl: false },
  });
  step('send');
} catch {
  say('This page is not configured. Add config.json with the project URL and publishable key.');
}
