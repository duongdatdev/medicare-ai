import assert from 'node:assert/strict';
import { before, describe, it } from 'node:test';
import { baseUrl, formData, pngFile, request, unique } from './client.mjs';
import { adminToken, createDisease, createDoctor, openShift } from './fixtures.mjs';

describe('admin: doctors', () => {
  let admin, doctor;
  before(async () => {
    admin = await adminToken();
    doctor = await createDoctor(admin);
  });

  it('lists, shows and updates a doctor', async () => {
    const list = await request('/doctor/list', { token: admin });
    assert.ok(list.body.some((item) => item.id === doctor.doctorId));
    const detail = await request(`/doctor/detail/${doctor.doctorId}`, { token: admin });
    assert.equal(detail.status, 200);
    const updated = await request(`/doctor/update/${doctor.doctorId}`, { method: 'PUT', token: admin, body: { name: 'E2E Renamed', phone: '0911111111' } });
    assert.equal(updated.status, 200, JSON.stringify(updated.body));
    assert.equal(updated.body.name, 'E2E Renamed');
    assert.equal((await request('/doctor/detail/999999', { token: admin })).status, 404);
  });

  it('saves the gender and birth date the edit form sends (BUG-14)', async () => {
    const response = await request(`/doctor/update/${doctor.doctorId}`, { method: 'PUT', token: admin, body: { gender: 'female', dateOfBirth: '1980-05-06' } });
    assert.equal(response.status, 200, JSON.stringify(response.body));
    const detail = await request(`/doctor/detail/${doctor.doctorId}`, { token: admin });
    assert.equal(detail.body.gender, 'female');
    assert.equal(new Date(detail.body.dateOfBirth).toLocaleDateString('en-CA', { timeZone: 'Asia/Ho_Chi_Minh' }), '1980-05-06');
    for (const body of [{ gender: 'robot' }, { dateOfBirth: 'not-a-date' }, { gender: null }]) {
      assert.equal((await request(`/doctor/update/${doctor.doctorId}`, { method: 'PUT', token: admin, body })).status, 400, JSON.stringify(body));
    }
  });

  it('rejects invalid doctor updates with 400', async () => {
    for (const body of [{ name: null }, { name: '' }, { age: 'abc' }, { age: -1 }, { phone: null }]) {
      const response = await request(`/doctor/update/${doctor.doctorId}`, { method: 'PUT', token: admin, body });
      assert.equal(response.status, 400, `${JSON.stringify(body)} → ${response.status} ${JSON.stringify(response.body)}`);
    }
  });

  it('rejects an out-of-range age when creating a doctor', async () => {
    for (const age of [-1, 999]) {
      const response = await request('/doctor/register-admin', {
        method: 'POST', token: admin,
        body: { email: `age-${unique()}@example.test`, password: 'e2e-test-password', name: 'Age', age, dateOfBirth: '1986-01-01', gender: 'male', phone: '0900000001', address: 'E2E' },
      });
      assert.equal(response.status, 400, `${age} → ${response.status}`);
    }
  });

  it('rejects a duplicate doctor email with 409', async () => {
    const response = await request('/doctor/register-admin', {
      method: 'POST', token: admin,
      body: { email: doctor.email, password: 'e2e-test-password', name: 'Dup', age: 40, dateOfBirth: '1986-01-01', gender: 'male', phone: '0900000001', address: 'E2E' },
    });
    assert.equal(response.status, 409);
  });

  it('pays salaries from scheduled and cancelled shift hours', async () => {
    const fresh = await createDoctor(admin);
    await openShift(fresh);
    const { assignment } = await openShift(fresh);
    await request(`/doctor/cancel-assignment/${assignment.id}`, { method: 'POST', token: fresh.accessToken });
    const response = await request('/admin/doctor-salaries?hourlyRate=100000', { token: admin });
    assert.equal(response.status, 200);
    const row = response.body.find((item) => item.doctorId === fresh.doctorId);
    // A future morning shift counts its 4 scheduled hours; a shift cancelled before it starts counts 0.
    assert.deepEqual({ hours: row.totalHours, rate: row.hourlyRate, salary: row.salary }, { hours: 4, rate: 100000, salary: 400000 });
  });
});

