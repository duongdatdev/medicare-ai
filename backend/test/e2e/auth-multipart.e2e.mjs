// FIX-05, FIX-06: registration as the Flutter app sends it (multipart, every field a string).
import assert from 'node:assert/strict';
import { before, describe, it } from 'node:test';
import { adminToken, formData, pngFile, request, unique, uniqueCccd } from './client.mjs';

const patientFields = () => ({
  cccd: uniqueCccd(),
  email: `multipart-${unique()}@example.test`,
  password: 'e2e-test-password',
  name: 'Multipart Patient',
  gender: 'female',
  age: '30',
  birthDate: '1996-04-05',
  phone: '0900000000',
  address: 'E2E test only',
});

describe('patient registration over multipart', () => {
  it('accepts a string age without an avatar (FIX-05)', async () => {
    const response = await request('/auth/register', { method: 'POST', form: formData(patientFields()) });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    assert.equal(response.body.role, 'patient');

    const profile = await request('/patient/me', { token: response.body.accessToken });
    assert.equal(profile.body.age, 30);
  });

  it('accepts a string age with an avatar (FIX-05)', async () => {
    const response = await request('/auth/register', { method: 'POST', form: formData({ ...patientFields(), avatar: pngFile() }) });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    assert.match(response.body.avatarUrl ?? '', /^\/uploads\/avatars\/.+\.png$/);
  });

  for (const age of ['', 'abc', '30.5']) {
    it(`rejects age ${JSON.stringify(age)}`, async () => {
      const response = await request('/auth/register', { method: 'POST', form: formData({ ...patientFields(), age }) });
      assert.equal(response.status, 400);
      assert.ok(response.body.message.includes('age must be an integer number'), JSON.stringify(response.body));
    });
  }

  for (const age of ['-1', '999']) {
    it(`rejects out-of-range age ${age}`, async () => {
      const response = await request('/auth/register', { method: 'POST', form: formData({ ...patientFields(), age }) });
      assert.equal(response.status, 400, JSON.stringify(response.body));
    });
  }
});

describe('doctor registration over multipart', () => {
  let admin;
  before(async () => { admin = await adminToken(); });

  const doctorFields = () => ({
    email: `multipart-doctor-${unique()}@example.test`,
    password: 'e2e-test-password',
    name: 'Multipart Doctor',
    age: '40',
    dateOfBirth: '1986-01-01',
    gender: 'male',
    phone: '0900000001',
    address: 'E2E test only',
    avatar: pngFile(),
  });

  it('accepts a string age (FIX-06)', async () => {
    const response = await request('/auth/register-doctor', { method: 'POST', token: admin, form: formData(doctorFields()) });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    assert.equal(response.body.role, 'doctor');
  });

  for (const age of ['-1', '999']) {
    it(`rejects out-of-range age ${age}`, async () => {
      const response = await request('/auth/register-doctor', { method: 'POST', token: admin, form: formData({ ...doctorFields(), age }) });
      assert.equal(response.status, 400, JSON.stringify(response.body));
    });
  }

  it('still requires an avatar', async () => {
    const { avatar: _avatar, ...fields } = doctorFields();
    const response = await request('/auth/register-doctor', { method: 'POST', token: admin, form: formData(fields) });
    assert.equal(response.status, 400);
  });
});
