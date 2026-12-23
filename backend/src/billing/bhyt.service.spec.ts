import { describe, expect, it, vi } from 'vitest';
import { BhytService } from './bhyt.service.js';

describe('BHYT pre-registration lookup', () => {
  it('returns no identifying card data when the CCCD and birth date do not match', async () => {
    const registry = { findOneBy: vi.fn().mockResolvedValue(null) };
    const service = new BhytService(registry as never);
    await expect(service.lookup('079203000001', '2000-01-01')).resolves.toEqual({ found: false });
    expect(registry.findOneBy).toHaveBeenCalledWith({ cccd: '079203000001', birthDate: '2000-01-01' });
  });

  it('returns a masked card with coverage level on a match', async () => {
    const registry = { findOneBy: vi.fn().mockResolvedValue({ cardNumber: 'DN3490123456789', validFrom: '2020-01-01', validTo: '2099-01-01' }) };
    const service = new BhytService(registry as never);
    await expect(service.lookup('079203000001', '2000-01-01')).resolves.toEqual({
      found: true, cardNumber: 'DN3********6789', rate: 0.95, validTo: '2099-01-01', status: 'valid',
    });
  });

  it.each([
    ['2020-01-01', '2020-12-31', 'expired'],
    ['2099-01-01', '2099-12-31', 'not_yet_valid'],
    ['2020-01-01', '2099-12-31', 'valid'],
  ])('lookup and profile agree on the status of a card valid %s..%s (%s)', async (validFrom, validTo, status) => {
    const card = { cardNumber: 'DN4490123456789', validFrom, validTo };
    const service = new BhytService({ findOneBy: vi.fn().mockResolvedValue(card) } as never);
    await expect(service.lookup('079203000001', '2000-01-01')).resolves.toMatchObject({ status });
    expect(BhytService.describe(card as never)?.status).toBe(status);
  });
});
