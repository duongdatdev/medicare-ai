import { describe, expect, it } from 'vitest';
import { buildVietQr, crc16 } from './vietqr.util.js';

describe('VietQR payload', () => {
  it('produces a valid CRC-protected payment string', () => {
    const payload = buildVietQr({ bin: '970422', accountNo: '123456789', amount: 27500, content: 'TT0732' });
    expect(payload).toContain('540527500');
    expect(payload).toContain('TT0732');
    expect(payload.slice(-4)).toBe(crc16(payload.slice(0, -4)));
  });

  it('rejects invalid transfer fields', () => {
    expect(() => buildVietQr({ bin: '123', accountNo: '123', amount: 1, content: 'TT0732' })).toThrow('Invalid bank BIN');
  });
});

describe('VietQR edge cases', () => {
  it('uses CRC-16/CCITT-FALSE', () => {
    expect(crc16('123456789')).toBe('29B1');
  });

  it('encodes the EMVCo fields in order with exact lengths', () => {
    const payload = buildVietQr({ bin: '970422', accountNo: '0123456789', amount: 50000, content: 'DACN7' });
    expect(payload.startsWith('000201010212')).toBe(true);
    expect(payload).toContain('38540010A00000072701240006970422011001234567890208QRIBFTTA');
    expect(payload).toContain('5303704540550000');
    expect(payload).toContain('5802VN62090805DACN7');
    expect(payload).toMatch(/6304[0-9A-F]{4}$/);
  });

  it.each([
    [{ accountNo: '' }, 'Invalid account number'],
    [{ accountNo: '12345678901234567890' }, 'Invalid account number'],
    [{ amount: 0 }, 'Amount must be a positive integer'],
    [{ amount: -1 }, 'Amount must be a positive integer'],
    [{ amount: 10.5 }, 'Amount must be a positive integer'],
    [{ content: 'Thanh toán' }, 'Invalid transfer content'],
    [{ content: 'X'.repeat(26) }, 'Invalid transfer content'],
  ])('rejects %j', (override, message) => {
    expect(() => buildVietQr({ bin: '970422', accountNo: '123456789', amount: 1000, content: 'DACN1', ...override })).toThrow(message);
  });
});
