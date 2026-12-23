// Shared HTTP helpers for the e2e suites. Run against a local BE on the dacn_test database.
export const baseUrl = process.env.API_BASE_URL ?? 'http://localhost:3000';

/** JSON body by default; pass `form` (FormData) to send multipart like the Flutter app does. */
export async function request(path, { method = 'GET', token, body, form, headers = {} } = {}) {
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
