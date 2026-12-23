// Direct DB access for data the API cannot create (e.g. the BHYT registry). Test databases only.
import pg from 'pg';
import { unique } from './client.mjs';

const database = process.env.E2E_DB_NAME ?? 'dacn_test';
if (!database.endsWith('_test')) throw new Error(`Refusing to write to non-test database "${database}"`);

let client;
async function db() {
  if (!client) {
    client = new pg.Client({
      host: process.env.DB_HOST ?? 'localhost',
      port: Number(process.env.DB_PORT ?? 5432),
      user: process.env.DB_USER,
      password: process.env.DB_PASSWORD,
      database,
    });
    await client.connect();
  }
  return client;
}

export async function closeDb() {
  await client?.end();
  client = undefined;
}

/** Card level is the third character: 1/2/5 → 100%, 3 → 95%, 4 → 80%. */
export async function insertBhytCard({ cccd, birthDate, level = 4, validFrom = '2020-01-01', validTo = '2099-12-31' }) {
  const cardNumber = `DN${level}${unique().slice(-12).padStart(12, '0')}`;
  await (await db()).query(
    'INSERT INTO "bhyt_registry" ("cccd", "cardNumber", "fullName", "birthDate", "validFrom", "validTo") VALUES ($1, $2, $3, $4, $5, $6)',
    [cccd, cardNumber, 'E2E Card Holder', birthDate, validFrom, validTo],
  );
  return cardNumber;
}

/** Gives a bill a free TT code without issuing a QR, so a cash bill can be targeted by a transfer. */
export async function assignPaymentCode(appointmentId) {
  const { rows } = await (await db()).query(
    `UPDATE "appointment" SET "paymentCode" = (
       SELECT code FROM (SELECT 'TT' || lpad(n::text, 4, '0') AS code FROM generate_series(0, 9999) AS n) AS candidates
       WHERE NOT EXISTS (SELECT 1 FROM "appointment" WHERE "paymentCode" = candidates.code) LIMIT 1
     ) WHERE "id" = $1 RETURNING "paymentCode"`,
    [appointmentId],
  );
  return rows[0].paymentCode;
}
