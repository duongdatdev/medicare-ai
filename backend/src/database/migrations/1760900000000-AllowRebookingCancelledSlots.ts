import { MigrationInterface, QueryRunner } from 'typeorm';

/**
 * A cancelled appointment must not keep its slot: uniqueness only applies to live appointments.
 * Runs after AddPaymentCode (1760800000000). IF [NOT] EXISTS keeps it safe on a database that
 * already applied this change under its earlier timestamp.
 *
 * Rollback: the old (doctorId, apTime) constraint cannot hold once a cancelled slot is rebooked.
 * Before `migration:revert`, list the clashing groups:
 *   SELECT "doctorId", "apTime", array_agg("id" ORDER BY "id") AS ids
 *   FROM "appointment" GROUP BY "doctorId", "apTime" HAVING count(*) > 1;
 * Each group holds one live row and one or more cancelled ones. Either restore the database from
 * the backup taken before deploying, or keep history by moving every cancelled row off the slot
 * (e.g. UPDATE "appointment" SET "apTime" = "apTime" - interval '1 second' * "id"
 *  WHERE "id" = ANY(<cancelled ids>)) and note the change in "cancelReason". down() refuses
 * to run while any group remains.
 */
export class AllowRebookingCancelledSlots1760900000000 implements MigrationInterface {
  name = 'AllowRebookingCancelledSlots1760900000000';
  async up(query: QueryRunner): Promise<void> {
    await query.query('ALTER TABLE "appointment" DROP CONSTRAINT IF EXISTS "appointment_doctorId_apTime_key"');
    await query.query('CREATE UNIQUE INDEX IF NOT EXISTS "appointment_doctor_slot_active" ON "appointment" ("doctorId", "apTime") WHERE "cancelReason" IS NULL');
  }
  async down(query: QueryRunner): Promise<void> {
    const clashes = await query.query('SELECT 1 FROM "appointment" GROUP BY "doctorId", "apTime" HAVING count(*) > 1 LIMIT 1');
    if (clashes.length) throw new Error('Rebooked cancelled slots exist; reconcile them first (see the comment in this migration).');
    await query.query('DROP INDEX "appointment_doctor_slot_active"');
    await query.query('ALTER TABLE "appointment" ADD CONSTRAINT "appointment_doctorId_apTime_key" UNIQUE ("doctorId", "apTime")');
  }
}
