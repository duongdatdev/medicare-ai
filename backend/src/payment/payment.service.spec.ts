import { describe, expect, it, vi } from 'vitest';
import { ServiceUnavailableException, UnauthorizedException } from '@nestjs/common';
import { PaymentService } from './payment.service.js';

describe('PaymentService SePay webhook', () => {
  it('ignores retries with the same SePay transaction ID', async () => {
    const manager = { query: vi.fn().mockResolvedValue([]), save: vi.fn() };
    const transactions = { manager: { transaction: (work: (manager: typeof manager) => unknown) => work(manager) } };
    const service = new PaymentService({} as never, {} as never, transactions as never, { get: () => 'secret' } as never);

    await expect(service.handleWebhook({ id: 801, content: 'TT0732', transferAmount: 50000, transferType: 'in' })).resolves.toEqual({ success: true });

    expect(manager.save).not.toHaveBeenCalled();
  });

  it.each([['BANK: tt0732.', 'TT0732'], ['DACN12', 'DACN12']])('settles by stored code in %s', async (content, paymentCode) => {
    const appointment = { id: 12, paymentStatus: 'pending', paymentMethod: 'qr', payable: 50000, paidAt: null };
    const manager = {
      query: vi.fn().mockResolvedValue([{ id: 1 }]),
      findOne: vi.fn().mockResolvedValue(appointment),
      create: vi.fn((_entity, value) => value),
      save: vi.fn().mockResolvedValue(appointment),
    };
    const transactions = { manager: { transaction: (work: (manager: typeof manager) => unknown) => work(manager) } };
    const service = new PaymentService({} as never, {} as never, transactions as never, { get: () => 'secret' } as never);

    await service.handleWebhook({ id: 802, content, transferAmount: 50000, transferType: 'in' });

    expect(manager.findOne).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ where: { paymentCode } }));
    expect(appointment.paymentStatus).toBe('paid');
    expect(manager.save).toHaveBeenCalledTimes(2);
  });

  it('does not settle a pending invoice when the webhook amount differs', async () => {
    const appointment = { id: 12, paymentStatus: 'pending', paymentMethod: 'qr', payable: 50000, paidAt: null };
    const manager = {
      query: vi.fn().mockResolvedValue([{ id: 1 }]),
      findOne: vi.fn().mockResolvedValue(appointment),
      create: vi.fn((_entity, value) => value),
      save: vi.fn().mockResolvedValue(undefined),
    };
    const transactions = { manager: { transaction: (work: (manager: typeof manager) => unknown) => work(manager) } };
    const service = new PaymentService({} as never, {} as never, transactions as never, { get: () => 'secret' } as never);

    await service.handleWebhook({ id: 803, content: 'TT0732', transferAmount: 49999, transferType: 'in' });

    expect(appointment).toMatchObject({ paymentStatus: 'pending', paidAt: null });
    expect(manager.save).toHaveBeenCalledOnce();
    expect(manager.save).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ title: 'Giao dịch cần kiểm tra', appointmentId: 12 }));
  });

  it('accepts the Apikey authorization scheme and rejects an incorrect secret', () => {
    const service = new PaymentService({} as never, {} as never, {} as never, { get: () => 'expected-secret' } as never);

    expect(() => service.assertWebhookKey('Apikey expected-secret')).not.toThrow();
    expect(() => service.assertWebhookKey('wrong-secret')).toThrow(UnauthorizedException);
  });

  it('fails closed when no webhook key is configured', () => {
    const service = new PaymentService({} as never, {} as never, {} as never, { get: () => undefined } as never);

    expect(() => service.assertWebhookKey('anything')).toThrow(ServiceUnavailableException);
  });

  it.each(['TT07321', 'TT123', 'TT1234 TT5678', 'ATT0732'])('flags ambiguous or invalid content %s for review', async (content) => {
    const manager = {
      query: vi.fn().mockResolvedValue([{ id: 1 }]),
      findOne: vi.fn(),
      create: vi.fn((_entity, value) => value),
      save: vi.fn(),
    };
    const transactions = { manager: { transaction: (work: (m: typeof manager) => unknown) => work(manager) } };
    const service = new PaymentService({} as never, {} as never, transactions as never, {} as never);
    await service.handleWebhook({ id: 804, content, transferAmount: 50000, transferType: 'in' });
    expect(manager.findOne).not.toHaveBeenCalled();
    expect(manager.save).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ title: 'Giao dịch cần kiểm tra' }));
  });
});

describe('PaymentService QR issuance', () => {
  function setup(available: { code: string }[]) {
    const appointment = { id: 12, patientId: 7, confirmCondition: 2, paymentStatus: 'unpaid', payable: 50000 };
    const manager = {
      findOne: vi.fn().mockResolvedValue(appointment),
      query: vi.fn().mockResolvedValueOnce([]).mockResolvedValueOnce(available),
      save: vi.fn(),
    };
    const repo = { manager: { transaction: (work: (m: typeof manager) => unknown) => work(manager) } };
    const config = { get: (key: string) => key === 'PAYMENT_BANK_BIN' ? '970422' : '123456789' };
    return { service: new PaymentService(repo as never, {} as never, {} as never, config as never), manager };
  }

  it('stores the exact code embedded in the QR, including leading zeros', async () => {
    const { service, manager } = setup([{ code: 'TT0007' }]);
    const result = await service.pay(7, 12, { method: 'qr' });
    expect(result.qr).toMatchObject({ content: 'TT0007', payload: expect.stringContaining('TT0007') });
    expect(manager.save).toHaveBeenCalledWith(expect.objectContaining({ paymentCode: 'TT0007', paymentStatus: 'pending' }));
  });

  it('leaves the invoice unpaid when all codes are taken', async () => {
    const { service, manager } = setup([]);
    await expect(service.pay(7, 12, { method: 'qr' })).rejects.toThrow(ServiceUnavailableException);
    expect(manager.save).not.toHaveBeenCalled();
  });

  it('does not allocate codes for cash', async () => {
    const { service, manager } = setup([]);
    await service.pay(7, 12, { method: 'cash' });
    expect(manager.query).not.toHaveBeenCalled();
  });
});
