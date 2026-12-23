import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { request, uniqueCccd } from './client.mjs';
import { closeDb, insertBhytCard } from './db.mjs';
import { createPatient } from './fixtures.mjs';

after(closeDb);

describe('BHYT lookup', () => {
  it('reports an unknown card as not found', async () => {
    const response = await request('/auth/bhyt-lookup', { method: 'POST', body: { cccd: uniqueCccd(), birthDate: '1990-01-01' } });
    assert.equal(response.status, 201);
    assert.deepEqual(response.body, { found: false });
  });

  it('returns a masked card with its coverage rate', async () => {
    const cccd = uniqueCccd();
    const cardNumber = await insertBhytCard({ cccd, birthDate: '1990-01-01', level: 3 });
    const response = await request('/auth/bhyt-lookup', { method: 'POST', body: { cccd, birthDate: '1990-01-01' } });
    assert.equal(response.body.found, true);
    assert.equal(response.body.rate, 0.95);
    assert.equal(response.body.status, 'valid');
    assert.notEqual(response.body.cardNumber, cardNumber, 'card number must be masked');
    assert.equal(response.body.cardNumber.slice(-4), cardNumber.slice(-4));
  });

  it('does not match a card when the birth date differs', async () => {
    const cccd = uniqueCccd();
    await insertBhytCard({ cccd, birthDate: '1990-01-01' });
    const response = await request('/auth/bhyt-lookup', { method: 'POST', body: { cccd, birthDate: '1991-01-01' } });
    assert.deepEqual(response.body, { found: false });
  });

  it('flags an expired card', async () => {
    const cccd = uniqueCccd();
    await insertBhytCard({ cccd, birthDate: '1990-01-01', validFrom: '2015-01-01', validTo: '2020-12-31' });
    const response = await request('/auth/bhyt-lookup', { method: 'POST', body: { cccd, birthDate: '1990-01-01' } });
    assert.equal(response.body.status, 'expired');
  });

  it('rejects a malformed CCCD', async () => {
    const response = await request('/auth/bhyt-lookup', { method: 'POST', body: { cccd: '123', birthDate: '1990-01-01' } });
    assert.equal(response.status, 400);
  });
});

describe('login', () => {
  let patient;
  before(async () => { patient = await createPatient(); });

  it('accepts the issued token on a protected route', async () => {
    const root = await request('/', { token: patient.accessToken });
    assert.deepEqual([root.status, root.body], [200, 'Hello World!']);
  });

  it('returns a session for valid credentials', async () => {
    const response = await request('/auth/login', { method: 'POST', body: { email: patient.email, password: patient.password } });
    assert.equal(response.status, 201);
    assert.equal(response.body.role, 'patient');
    assert.ok(response.body.accessToken);
  });

  it('gives the same 401 for a wrong password and an unknown email', async () => {
    const wrongPassword = await request('/auth/login', { method: 'POST', body: { email: patient.email, password: 'wrong-password' } });
    const unknownEmail = await request('/auth/login', { method: 'POST', body: { email: 'nobody-here@example.test', password: 'wrong-password' } });
    assert.equal(wrongPassword.status, 401);
    assert.equal(unknownEmail.status, 401);
    assert.equal(wrongPassword.body.message, unknownEmail.body.message, 'must not reveal which emails exist');
  });
});

describe('registration rules', () => {
  it('rejects a duplicate email and a duplicate CCCD with 409', async () => {
    const patient = await createPatient();
    const base = { password: 'e2e-test-password', name: 'Dup', gender: 'other', age: 30, birthDate: '1996-04-05', phone: '0900000000', address: 'E2E' };
    const sameEmail = await request('/auth/register', { method: 'POST', body: { ...base, email: patient.email, cccd: uniqueCccd() } });
    const sameCccd = await request('/auth/register', { method: 'POST', body: { ...base, email: `other-${patient.cccd}@example.test`, cccd: patient.cccd } });
    assert.equal(sameEmail.status, 409);
    assert.equal(sameCccd.status, 409);
  });

  it('rejects a short password and an invalid email', async () => {
    const base = { name: 'Bad', gender: 'other', age: 30, birthDate: '1996-04-05', phone: '0900000000', address: 'E2E', cccd: uniqueCccd() };
    const shortPassword = await request('/auth/register', { method: 'POST', body: { ...base, email: `short-${base.cccd}@example.test`, password: 'short' } });
    const badEmail = await request('/auth/register', { method: 'POST', body: { ...base, email: 'not-an-email', password: 'e2e-test-password' } });
    assert.equal(shortPassword.status, 400);
    assert.equal(badEmail.status, 400);
  });
});

describe('patient profile', () => {
  let patient;
  before(async () => { patient = await createPatient(); });

  it('shows the insurance card linked by CCCD and birth date', async () => {
    const insured = await createPatient({ cccd: uniqueCccd(), birthDate: '1985-06-07' });
    await insertBhytCard({ cccd: insured.cccd, birthDate: '1985-06-07', level: 4 });
    const profile = await request('/patient/me', { token: insured.accessToken });
    assert.equal(profile.body.insurance.rate, 0.8);
  });

  it('updates the editable fields', async () => {
    const response = await request('/patient/me', {
      method: 'PUT', token: patient.accessToken,
      body: { name: 'Renamed Patient', phone: '0911111111', address: 'New address', age: 31 },
    });
    assert.equal(response.status, 200);
    const profile = await request('/patient/me', { token: patient.accessToken });
    assert.equal(profile.body.name, 'Renamed Patient');
    assert.equal(profile.body.age, 31);
  });

  it('ignores identity fields (id, cccd, email)', async () => {
    const before = await request('/patient/me', { token: patient.accessToken });
    await request('/patient/me', {
      method: 'PUT', token: patient.accessToken,
      body: { id: before.body.id + 1000, cccd: '000000000001', email: 'hijack@example.test' },
    });
    const after = await request('/patient/me', { token: patient.accessToken });
    assert.equal(after.body.id, before.body.id);
    assert.equal(after.body.cccd, before.body.cccd);
    assert.equal(after.body.email, before.body.email);
  });

  it('rejects invalid values with 400 instead of a server error', async () => {
    for (const body of [{ age: 'abc' }, { age: null }, { name: null }, { birthDate: 'not-a-date' }, { gender: 'robot' }, { name: '' }]) {
      const response = await request('/patient/me', { method: 'PUT', token: patient.accessToken, body });
      assert.equal(response.status, 400, `${JSON.stringify(body)} → ${response.status} ${JSON.stringify(response.body)}`);
    }
  });
});
