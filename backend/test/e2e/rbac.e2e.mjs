// RBAC matrix: every route × {no token, patient, doctor, admin}.
// Denied roles must get 401 (no token) or 403. Allowed roles must get past the guards
// and be handled without a server error (bad ids and empty bodies should be 4xx, never 5xx).
import assert from 'node:assert/strict';
import { before, describe, it } from 'node:test';
import { request } from './client.mjs';
import { adminToken, createDoctor, createPatient } from './fixtures.mjs';

const ANY = ['patient', 'doctor', 'admin'];
const PUBLIC = 'public';
const missing = 999999;

// [method, path, allowed roles, body]
export const routes = [
  ['GET', '/', ANY],
  ['POST', '/auth/bhyt-lookup', PUBLIC, { cccd: '000000000000', birthDate: '1990-01-01' }],
  ['POST', '/auth/register', PUBLIC, {}],
  ['POST', '/auth/login', PUBLIC, {}], // malformed body: 400, not a credentials check
  ['POST', '/auth/register-doctor', ['admin'], {}],
  ['GET', '/diseases', ['admin', 'doctor']],
  ['POST', '/diseases', ['admin'], {}],
  ['PATCH', `/diseases/${missing}`, ['admin'], {}],
  ['GET', '/admin/doctor-salaries', ['admin']],
  ['GET', '/doctor/list', ANY],
  ['POST', '/doctor/register-admin', ['admin'], {}],
  ['GET', `/doctor/detail/${missing}`, ['admin']],
  ['PUT', `/doctor/update/${missing}`, ['admin'], {}],
  ['GET', `/doctor/availability?doctorId=${missing}&date=2030-01-01`, ANY],
  ['GET', '/doctor/shift-templates', ['doctor']],
  ['GET', '/doctor/my-shifts', ['doctor']],
  ['GET', '/doctor/shift-overview', ['doctor', 'admin']],
  ['POST', `/doctor/cancel-assignment/${missing}`, ['doctor']],
  ['DELETE', `/doctor/assignment/${missing}`, ['doctor']],
  ['POST', '/doctor/cancel-shift', ['doctor'], {}],
  ['DELETE', `/doctor/delete-shift/${missing}`, ['doctor']],
  ['POST', '/doctor/register-shift', ['doctor'], {}],
  ['GET', '/doctor/list-unAcpappointment', ['doctor']],
  ['GET', '/doctor/list-appointment', ['doctor']],
  ['GET', '/doctor/list-completed', ['doctor']],
  ['GET', `/doctor/appointment/${missing}`, ['doctor']],
  ['DELETE', `/doctor/appointment/${missing}`, ['doctor']],
  ['GET', `/doctor/report/${missing}`, ['doctor']],
  ['POST', `/doctor/confirm-appointment/${missing}`, ['doctor'], {}],
  ['POST', `/doctor/cancel-appointment/${missing}`, ['doctor'], {}],
  ['PUT', `/doctor/reschedule-appointment/${missing}`, ['doctor'], {}],
  ['POST', '/doctor/re-examination', ['doctor'], {}],
  ['POST', `/doctor/complete/${missing}`, ['doctor'], {}],
  ['GET', '/news', ANY],
  ['POST', '/news', ['admin'], {}],
  ['DELETE', `/news/${missing}`, ['admin']],
  ['GET', '/patient/me', ['patient']],
  ['PUT', '/patient/me', ['patient'], {}],
  ['POST', '/patient/create-appointment', ['patient'], {}],
  ['GET', '/patient/list-appointment', ['patient']],
  ['GET', `/patient/appointment/${missing}`, ['patient']],
  ['POST', `/patient/cancel-appointment/${missing}`, ['patient'], {}],
  ['PUT', `/patient/reschedule-appointment/${missing}`, ['patient'], {}],
  ['POST', `/patient/appointment/${missing}/pay`, ['patient'], {}],
  ['GET', '/admin/payments', ['admin']],
  ['POST', `/admin/payments/${missing}/confirm`, ['admin']],
  ['GET', '/admin/notifications', ['admin']],
  ['GET', '/admin/notifications/unread-count', ['admin']],
  ['POST', '/admin/notifications/read-all', ['admin']],
  ['POST', '/ai/diagnose-image', ANY, {}],
  ['POST', '/ai/chat', ANY, {}],
  ['POST', '/ai/report', ['patient'], {}],
  ['GET', `/ai/report/${missing}`, ['doctor']],
];

describe('RBAC matrix', () => {
  const tokens = {};
  before(async () => {
    tokens.admin = await adminToken();
    tokens.patient = (await createPatient()).accessToken;
    tokens.doctor = (await createDoctor(tokens.admin)).accessToken;
  });

  for (const [method, path, allowed, body] of routes) {
    describe(`${method} ${path}`, () => {
      it(allowed === PUBLIC ? 'is reachable without a token' : 'rejects a missing token with 401', async () => {
        const response = await request(path, { method, body });
        if (allowed === PUBLIC) {
          assert.notEqual(response.status, 401, JSON.stringify(response.body));
          assert.ok(response.status < 500, `${response.status}: ${JSON.stringify(response.body)}`);
        } else {
          assert.equal(response.status, 401);
        }
      });

      it('rejects an invalid token with 401', async () => {
        if (allowed === PUBLIC) return;
        const response = await request(path, { method, body, token: 'not-a-jwt' });
        assert.equal(response.status, 401);
      });

      for (const role of ANY) {
        const permitted = allowed === PUBLIC || allowed.includes(role);
        it(`${permitted ? 'lets' : 'forbids'} ${role}`, async () => {
          const response = await request(path, { method, body, token: tokens[role] });
          if (permitted) {
            assert.ok(![401, 403].includes(response.status), `${role} was blocked: ${response.status} ${JSON.stringify(response.body)}`);
            assert.ok(response.status < 500, `server error for ${role}: ${response.status} ${JSON.stringify(response.body)}`);
          } else {
            assert.equal(response.status, 403, `${role} got ${response.status}`);
          }
        });
      }
    });
  }
});

describe('SePay webhook', () => {
  it('is public but requires the SePay API key', async () => {
    const body = { id: 1, content: 'rbac probe', transferAmount: 1, transferType: 'in' };
    const response = await request('/payments/sepay-webhook', { method: 'POST', body });
    assert.equal(response.status, 401);
  });
});
