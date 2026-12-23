import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { request } from './client.mjs';
import { closeDb, insertBhytCard } from './db.mjs';
import { adminToken, book, confirmedAppointment, createDisease, createDoctor, createPatient, futureDate, openShift } from './fixtures.mjs';

const examFee = Number(process.env.EXAM_FEE ?? 50000);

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

describe('doctor shifts', () => {
  let admin, doctor, other;
  before(async () => {
    admin = await adminToken();
    doctor = await createDoctor(admin);
    other = await createDoctor(admin);
  });

  it('registers a future shift once and lists it', async () => {
    const { date, assignment, shiftId } = await openShift(doctor);
    assert.equal(assignment.status, 'ACTIVE');
    const duplicate = await request('/doctor/register-shift', { method: 'POST', token: doctor.accessToken, body: { shiftId, date } });
    assert.equal(duplicate.status, 409);
    const mine = await request('/doctor/my-shifts', { token: doctor.accessToken });
    assert.ok(mine.body.some((item) => item.id === assignment.id));
    const overview = await request('/doctor/shift-overview', { token: admin });
    assert.ok(overview.body.some((item) => item.id === assignment.id));
  });

  it('rejects a shift in the past and an unknown shift template', async () => {
    const { shiftId } = await openShift(doctor);
    const past = await request('/doctor/register-shift', { method: 'POST', token: doctor.accessToken, body: { shiftId, date: '2020-01-01' } });
    assert.equal(past.status, 400);
    const unknown = await request('/doctor/register-shift', { method: 'POST', token: doctor.accessToken, body: { shiftId: 999999, date: '2099-01-01' } });
    assert.equal(unknown.status, 404);
  });

  it('cancels its own shift, which closes the slots, but not another doctor\'s', async () => {
    const { date, assignment } = await openShift(doctor);
    const foreign = await request(`/doctor/cancel-assignment/${assignment.id}`, { method: 'POST', token: other.accessToken });
    assert.equal(foreign.status, 403);
    const cancelled = await request(`/doctor/cancel-assignment/${assignment.id}`, { method: 'POST', token: doctor.accessToken });
    assert.equal(cancelled.status, 201);
    assert.equal(cancelled.body.status, 'CANCELED');
    const again = await request(`/doctor/cancel-assignment/${assignment.id}`, { method: 'POST', token: doctor.accessToken });
    assert.equal(again.status, 409);
    const slots = await request(`/doctor/availability?doctorId=${doctor.doctorId}&date=${date}`, { token: doctor.accessToken });
    assert.deepEqual(slots.body, []);
  });

  it('deletes its own assignment but not another doctor\'s', async () => {
    const { assignment } = await openShift(doctor);
    assert.equal((await request(`/doctor/assignment/${assignment.id}`, { method: 'DELETE', token: other.accessToken })).status, 403);
    assert.equal((await request(`/doctor/assignment/${assignment.id}`, { method: 'DELETE', token: doctor.accessToken })).status, 200);
    const mine = await request('/doctor/my-shifts', { token: doctor.accessToken });
    assert.ok(!mine.body.some((item) => item.id === assignment.id));
  });

  it('cannot wipe every date of a shift template through the legacy routes (BUG-12)', async () => {
    const first = await openShift(doctor);
    const second = await openShift(doctor);
    const remove = await request(`/doctor/delete-shift/${first.shiftId}`, { method: 'DELETE', token: doctor.accessToken });
    const cancel = await request('/doctor/cancel-shift', { method: 'POST', token: doctor.accessToken, body: { shiftId: first.shiftId } });
    assert.deepEqual([remove.status, cancel.status], [404, 404]);
    const mine = await request('/doctor/my-shifts', { token: doctor.accessToken });
    for (const { assignment } of [first, second]) {
      assert.equal(mine.body.find((item) => item.id === assignment.id)?.status, 'ACTIVE');
    }
  });

  it('caps a shift at four doctors', async () => {
    const date = futureDate();
    const doctors = [doctor, other, await createDoctor(admin), await createDoctor(admin)];
    for (const item of doctors) await openShift(item, date);
    const fifth = await createDoctor(admin);
    const templates = await request('/doctor/shift-templates', { token: fifth.accessToken });
    const morning = templates.body.find((shift) => shift.type === 'morning');
    const response = await request('/doctor/register-shift', { method: 'POST', token: fifth.accessToken, body: { shiftId: morning.id, date } });
    assert.equal(response.status, 409);
  });
});

