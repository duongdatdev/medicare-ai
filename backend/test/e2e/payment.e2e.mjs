// Requires the BE to run with SEPAY_API_KEY and a (fake) PAYMENT_BANK_BIN / PAYMENT_ACCOUNT_NO — see docs/testing/README.md.
import assert from 'node:assert/strict';
import { randomInt } from 'node:crypto';
import { after, before, describe, it } from 'node:test';
import { request } from './client.mjs';
import { assignPaymentCode, closeDb, insertBhytCard } from './db.mjs';
import { adminToken, confirmedAppointment, createDisease, createDoctor, createPatient } from './fixtures.mjs';

const sepayKey = process.env.SEPAY_API_KEY;
let sepayId = randomInt(1, 1_000_000_000);

describe('payments', () => {
  let admin, doctor, patient, disease;
  before(async () => {
    assert.ok(sepayKey, 'run with SEPAY_API_KEY set (same value as the BE)');
    admin = await adminToken();
    doctor = await createDoctor(admin);
    patient = await createPatient();
    disease = await createDisease(admin, { price: 150000, bhytCovered: false });
  });
  after(closeDb);

  async function billed(who = patient) {
    const { appointment } = await confirmedAppointment(admin, { patient: who, doctor });
    const done = await request(`/doctor/complete/${appointment.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [disease.id] } });
    assert.equal(done.status, 201, JSON.stringify(done.body));
    return done.body;
  }
  const pay = (id, method, who = patient) => request(`/patient/appointment/${id}/pay`, { method: 'POST', token: who.accessToken, body: { method } });
  const appointmentOf = async (id) => (await request(`/patient/appointment/${id}`, { token: patient.accessToken })).body;
  const notifications = async () => (await request('/admin/notifications', { token: admin })).body;

  it('refuses to pay before the visit is billed, or someone else\'s bill', async () => {
    const { appointment } = await confirmedAppointment(admin, { patient, doctor });
    assert.equal((await pay(appointment.id, 'cash')).status, 400);
    const bill = await billed();
    const stranger = await createPatient();
    assert.equal((await pay(bill.id, 'cash', stranger)).status, 403);
    assert.equal((await pay(bill.id, 'card')).status, 400, 'unknown method');
  });

  it('issues a VietQR for the payable amount and refuses a second payment', async () => {
    const bill = await billed();
    const response = await pay(bill.id, 'qr');
    assert.equal(response.status, 201, JSON.stringify(response.body));
    assert.equal(response.body.paymentStatus, 'pending');
    assert.equal(response.body.qr.amount, bill.payable);
    assert.match(response.body.qr.content, /^TT\d{4}$/);
    assert.ok(response.body.qr.payload.includes(`54${String(String(bill.payable).length).padStart(2, '0')}${bill.payable}`));
    assert.match(response.body.qr.payload, /6304[0-9A-F]{4}$/);
    assert.equal((await pay(bill.id, 'qr')).status, 400);
  });

  it('marks a fully covered visit as paid without a payment', async () => {
    const insured = await createPatient({ birthDate: '1975-01-01' });
    await insertBhytCard({ cccd: insured.cccd, birthDate: '1975-01-01', level: 1 });
    const covered = await createDisease(admin, { price: 80000, bhytCovered: true });
    const { appointment } = await confirmedAppointment(admin, { patient: insured, doctor });
    const done = await request(`/doctor/complete/${appointment.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [covered.id] } });
    assert.equal(done.body.payable, 0);
    assert.equal(done.body.paymentStatus, 'paid');
    assert.equal((await pay(appointment.id, 'cash', insured)).status, 400);
  });

  describe('SePay webhook', () => {
    it('rejects a wrong or missing API key', async () => {
      const body = { id: ++sepayId, content: 'TT0001', transferAmount: 1, transferType: 'in' };
      assert.equal((await request('/payments/sepay-webhook', { method: 'POST', body, headers: { authorization: 'Apikey wrong' } })).status, 401);
      assert.equal((await request('/payments/sepay-webhook', { method: 'POST', body })).status, 401);
    });

    it('ignores outgoing transfers', async () => {
      const bill = await billed();
      const code = (await pay(bill.id, 'qr')).body.qr.content;
      const response = await sepay({ id: ++sepayId, content: code, transferAmount: bill.payable, transferType: 'out' });
      assert.equal(response.status, 200);
      assert.equal((await appointmentOf(bill.id)).paymentStatus, 'pending');
    });

    it('keeps a bill pending and flags the transfer when the amount differs', async () => {
      const bill = await billed();
      const code = (await pay(bill.id, 'qr')).body.qr.content;
      const id = ++sepayId;
      assert.equal((await sepay({ id, content: code, transferAmount: bill.payable - 1000 })).status, 200);
      assert.equal((await appointmentOf(bill.id)).paymentStatus, 'pending');
      assert.ok((await notifications()).some((item) => item.title === 'Giao dịch cần kiểm tra' && item.body.includes(`SePay ${id}:`)));
    });

    it('marks the bill paid on a matching transfer, exactly once', async () => {
      const bill = await billed();
      const code = (await pay(bill.id, 'qr')).body.qr.content;
      const transfer = { id: ++sepayId, content: `${code} chuyen tien`, transferAmount: bill.payable };
      assert.equal((await sepay(transfer)).status, 200);
      assert.equal((await sepay(transfer)).status, 200, 'SePay retries must be accepted');
      const paid = await appointmentOf(bill.id);
      assert.equal(paid.paymentStatus, 'paid');
      assert.ok(paid.paidAt);
      const received = (await notifications()).filter((item) => item.title === 'Đã nhận thanh toán' && item.appointmentId === bill.id);
      assert.equal(received.length, 1, 'a retried webhook must not notify twice');
    });

    it('does not settle a cash payment from a bank transfer', async () => {
      const bill = await billed();
      await pay(bill.id, 'cash');
      const code = await assignPaymentCode(bill.id);
      await sepay({ id: ++sepayId, content: code, transferAmount: bill.payable });
      assert.equal((await appointmentOf(bill.id)).paymentStatus, 'pending');
    });
  });

  describe('admin', () => {
    it('confirms a pending cash payment once', async () => {
      const bill = await billed();
      await pay(bill.id, 'cash');
      const pending = await request('/admin/payments', { token: admin });
      assert.ok(pending.body.some((item) => item.id === bill.id));
      const confirmed = await request(`/admin/payments/${bill.id}/confirm`, { method: 'POST', token: admin });
      assert.equal(confirmed.status, 201);
      assert.deepEqual(confirmed.body, { id: bill.id, paymentStatus: 'paid' });
      assert.equal((await request(`/admin/payments/${bill.id}/confirm`, { method: 'POST', token: admin })).status, 400);
      const paid = await request('/admin/payments?status=paid', { token: admin });
      assert.ok(paid.body.some((item) => item.id === bill.id));
      assert.equal((await request('/admin/payments/999999/confirm', { method: 'POST', token: admin })).status, 404);
    });

    it('counts unread notifications and marks them all read', async () => {
      const bill = await billed();
      await pay(bill.id, 'qr');
      await sepay({ id: ++sepayId, content: 'unmatched transfer', transferAmount: 1234 });
      const before = await request('/admin/notifications/unread-count', { token: admin });
      assert.ok(before.body.count > 0);
      assert.equal((await request('/admin/notifications/read-all', { method: 'POST', token: admin })).status, 201);
      const afterRead = await request('/admin/notifications/unread-count', { token: admin });
      assert.equal(afterRead.body.count, 0);
    });
  });
});

function sepay(body) {
  return request('/payments/sepay-webhook', { method: 'POST', body: { transferType: 'in', ...body }, headers: { authorization: `Apikey ${sepayKey}` } });
}
