// Test data builders. Everything uses *@example.test accounts on the dacn_test database.
import assert from 'node:assert/strict';
import { randomInt } from 'node:crypto';
import { adminToken, request, unique, uniqueCccd } from './client.mjs';

export { adminToken };

async function login(email, password) {
  const response = await request('/auth/login', { method: 'POST', body: { email, password } });
  assert.equal(response.status, 201, `login ${email}: ${JSON.stringify(response.body)}`);
  return response.body;
}

export async function createPatient(overrides = {}) {
  const email = `patient-${unique()}@example.test`;
  const password = 'e2e-test-password';
  const body = {
    email, password, name: 'E2E Patient', gender: 'other', age: 30, birthDate: '1996-04-05',
    phone: '0900000000', address: 'E2E test only', cccd: uniqueCccd(), ...overrides,
  };
  const response = await request('/auth/register', { method: 'POST', body });
  assert.equal(response.status, 201, `register patient: ${JSON.stringify(response.body)}`);
  return { ...(await login(email, password)), email, password, cccd: body.cccd, birthDate: body.birthDate };
}

export async function createDoctor(admin) {
  const email = `doctor-${unique()}@example.test`;
  const password = 'e2e-test-password';
  const response = await request('/doctor/register-admin', {
    method: 'POST', token: admin,
    body: { email, password, name: `E2E Doctor ${unique()}`, age: 40, dateOfBirth: '1986-01-01', gender: 'male', phone: '0900000001', address: 'E2E test only' },
  });
  assert.equal(response.status, 201, `register doctor: ${JSON.stringify(response.body)}`);
  return { ...(await login(email, password)), email, password };
}

// Each test file runs in its own process, so start every process at a random day in a wide range
// and count up from there: dates stay distinct within a run and practically never collide across runs.
let day = 30 + randomInt(20000); // ≤ ~55 years ahead, inside the 2099 validity of test BHYT cards
/** A distinct future date (YYYY-MM-DD, Asia/Ho_Chi_Minh) per call. */
export function futureDate() {
  day += 1;
  return new Date(Date.now() + day * 86400000).toLocaleDateString('en-CA', { timeZone: 'Asia/Ho_Chi_Minh' });
}

/** Registers a morning shift (07:00–11:00) and returns its date plus the open 30-minute slots. */
export async function openShift(doctor, date = futureDate()) {
  const templates = await request('/doctor/shift-templates', { token: doctor.accessToken });
  const morning = templates.body.find((shift) => shift.type === 'morning');
  const shift = await request('/doctor/register-shift', { method: 'POST', token: doctor.accessToken, body: { shiftId: morning.id, date } });
  assert.equal(shift.status, 201, `register shift: ${JSON.stringify(shift.body)}`);
  const slots = await request(`/doctor/availability?doctorId=${doctor.doctorId}&date=${date}`, { token: doctor.accessToken });
  assert.ok(slots.body.length > 0, 'a fresh morning shift should have open slots');
  return { date, assignment: shift.body, shiftId: morning.id, slots: slots.body };
}

export async function book(patient, doctor, apTime) {
  return request('/patient/create-appointment', {
    method: 'POST', token: patient.accessToken,
    body: { apTime, address: 'E2E clinic', doctorId: doctor.doctorId, note: 'e2e' },
  });
}

export async function createDisease(admin, overrides = {}) {
  const response = await request('/diseases', {
    method: 'POST', token: admin, body: { name: `E2E disease ${unique()}`, price: 120000, bhytCovered: true, ...overrides },
  });
  assert.equal(response.status, 201, `create disease: ${JSON.stringify(response.body)}`);
  return response.body;
}

/** Patient books, doctor confirms: returns the confirmed appointment ready to complete. */
export async function confirmedAppointment(admin, { patient, doctor } = {}) {
  patient ??= await createPatient();
  doctor ??= await createDoctor(admin);
  const { slots } = await openShift(doctor);
  const booked = await book(patient, doctor, slots[0]);
  assert.equal(booked.status, 201, `book: ${JSON.stringify(booked.body)}`);
  const confirmed = await request(`/doctor/confirm-appointment/${booked.body.id}`, { method: 'POST', token: doctor.accessToken, body: {} });
  assert.equal(confirmed.status, 201, `confirm: ${JSON.stringify(confirmed.body)}`);
  return { patient, doctor, appointment: confirmed.body };
}