describe('admin: diseases', () => {
  let admin, doctor;
  before(async () => {
    admin = await adminToken();
    doctor = await createDoctor(admin);
  });

  it('creates, updates and hides a disease from doctors when inactive', async () => {
    const disease = await createDisease(admin, { price: 90000, bhytCovered: false });
    const patched = await request(`/diseases/${disease.id}`, { method: 'PATCH', token: admin, body: { price: 95000, bhytCovered: true } });
    assert.equal(patched.status, 200);
    assert.equal(patched.body.price, 95000);
    assert.equal(patched.body.bhytCovered, true);
    await request(`/diseases/${disease.id}`, { method: 'PATCH', token: admin, body: { active: false } });
    const forDoctor = await request('/diseases', { token: doctor.accessToken });
    assert.ok(!forDoctor.body.items.some((item) => item.id === disease.id));
    const forAdmin = await request('/diseases', { token: admin });
    assert.ok(forAdmin.body.items.some((item) => item.id === disease.id));
  });

  it('rejects invalid diseases with 400 and unknown ids with 404', async () => {
    for (const body of [{}, { name: '', price: 1 }, { name: 'x', price: -1 }, { name: 'x', price: 1.5 }, { name: 'x', price: '100' }]) {
      assert.equal((await request('/diseases', { method: 'POST', token: admin, body })).status, 400, JSON.stringify(body));
    }
    const disease = await createDisease(admin);
    for (const body of [{ name: null }, { price: null }, { active: 'no' }]) {
      const response = await request(`/diseases/${disease.id}`, { method: 'PATCH', token: admin, body });
      assert.equal(response.status, 400, `${JSON.stringify(body)} → ${response.status}`);
    }
    assert.equal((await request('/diseases/999999', { method: 'PATCH', token: admin, body: { price: 1 } })).status, 404);
  });
});

describe('admin: news', () => {
  let admin;
  before(async () => { admin = await adminToken(); });
  const post = (fields) => request('/news', { method: 'POST', token: admin, form: formData(fields) });
  const valid = () => ({ title: `E2E news ${unique()}`, url: 'https://example.test/article' });

  it('requires a valid image of at most 2 MB', async () => {
    assert.equal((await post(valid())).status, 400, 'missing image');
    assert.equal((await post({ ...valid(), image: new File(['not an image'], 'a.txt', { type: 'text/plain' }) })).status, 400, 'wrong type');
    const big = new File([new Uint8Array(2 * 1024 * 1024 + 1)], 'big.png', { type: 'image/png' });
    assert.equal((await post({ ...valid(), image: big })).status, 413, 'too big: multer rejects with 413 Payload Too Large');
  });

  it('rejects a bad title or url', async () => {
    assert.equal((await post({ title: '', url: 'https://example.test', image: pngFile() })).status, 400);
    assert.equal((await post({ title: 'x', url: 'javascript:alert(1)', image: pngFile() })).status, 400);
    assert.equal((await post({ title: 'x', url: 'ftp://example.test', image: pngFile() })).status, 400);
  });

  it('publishes a post with its image under /uploads and deletes both', async () => {
    const input = valid();
    const created = await post({ ...input, image: pngFile('news.png') });
    assert.equal(created.status, 201, JSON.stringify(created.body));
    assert.match(created.body.imagePath, /^\/uploads\/news\/[0-9a-f-]+\.png$/);
    const image = await fetch(`${baseUrl}${created.body.imagePath}`);
    assert.equal(image.status, 200);
    const list = await request('/news', { token: admin });
    assert.ok(list.body.some((item) => item.id === created.body.id && item.title === input.title));

    assert.equal((await request(`/news/${created.body.id}`, { method: 'DELETE', token: admin })).status, 200);
    assert.equal((await fetch(`${baseUrl}${created.body.imagePath}`)).status, 404);
    assert.equal((await request(`/news/${created.body.id}`, { method: 'DELETE', token: admin })).status, 404);
  });

  it('caps the list size', async () => {
    const response = await request('/news?limit=1000', { token: admin });
    assert.ok(response.body.length <= 50);
    assert.equal((await request('/news?limit=abc', { token: admin })).status, 200);
  });
});
