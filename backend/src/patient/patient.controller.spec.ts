import { describe, expect, it, vi } from 'vitest';
import { PatientController } from './patient.controller.js';
import { buildVietQr } from '../billing/vietqr.util.js';

describe('Patient invoice detail', () => {
  const config = { get: (key: string) => key === 'PAYMENT_BANK_BIN' ? '970422' : '123456789' };
  const pending = { paymentStatus: 'pending', paymentMethod: 'qr', paymentCode: 'TT0042', payable: 50000 };

  it.each(['TT0042', 'DACN12'])('restores the saved %s reference on repeat reads', async (content) => {
    const patients = { getAppointment: vi.fn().mockResolvedValue({ ...pending, paymentCode: content }) };
    const controller = new PatientController(patients as never, config as never);
    const result = await controller.detail({ patientId: 7 }, 12);
    expect(patients.getAppointment).toHaveBeenCalledWith(7, 12);
    expect(result).toMatchObject({ qr: { content, amount: 50000, payload: buildVietQr({
      bin: '970422', accountNo: '123456789', amount: 50000, content,
    }) } });
    expect(await controller.detail({ patientId: 7 }, 12)).toEqual(result);
  });

  it.each([{ paymentMethod: 'cash' }, { paymentStatus: 'paid' }, { cancelReason: 'cancelled' },
    { paymentStatus: 'unpaid' }, { paymentCode: null }, { payable: 0 }])('omits the QR for %o', async (changes) => {
    const patients = { getAppointment: vi.fn().mockResolvedValue({ ...pending, ...changes }) };
    const controller = new PatientController(patients as never, config as never);
    expect(await controller.detail({ patientId: 7 }, 12)).not.toHaveProperty('qr');
  });
});
