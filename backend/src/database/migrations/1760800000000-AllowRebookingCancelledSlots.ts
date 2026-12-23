import { MigrationInterface, QueryRunner } from 'typeorm';

/** A cancelled appointment must not keep its slot: uniqueness only applies to live appointments. */
export class AllowRebookingCancelledSlots1760800000000 implements MigrationInterface {
  name = 'AllowRebookingCancelledSlots1760800000000';
  async up(query: QueryRunner): Promise<void> {
    await query.query('ALTER TABLE "appointment" DROP CONSTRAINT "appointment_doctorId_apTime_key"');
    await query.query('CREATE UNIQUE INDEX "appointment_doctor_slot_active" ON "appointment" ("doctorId", "apTime") WHERE "cancelReason" IS NULL');
  }
  async down(query: QueryRunner): Promise<void> {
    // Fails if a slot was re-booked after a cancellation; resolve those rows before rolling back.
    await query.query('DROP INDEX "appointment_doctor_slot_active"');
    await query.query('ALTER TABLE "appointment" ADD CONSTRAINT "appointment_doctorId_apTime_key" UNIQUE ("doctorId", "apTime")');
  }
}
