import assert from 'node:assert/strict';
import { before, describe, it } from 'node:test';
import { request } from './client.mjs';
import { adminToken, book, createDoctor, createPatient, openShift } from './fixtures.mjs';

describe('doctor request validation (BUG-02)', () => {
  let admin, doctor, patient;
  before(async () => {
    admin = await adminToken();
    doctor = await createDoctor(admin);
    patient = await createPatient();
  });

  it('rejects a shift registration without shiftId/date with 400', async () => {
    const response = await request('/doctor/register-shift', { method: 'POST', token: doctor.accessToken, body: {} });
    assert.equal(response.status, 400);
  });

  it('rejects a re-examination without patient, time and address with 400', async () => {
    const response = await request('/doctor/re-examination', { method: 'POST', token: doctor.accessToken, body: {} });
    assert.equal(response.status, 400);
  });

  it('rejects cancelling an appointment without a reason and leaves it pending', async () => {
    const { slots } = await openShift(doctor);
    const booked = await book(patient, doctor, slots[0]);
    const response = await request(`/doctor/cancel-appointment/${booked.body.id}`, { method: 'POST', token: doctor.accessToken, body: {} });
    assert.equal(response.status, 400);

    const detail = await request(`/doctor/appointment/${booked.body.id}`, { token: doctor.accessToken });
    assert.equal(detail.body.cancelReason, null);
    assert.equal(detail.body.confirmCondition, 1);
  });

  it('rejects rescheduling to an invalid time with 400', async () => {
    const response = await request('/doctor/reschedule-appointment/1', { method: 'PUT', token: doctor.accessToken, body: { apTime: 'not-a-date' } });
    assert.equal(response.status, 400);
  });
});
