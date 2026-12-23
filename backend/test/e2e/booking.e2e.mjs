import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { before, describe, it } from 'node:test';
import { request } from './client.mjs';
import { adminToken, book, createDoctor, createPatient, openShift } from './fixtures.mjs';

describe('booking', () => {
  let admin, doctor, alice, bob, shift;
  before(async () => {
    admin = await adminToken();
    doctor = await createDoctor(admin);
    alice = await createPatient();
    bob = await createPatient();
    shift = await openShift(doctor);
  });

  it('lists doctors and their open 30-minute slots inside the shift', async () => {
    const doctors = await request('/doctor/list', { token: alice.accessToken });
    assert.ok(doctors.body.some((item) => item.id === doctor.doctorId));
    // Morning shift 07:00–11:00 (UTC+7) → 8 slots of 30 minutes.
    assert.equal(shift.slots.length, 8);
    assert.equal(shift.slots[0], new Date(`${shift.date}T07:00:00+07:00`).toISOString());
  });

  it('books a slot, removes it from availability and shows it to the patient', async () => {
    const booked = await book(alice, doctor, shift.slots[1]);
    assert.equal(booked.status, 201, JSON.stringify(booked.body));
    assert.equal(booked.body.confirmCondition, 1, 'new appointments wait for the doctor');

    const slots = await request(`/doctor/availability?doctorId=${doctor.doctorId}&date=${shift.date}`, { token: alice.accessToken });
    assert.ok(!slots.body.includes(shift.slots[1]));

    const list = await request('/patient/list-appointment', { token: alice.accessToken });
    assert.ok(list.body.some((item) => item.id === booked.body.id));
    const detail = await request(`/patient/appointment/${booked.body.id}`, { token: alice.accessToken });
    assert.equal(detail.status, 200);
  });

  it('rejects a second booking of the same slot with 409', async () => {
    await book(alice, doctor, shift.slots[2]);
    const second = await book(bob, doctor, shift.slots[2]);
    assert.equal(second.status, 409);
  });

  it('rejects a time outside the doctor\'s shifts', async () => {
    const midnight = new Date(`${shift.date}T00:00:00+07:00`).toISOString();
    const response = await book(alice, doctor, midnight);
    assert.equal(response.status, 409, `booked at midnight: ${response.status} ${JSON.stringify(response.body)}`);
  });

  it('rejects a time in the past', async () => {
    const response = await book(alice, doctor, new Date(Date.now() - 86400000).toISOString());
    assert.ok([400, 409].includes(response.status), `booked in the past: ${response.status}`);
  });

  it('rejects an unknown doctor with 404', async () => {
    const response = await request('/patient/create-appointment', {
      method: 'POST', token: alice.accessToken, body: { apTime: shift.slots[3], address: 'E2E', doctorId: 999999 },
    });
    assert.equal(response.status, 404);
  });

  it('lets a cancelled slot be booked again', async () => {
    const first = await book(alice, doctor, shift.slots[4]);
    const cancelled = await request(`/patient/cancel-appointment/${first.body.id}`, { method: 'POST', token: alice.accessToken, body: { reason: 'Busy' } });
    assert.equal(cancelled.status, 201);
    assert.equal(cancelled.body.canceledBy, 'patient');

    const slots = await request(`/doctor/availability?doctorId=${doctor.doctorId}&date=${shift.date}`, { token: bob.accessToken });
    assert.ok(slots.body.includes(shift.slots[4]), 'a cancelled slot is advertised as free');
    const again = await book(bob, doctor, shift.slots[4]);
    assert.equal(again.status, 201, `advertised slot could not be booked: ${again.status} ${JSON.stringify(again.body)}`);
  });

  it('requires a reason to cancel', async () => {
    const booked = await book(alice, doctor, shift.slots[5]);
    const response = await request(`/patient/cancel-appointment/${booked.body.id}`, { method: 'POST', token: alice.accessToken, body: {} });
    assert.equal(response.status, 400);
  });

  it('reschedules once to a free slot, then refuses a second change', async () => {
    const booked = await book(alice, doctor, shift.slots[6]);
    const moved = await request(`/patient/reschedule-appointment/${booked.body.id}`, { method: 'PUT', token: alice.accessToken, body: { apTime: shift.slots[7] } });
    assert.equal(moved.status, 200, JSON.stringify(moved.body));
    assert.equal(moved.body.rescheduled, true);
    const again = await request(`/patient/reschedule-appointment/${booked.body.id}`, { method: 'PUT', token: alice.accessToken, body: { apTime: shift.slots[6] } });
    assert.equal(again.status, 409);
  });

  it('refuses to reschedule into an occupied slot', async () => {
    const other = await openShift(doctor);
    await book(bob, doctor, other.slots[0]);
    const mine = await book(alice, doctor, other.slots[1]);
    const response = await request(`/patient/reschedule-appointment/${mine.body.id}`, { method: 'PUT', token: alice.accessToken, body: { apTime: other.slots[0] } });
    assert.equal(response.status, 409);
  });

  it('lets only one of a reschedule and a booking racing for a slot win, leaving the loser unchanged', async () => {
    const race = await openShift(doctor);
    const mine = await book(alice, doctor, race.slots[0]);
    const [moved, taken] = await Promise.all([
      request(`/patient/reschedule-appointment/${mine.body.id}`, { method: 'PUT', token: alice.accessToken, body: { apTime: race.slots[1] } }),
      book(bob, doctor, race.slots[1]),
    ]);
    assert.deepEqual([moved.status, taken.status].sort((a, b) => a - b), moved.status === 200 ? [200, 409] : [201, 409], `${moved.status} ${taken.status}`);
    if (moved.status === 409) {
      const detail = (await request(`/patient/appointment/${mine.body.id}`, { token: alice.accessToken })).body;
      assert.equal(detail.rescheduled, false);
      assert.equal(new Date(detail.apTime).toISOString(), race.slots[0]);
    }
  });

  it('replays simultaneous offline requests once, scoped to the signed-in patient', async () => {
    const offline = await openShift(doctor);
    const clientRequestId = randomUUID();
    const payload = { apTime: offline.slots[0], address: 'E2E clinic', doctorId: doctor.doctorId, note: 'offline', clientRequestId };
    const send = (patient, body = payload) => request('/patient/create-appointment', {
      method: 'POST', token: patient.accessToken, body,
    });
    const responses = await Promise.all(Array.from({ length: 4 }, () => send(alice)));
    for (const response of responses) {
      assert.equal(response.status, 201, JSON.stringify(response.body));
      assert.equal(response.body.id, responses[0].body.id);
      assert.equal(response.body.clientRequestId, clientRequestId);
      assert.ok(!('clientRequestHash' in response.body), 'internal fingerprint must not be returned');
    }
    const id = responses[0].body.id;
    const mismatched = await send(alice, { ...payload, apTime: offline.slots[1] });
    assert.equal(mismatched.status, 409);
    const otherPatient = await send(bob, { ...payload, apTime: offline.slots[1] });
    assert.equal(otherPatient.status, 201);
    assert.notEqual(otherPatient.body.id, id);
    const cancelled = await request(`/patient/cancel-appointment/${id}`, { method: 'POST', token: alice.accessToken, body: { reason: 'E2E cancel' } });
    assert.equal(cancelled.status, 201);
    const replay = await send(alice);
    assert.equal(replay.status, 201);
    assert.equal(replay.body.id, id);
    assert.equal(replay.body.cancelReason, 'E2E cancel');
    const list = await request('/patient/list-appointment', { token: alice.accessToken });
    assert.equal(list.body.filter((item) => item.clientRequestId === clientRequestId).length, 1);
    assert.ok(list.body.every((item) => !('clientRequestHash' in item)));
    assert.equal((await send(alice, { ...payload, clientRequestId: 'invalid' })).status, 400);
  });

  it('lets only one simultaneous offline booking win an occupied slot', async () => {
    const offline = await openShift(doctor);
    const send = (patient) => request('/patient/create-appointment', {
      method: 'POST', token: patient.accessToken,
      body: { apTime: offline.slots[0], address: 'E2E clinic', doctorId: doctor.doctorId, clientRequestId: randomUUID() },
    });
    const results = await Promise.all([send(alice), send(bob)]);
    assert.deepEqual(results.map((r) => r.status).sort(), [201, 409], JSON.stringify(results));
  });

  it('keeps patients out of each other\'s appointments', async () => {
    const other = await openShift(doctor);
    const alices = await book(alice, doctor, other.slots[2]);
    const asBob = { token: bob.accessToken };
    assert.equal((await request(`/patient/appointment/${alices.body.id}`, asBob)).status, 403);
    assert.equal((await request(`/patient/cancel-appointment/${alices.body.id}`, { ...asBob, method: 'POST', body: { reason: 'x' } })).status, 403);
    assert.equal((await request(`/patient/reschedule-appointment/${alices.body.id}`, { ...asBob, method: 'PUT', body: { apTime: other.slots[3] } })).status, 403);
    const bobsList = await request('/patient/list-appointment', asBob);
    assert.ok(!bobsList.body.some((item) => item.id === alices.body.id));
  });
});
