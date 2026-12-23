import { MigrationInterface, QueryRunner } from 'typeorm';

export class AddAppointmentClientRequest1761000000000 implements MigrationInterface {
  name = 'AddAppointmentClientRequest1761000000000';
  async up(query: QueryRunner): Promise<void> {
    await query.query('ALTER TABLE "appointment" ADD COLUMN "clientRequestId" uuid, ADD COLUMN "clientRequestHash" varchar(64)');
    await query.query('CREATE UNIQUE INDEX "appointment_patient_request_unique" ON "appointment" ("patientId", "clientRequestId") WHERE "clientRequestId" IS NOT NULL');
  }
  async down(query: QueryRunner): Promise<void> {
    await query.query('DROP INDEX "appointment_patient_request_unique"');
    await query.query('ALTER TABLE "appointment" DROP COLUMN "clientRequestId", DROP COLUMN "clientRequestHash"');
  }
}
