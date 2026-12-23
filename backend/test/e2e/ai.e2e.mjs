// Runs against the real AI service (Swin model on :8000). Gemini chat runs only with AI_LIVE=1 to save quota.
import assert from 'node:assert/strict';
import { deflateSync } from 'node:zlib';
import { before, describe, it } from 'node:test';
import { formData, request } from './client.mjs';
import { adminToken, confirmedAppointment, createDoctor, createPatient } from './fixtures.mjs';

const live = process.env.AI_LIVE === '1';

/** A 224x224 skin-toned PNG with a darker blotch, built without extra dependencies. */
function skinPng() {
  const size = 224;
  const rows = [];
  for (let y = 0; y < size; y++) {
    const row = [0];
    for (let x = 0; x < size; x++) {
      const spot = (x - 112) ** 2 + (y - 112) ** 2 < 40 ** 2;
      row.push(...(spot ? [150, 80, 70] : [224, 172, 140]));
    }
    rows.push(Buffer.from(row));
  }
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const length = Buffer.alloc(4); length.writeUInt32BE(data.length);
    const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(body));
    return Buffer.concat([length, body, crc]);
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(size, 0); header.writeUInt32BE(size, 4); header[8] = 8; header[9] = 2;
  const png = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', header), chunk('IDAT', deflateSync(Buffer.concat(rows))), chunk('IEND', Buffer.alloc(0)),
  ]);
  return new File([png], 'skin.png', { type: 'image/png' });
}
function crc32(buffer) {
  let crc = ~0;
  for (const byte of buffer) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ (0xedb88320 & -(crc & 1));
  }
  return ~crc >>> 0;
}

describe('AI', () => {
  let admin, patient, doctor;
  before(async () => {
    admin = await adminToken();
    patient = await createPatient();
    doctor = await createDoctor(admin);
  });

  it('diagnoses a skin image into the top 3 diseases with confidences', { timeout: 120000 }, async () => {
    const response = await request('/ai/diagnose-image', { method: 'POST', token: patient.accessToken, form: formData({ image: skinPng() }) });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    const { results } = response.body;
    assert.equal(results.length, 3);
    for (const item of results) {
      assert.equal(typeof item.disease, 'string');
      assert.ok(item.confidence >= 0 && item.confidence <= 1);
    }
    assert.ok(results[0].confidence >= results[1].confidence && results[1].confidence >= results[2].confidence);
  });

  it('rejects a missing or non-image upload with 400', async () => {
    assert.equal((await request('/ai/diagnose-image', { method: 'POST', token: patient.accessToken, form: formData({}) })).status, 400);
    const text = new File(['hello'], 'a.txt', { type: 'text/plain' });
    assert.equal((await request('/ai/diagnose-image', { method: 'POST', token: patient.accessToken, form: formData({ image: text }) })).status, 400);
    const fake = new File(['not really a png'], 'a.png', { type: 'image/png' });
    assert.equal((await request('/ai/diagnose-image', { method: 'POST', token: patient.accessToken, form: formData({ image: fake }) })).status, 400);
  });

  it('rejects empty symptoms without calling Gemini', async () => {
    for (const body of [{}, { symptoms: '' }, { symptoms: '   ' }, { symptoms: 42 }, { symptoms: 'x'.repeat(4001) }]) {
      const response = await request('/ai/chat', { method: 'POST', token: patient.accessToken, body });
      assert.equal(response.status, 400, `${JSON.stringify(body).slice(0, 40)} → ${response.status}`);
      assert.ok(Array.isArray(response.body.message), 'a validation error, not a forwarded AI-service error');
    }
  });

  it('analyses symptoms with Gemini', { skip: !live && 'set AI_LIVE=1 to call Gemini', timeout: 60000 }, async () => {
    const response = await request('/ai/chat', { method: 'POST', token: patient.accessToken, body: { symptoms: 'Ngứa, nổi mẩn đỏ ở cánh tay 3 ngày' } });
    assert.equal(response.status, 200, JSON.stringify(response.body));
    assert.ok(Array.isArray(response.body.results) && response.body.results.length > 0);
  });

  describe('reports', () => {
    let appointment, other;
    before(async () => {
      ({ appointment } = await confirmedAppointment(admin, { patient, doctor }));
      other = await createDoctor(admin);
      const saved = await request('/ai/report', {
        method: 'POST', token: patient.accessToken, form: formData({ image: skinPng(), symptoms: '', appointmentId: appointment.id }),
      });
      assert.equal(saved.status, 201, String(saved.body).slice(0, 200));
      assert.ok(saved.body.startsWith('%PDF'));
    });

    it('lets the appointment\'s doctor download the saved PDF', async () => {
      for (const path of [`/doctor/report/${appointment.id}`, `/ai/report/${appointment.id}`]) {
        const response = await request(path, { token: doctor.accessToken });
        assert.equal(response.status, 200, path);
        assert.ok(response.body.startsWith('%PDF'), path);
      }
    });

    it('hides the report from other doctors (403)', async () => {
      for (const path of [`/doctor/report/${appointment.id}`, `/ai/report/${appointment.id}`]) {
        assert.equal((await request(path, { token: other.accessToken })).status, 403, path);
      }
    });

    it('refuses to attach a report to another patient\'s appointment', async () => {
      const stranger = await createPatient();
      const response = await request('/ai/report', { method: 'POST', token: stranger.accessToken, form: formData({ symptoms: '', appointmentId: appointment.id }) });
      assert.equal(response.status, 403);
    });

    it('returns 404 when no report was saved', async () => {
      const { appointment: empty } = await confirmedAppointment(admin, { patient, doctor });
      assert.equal((await request(`/doctor/report/${empty.id}`, { token: doctor.accessToken })).status, 404);
    });
  });
});
