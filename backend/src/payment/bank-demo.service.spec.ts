import { describe, expect, it, vi } from 'vitest';
import { ServiceUnavailableException, UnauthorizedException } from '@nestjs/common';
import { BankDemoService } from './bank-demo.service.js';
import { buildVietQr } from '../billing/vietqr.util.js';

function setup(overrides: Record<string, string | undefined> = {}) {
  const appointment = { paymentCode: 'TT0007', paymentStatus: 'pending', paymentMethod: 'qr', payable: 50000 };
  const repo = { findOne: vi.fn().mockResolvedValue(appointment) };
  const values: Record<string, string | undefined> = {
    BANK_DEMO_KEY: 'demo-secret', PAYMENT_BANK_BIN: '970422', PAYMENT_BANK_NAME: 'MBBank',
    PAYMENT_ACCOUNT_NO: 'SBSEPAYTEST00000001', PAYMENT_ACCOUNT_NAME: 'DACN Clinic',
    SEPAY_SANDBOX_TOKEN: undefined, SEPAY_SANDBOX_ACCOUNT_NO: '0123456789', ...overrides,
  };
  const config = { get: (key: string, fallback?: string) => values[key] ?? fallback };
  const service = new BankDemoService(repo as never, config as never);
  const payload = buildVietQr({ bin: '970422', accountNo: 'SBSEPAYTEST00000001', amount: 50000, content: 'TT0007' });
  return { service, repo, appointment, payload };
}

describe('BankDemoService', () => {
  it('requires configured demo bearer key and uses timing safe comparison', () => {
    const { service } = setup();
    expect(() => service.authorize('Bearer demo-secret', '127.0.0.1')).not.toThrow();
    expect(() => service.authorize('Bearer wrong', '127.0.0.1')).toThrow(UnauthorizedException);
    const unconfigured = setup({ BANK_DEMO_KEY: undefined }).service;
    expect(() => unconfigured.authorize('Bearer anything')).toThrow(ServiceUnavailableException);
  });

  it('previews only the exact QR payload backed by a pending appointment', async () => {
    const { service, payload } = setup();
    await expect(service.preview(payload)).resolves.toEqual({ bankName: 'MBBank', accountName: 'DACN Clinic', accountNo: 'SBSEPAYTEST00000001', amount: 50000, content: 'TT0007' });
    await expect(service.preview(payload.replace('50000', '50001'))).rejects.toThrow();
  });

  it('fails closed when sandbox credentials are absent', async () => {
    const { service, payload } = setup();
    await expect(service.pay(payload)).rejects.toThrow(ServiceUnavailableException);
  });

  it('sends one sandbox VA credit with the stored amount and memo, and never settles locally', async () => {
    const { service, payload, appointment } = setup({ SEPAY_SANDBOX_TOKEN: 'test-token' });
    const fetchMock = vi.fn()
      .mockResolvedValueOnce({ ok: true, json: async () => ({ data: [{ id: 'sandbox-bank-xid', account_number: '0123456789' }] }) })
      .mockResolvedValueOnce({ ok: true });
    vi.stubGlobal('fetch', fetchMock);
    try {
      await expect(service.pay(payload)).resolves.toEqual({ success: true, paid: false });
      await expect(service.pay(payload)).resolves.toEqual({ success: true, paid: false });
      expect(fetchMock).toHaveBeenCalledTimes(2);
      expect(fetchMock.mock.calls[1][0]).toBe('https://userapi-sandbox.sepay.vn/v2/transactions/simulate');
      expect(JSON.parse(fetchMock.mock.calls[1][1].body as string)).toEqual({ type: 'va_credit', bank_account_xid: 'sandbox-bank-xid', va_number: 'SBSEPAYTEST00000001', amount: 50000, overrides: { content: 'TT0007' } });
      expect(appointment.paymentStatus).toBe('pending');
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it('status exposes only the settled boolean for a valid payment code', async () => {
    const { service, repo } = setup();
    await expect(service.status('TT0007')).resolves.toEqual({ paid: false });
    expect(repo.findOne).toHaveBeenCalledWith({ where: { paymentCode: 'TT0007', paymentMethod: 'qr' } });
    await expect(service.status('TT00070')).rejects.toThrow();
  });
});