describe('doctor appointment workflow', () => {
  let admin, doctor, other, patient, insured, disease, uncovered;
  before(async () => {
    admin = await adminToken();
    doctor = await createDoctor(admin);
    other = await createDoctor(admin);
    patient = await createPatient();
    insured = await createPatient({ birthDate: '1980-02-03' });
    await insertBhytCard({ cccd: insured.cccd, birthDate: '1980-02-03', level: 4 });
    disease = await createDisease(admin, { price: 200000, bhytCovered: true });
    uncovered = await createDisease(admin, { price: 100000, bhytCovered: false });
  });
  after(closeDb);

  it('moves an appointment from pending to confirmed', async () => {
    const { slots } = await openShift(doctor);
    const booked = await book(patient, doctor, slots[0]);
    const pending = await request('/doctor/list-unAcpappointment', { token: doctor.accessToken });
    assert.ok(pending.body.some((item) => item.id === booked.body.id));

    const confirmed = await request(`/doctor/confirm-appointment/${booked.body.id}`, { method: 'POST', token: doctor.accessToken, body: { note: 'Bring old results' } });
    assert.equal(confirmed.status, 201);
    assert.equal(confirmed.body.confirmCondition, 0);
    assert.equal(confirmed.body.doctorNote, 'Bring old results');
    const twice = await request(`/doctor/confirm-appointment/${booked.body.id}`, { method: 'POST', token: doctor.accessToken, body: {} });
    assert.equal(twice.status, 409);
    const list = await request('/doctor/list-appointment', { token: doctor.accessToken });
    assert.ok(list.body.some((item) => item.id === booked.body.id));
  });

  it('keeps other doctors away from the appointment', async () => {
    const { appointment } = await confirmedAppointment(admin, { patient, doctor });
    const asOther = { token: other.accessToken };
    assert.equal((await request(`/doctor/appointment/${appointment.id}`, asOther)).status, 403);
    assert.equal((await request(`/doctor/confirm-appointment/${appointment.id}`, { ...asOther, method: 'POST', body: {} })).status, 403);
    assert.equal((await request(`/doctor/cancel-appointment/${appointment.id}`, { ...asOther, method: 'POST', body: { reason: 'x' } })).status, 403);
    assert.equal((await request(`/doctor/complete/${appointment.id}`, { ...asOther, method: 'POST', body: { diseaseIds: [disease.id] } })).status, 403);
    assert.equal((await request(`/doctor/appointment/${appointment.id}`, { ...asOther, method: 'DELETE' })).status, 403);
  });

  it('cancels with a reason', async () => {
    const { slots } = await openShift(doctor);
    const booked = await book(patient, doctor, slots[0]);
    const response = await request(`/doctor/cancel-appointment/${booked.body.id}`, { method: 'POST', token: doctor.accessToken, body: { reason: 'Doctor unavailable' } });
    assert.equal(response.status, 201);
    assert.equal(response.body.canceledBy, 'doctor');
    const completeCancelled = await request(`/doctor/complete/${booked.body.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [disease.id] } });
    assert.equal(completeCancelled.status, 409);
  });

  it('reschedules a confirmed appointment once', async () => {
    const { appointment } = await confirmedAppointment(admin, { patient, doctor });
    const { slots } = await openShift(doctor);
    const moved = await request(`/doctor/reschedule-appointment/${appointment.id}`, { method: 'PUT', token: doctor.accessToken, body: { apTime: slots[1] } });
    assert.equal(moved.status, 200, JSON.stringify(moved.body));
    assert.equal(moved.body.rescheduled, true);
    const again = await request(`/doctor/reschedule-appointment/${appointment.id}`, { method: 'PUT', token: doctor.accessToken, body: { apTime: slots[2] } });
    assert.equal(again.status, 409);
  });

  it('refuses to complete an appointment that is not confirmed', async () => {
    const { slots } = await openShift(doctor);
    const booked = await book(patient, doctor, slots[0]);
    const response = await request(`/doctor/complete/${booked.body.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [disease.id] } });
    assert.equal(response.status, 409);
  });

  it('rejects unknown, duplicate or inactive diagnoses', async () => {
    const { appointment } = await confirmedAppointment(admin, { patient, doctor });
    const complete = (diseaseIds) => request(`/doctor/complete/${appointment.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds } });
    assert.equal((await complete([999999])).status, 400);
    assert.equal((await complete([disease.id, disease.id])).status, 400);
    assert.equal((await complete([])).status, 400);
    const inactive = await createDisease(admin);
    await request(`/diseases/${inactive.id}`, { method: 'PATCH', token: admin, body: { active: false } });
    assert.equal((await complete([inactive.id])).status, 400);
  });

  it('bills an uninsured patient the full price', async () => {
    const { appointment } = await confirmedAppointment(admin, { patient, doctor });
    const response = await request(`/doctor/complete/${appointment.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [disease.id, uncovered.id] } });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    assert.equal(response.body.confirmCondition, 2);
    assert.equal(response.body.total, examFee + 300000);
    assert.equal(response.body.insuranceCovered, 0);
    assert.equal(response.body.payable, examFee + 300000);
    const completed = await request('/doctor/list-completed', { token: doctor.accessToken });
    assert.ok(completed.body.some((item) => item.id === appointment.id));
    const twice = await request(`/doctor/complete/${appointment.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [disease.id] } });
    assert.equal(twice.status, 409);
  });

  it('applies the 80% BHYT rate to the exam fee and covered diseases only', async () => {
    const { appointment } = await confirmedAppointment(admin, { patient: insured, doctor });
    const response = await request(`/doctor/complete/${appointment.id}`, { method: 'POST', token: doctor.accessToken, body: { diseaseIds: [disease.id, uncovered.id] } });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    const covered = Math.round((examFee + 200000) * 0.8);
    assert.equal(response.body.insuranceRate, 0.8);
    assert.equal(response.body.insuranceCovered, covered);
    assert.equal(response.body.payable, examFee + 300000 - covered);
    const asPatient = await request(`/patient/appointment/${appointment.id}`, { token: insured.accessToken });
    assert.equal(asPatient.body.items.length, 2);
    assert.equal(asPatient.body.payable, examFee + 300000 - covered);
  });

  it('books a confirmed re-examination in a free slot', async () => {
    const { slots } = await openShift(doctor);
    const response = await request('/doctor/re-examination', {
      method: 'POST', token: doctor.accessToken, body: { patientId: patient.patientId, apTime: slots[3], address: 'E2E clinic' },
    });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    assert.equal(response.body.confirmCondition, 0);
    const list = await request('/patient/list-appointment', { token: patient.accessToken });
    assert.ok(list.body.some((item) => item.id === response.body.id));
  });

  it('refuses a re-examination in an occupied slot with 409', async () => {
    const { slots } = await openShift(doctor);
    await book(patient, doctor, slots[4]);
    const response = await request('/doctor/re-examination', {
      method: 'POST', token: doctor.accessToken, body: { patientId: patient.patientId, apTime: slots[4], address: 'E2E clinic' },
    });
    assert.equal(response.status, 409, `${response.status} ${JSON.stringify(response.body)}`);
  });

  it('lets only one of two concurrent re-examinations take a slot', async () => {
    const { slots } = await openShift(doctor);
    const body = { patientId: patient.patientId, apTime: slots[5], address: 'E2E clinic' };
    const responses = await Promise.all([1, 2].map(() => request('/doctor/re-examination', { method: 'POST', token: doctor.accessToken, body })));
    assert.deepEqual(responses.map((item) => item.status).sort((a, b) => a - b), [201, 409], JSON.stringify(responses.map((item) => item.body)));
  });

  it('answers 409 and keeps the appointment when a booking wins the doctor\'s reschedule target', async () => {
    const { appointment } = await confirmedAppointment(admin, { patient, doctor });
    const { slots } = await openShift(doctor);
    const [moved, taken] = await Promise.all([
      request(`/doctor/reschedule-appointment/${appointment.id}`, { method: 'PUT', token: doctor.accessToken, body: { apTime: slots[6] } }),
      book(insured, doctor, slots[6]),
    ]);
    assert.deepEqual([moved.status, taken.status].sort((a, b) => a - b), moved.status === 200 ? [200, 409] : [201, 409], `${moved.status} ${taken.status}`);
    if (moved.status === 409) {
      const detail = (await request(`/doctor/appointment/${appointment.id}`, { token: doctor.accessToken })).body;
      assert.equal(detail.rescheduled, false);
      assert.equal(new Date(detail.apTime).toISOString(), new Date(appointment.apTime).toISOString());
    }
  });

  it('refuses a re-examination outside the doctor\'s shifts with 409', async () => {
    const { date } = await openShift(doctor);
    const response = await request('/doctor/re-examination', {
      method: 'POST', token: doctor.accessToken,
      body: { patientId: patient.patientId, apTime: new Date(`${date}T23:00:00+07:00`).toISOString(), address: 'E2E clinic' },
    });
    assert.equal(response.status, 409, `${response.status} ${JSON.stringify(response.body)}`);
  });

  it('refuses a re-examination for an unknown patient with 404', async () => {
    const { slots } = await openShift(doctor);
    const response = await request('/doctor/re-examination', {
      method: 'POST', token: doctor.accessToken, body: { patientId: 999999, apTime: slots[5], address: 'E2E clinic' },
    });
    assert.equal(response.status, 404);
  });

  it('deletes its own appointment', async () => {
    const { slots } = await openShift(doctor);
    const booked = await book(patient, doctor, slots[6]);
    assert.equal((await request(`/doctor/appointment/${booked.body.id}`, { method: 'DELETE', token: doctor.accessToken })).status, 200);
    assert.equal((await request(`/doctor/appointment/${booked.body.id}`, { token: doctor.accessToken })).status, 404);
  });
});
