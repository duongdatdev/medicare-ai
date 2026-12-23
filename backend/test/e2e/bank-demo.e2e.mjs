// Sandbox bank page API (/bank/api). Requires the BE to run with BANK_DEMO_KEY and a SePay
// sandbox account number (PAYMENT_ACCOUNT_NO=SBSEPAY + 12 characters) — see docs/testing/README.md.
import assert from 'node:assert/strict';
import { randomInt } from 'node:crypto';
import { after, before, describe, it } from 'node:test';
import { request } from './client.mjs';
import { closeDb } from './db.mjs';
import { adminToken, confirmedAppointment, createDisease, createDoctor, createPatient } from './fixtures.mjs';

const bankKey = process.env.BANK_DEMO_KEY;
const sepayKey = process.env.SEPAY_API_KEY;

describe('bank demo', () => {
  let admin, doctor, patient, disease;
  before(async () => {
    assert.ok(bankKey && sepayKey, 'run with BANK_DEMO_KEY and SEPAY_API_KEY set (same values as the BE)');
    admin = await adminToken();
    doctor = await createDoctor(admin);
    patient = await createPatient();
    disease = await createDisease(admin, { price: 150000, bhytCovered: false });
  });
  after(closeDb);

  const bank = (path, init = {}) => request(`/bank/api/${path}`, { ...init, headers: { authorization: `Bearer ${bankKey}` } });
  async function qrBill() {
    const { appointment } = await confirmedAppointment(admin, { patient, doctor });
    await request(`/doctor/complete/${appointment.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [disease.id] } });
    const paid = await request(`/patient/appointment/${appointment.id}/pay`, { method: 'POST', token: patient.accessToken, body: { method: 'qr' } });
    assert.equal(paid.status, 201, JSON.stringify(paid.body));
    return paid.body;
  }

  it('rejects a wrong key', async () => {
    const response = await request('/bank/api/status?code=TT0001', { headers: { authorization: 'Bearer wrong' } });
    assert.equal(response.status, 401);
  });

  it('previews a pending VietQR and rejects a tampered one', async () => {
    const bill = await qrBill();
    const preview = await bank('preview', { method: 'POST', body: { payload: bill.qr.payload } });
    assert.equal(preview.status, 200, JSON.stringify(preview.body));
    assert.equal(preview.body.content, bill.qr.content);
    assert.equal(preview.body.amount, bill.qr.amount);
    const tampered = bill.qr.payload.replace(/6304[0-9A-F]{4}$/, '63040000');
    assert.equal((await bank('preview', { method: 'POST', body: { payload: tampered } })).status, 400);
  });

  it('refuses to simulate a payment without sandbox credentials', async () => {
    const bill = await qrBill();
    assert.equal((await bank('pay', { method: 'POST', body: { payload: bill.qr.payload } })).status, 503);
  });

  it('reports the status flip once SePay confirms the transfer', async () => {
    const bill = await qrBill();
    assert.deepEqual((await bank(`status?code=${bill.qr.content}`)).body, { paid: false });
    await request('/payments/sepay-webhook', {
      method: 'POST', headers: { authorization: `Apikey ${sepayKey}` },
      body: { id: randomInt(1, 1_000_000_000), content: bill.qr.content, transferAmount: bill.qr.amount, transferType: 'in' },
    });
    assert.deepEqual((await bank(`status?code=${bill.qr.content}`)).body, { paid: true });
    assert.equal((await bank('status?code=DACN1')).status, 400);
  });
});
