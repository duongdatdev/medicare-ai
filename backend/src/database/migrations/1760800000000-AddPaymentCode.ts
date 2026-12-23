import { MigrationInterface, QueryRunner } from 'typeorm';

export class AddPaymentCode1760800000000 implements MigrationInterface {
  async up(query: QueryRunner): Promise<void> {
    await query.query('ALTER TABLE "appointment" ADD COLUMN "paymentCode" varchar UNIQUE');
    // Keep QR codes already issued before the upgrade payable.
    await query.query(`
      UPDATE "appointment" SET "paymentCode" = 'DACN' || "id"
      WHERE "paymentStatus" = 'pending' AND "paymentMethod" = 'qr'
    `);
  }

  async down(query: QueryRunner): Promise<void> {
    await query.query('ALTER TABLE "appointment" DROP COLUMN "paymentCode"');
  }
}
