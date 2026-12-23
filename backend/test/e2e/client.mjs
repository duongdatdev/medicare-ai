// Shared HTTP helpers for the e2e suites. Run against a local BE on the dacn_test database.
import { appendFileSync } from 'node:fs';
import { basename } from 'node:path';
import { fileURLToPath } from 'node:url';

/** Every request is logged as "suite<TAB>METHOD<TAB>/path" so route-coverage.mjs checks what the suites really call. */
export const requestLog = fileURLToPath(new URL('./.requests.log', import.meta.url));
const suite = basename(process.argv[1] ?? 'unknown');
export const baseUrl = process.env.API_BASE_URL ?? 'http://localhost:3000';

/** JSON body by default; pass `form` (FormData) to send multipart like the Flutter app does. */
export async function request(path, { method = 'GET', token, body, form, headers = {} } = {}) {
  appendFileSync(requestLog, `${suite}\t${method.toUpperCase()}\t${path.split('?')[0]}\n`);
  const response = await fetch(`${baseUrl}${path}`, {
    method,
    headers: {
      ...(body ? { 'content-type': 'application/json' } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
    body: form ?? (body ? JSON.stringify(body) : undefined),
  });
  return {
    status: response.status,
    body: response.headers.get('content-type')?.includes('application/json') ? await response.json() : await response.text(),
  };
}

/** Builds multipart form data; File/Blob values are sent as file parts. */
export function formData(fields) {
  const form = new FormData();
  for (const [key, value] of Object.entries(fields)) {
    if (value instanceof Blob) form.append(key, value, value.name ?? 'upload.bin');
    else form.append(key, String(value));
  }
  return form;
}

// Smallest valid PNG (1x1 transparent pixel).
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=', 'base64');
export const pngFile = (name = 'avatar.png') => new File([png], name, { type: 'image/png' });

let counter = 0;
/** Unique suffix so suites can run repeatedly against the same database. */
export function unique() {
  counter += 1;
  return `${Date.now()}${process.pid}${counter}`;
}
export const uniqueCccd = () => unique().slice(-12).padStart(12, '1');

export async function adminToken() {
  const email = process.env.BOOTSTRAP_ADMIN_EMAIL;
  const password = process.env.BOOTSTRAP_ADMIN_PASSWORD;
  if (!email || !password) throw new Error('Set BOOTSTRAP_ADMIN_EMAIL and BOOTSTRAP_ADMIN_PASSWORD in backend/.env');
  const login = await request('/auth/login', { method: 'POST', body: { email, password } });
  if (login.status !== 201) throw new Error(`Admin login failed: ${login.status}`);
  return login.body.accessToken;
}
