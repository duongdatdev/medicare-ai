import { describe, expect, it } from 'vitest';
import { calcBill, CARD_REGEX, maskCardNumber, rateFromCard } from './billing.util.js';

describe('billing rules', () => {
  it('computes only covered services at the active card rate', () => {
    const card = { number: 'DN3490123456789', validFrom: '2026-01-01', validTo: '2026-11-12' };
    expect(calcBill(50000, true, [{ price: 100001, bhytCovered: true }, { price: 20000, bhytCovered: false }], card, new Date('2026-11-12T02:00:00Z')))
      .toEqual({ examFee: 50000, examFeeCovered: true, total: 170001, coveredBase: 150001, insuranceRate: 0.95, insuranceCovered: 142501, payable: 27500 });
  });

  it('rejects invalid card numbers and handles card levels, date range, and masking', () => {
    expect(CARD_REGEX.test('DN3490123456789')).toBe(true);
    expect(CARD_REGEX.test('DN6490123456789')).toBe(false);
    expect(rateFromCard('DN1490123456789')).toBe(1);
    expect(rateFromCard('DN4490123456789')).toBe(0.8);
    expect(maskCardNumber('DN3490123456789')).toBe('DN3********6789');
    const notYetValid = { number: 'DN3490123456789', validFrom: '2026-11-13', validTo: '2026-12-01' };
    expect(calcBill(100, true, [], notYetValid, new Date('2026-11-12T02:00:00Z')).insuranceRate).toBe(0);
  });
});

describe('billing edge cases', () => {
  const card = (level: number, validFrom = '2026-01-01', validTo = '2026-12-31') => ({ number: `DN${level}490123456789`, validFrom, validTo });
  const at = new Date('2026-06-01T02:00:00Z');
  const lines = [{ price: 200000, bhytCovered: true }, { price: 100000, bhytCovered: false }];

  it.each([
    [1, 1], [2, 1], [3, 0.95], [4, 0.8], [5, 1],
  ])('card level %i covers %f of the covered base', (level, rate) => {
    const bill = calcBill(50000, true, lines, card(level), at);
    expect(bill.insuranceRate).toBe(rate);
    expect(bill.coveredBase).toBe(250000);
    expect(bill.insuranceCovered).toBe(Math.round(250000 * rate));
    expect(bill.payable).toBe(350000 - Math.round(250000 * rate));
  });

  it('charges the full price without a card', () => {
    expect(calcBill(50000, true, lines, null, at)).toMatchObject({ total: 350000, insuranceRate: 0, insuranceCovered: 0, payable: 350000 });
  });

  it('leaves the exam fee to the patient when it is not covered', () => {
    expect(calcBill(50000, false, lines, card(1), at)).toMatchObject({ coveredBase: 200000, insuranceCovered: 200000, payable: 150000 });
  });

  it('makes a fully covered visit free', () => {
    expect(calcBill(50000, true, [{ price: 200000, bhytCovered: true }], card(1), at).payable).toBe(0);
  });

  it('treats validFrom and validTo as inclusive days in Vietnam time', () => {
    const oneDay = card(4, '2026-06-01', '2026-06-01');
    // 2026-05-31T17:30Z is already 2026-06-01 in Vietnam (UTC+7).
    expect(calcBill(100, true, [], oneDay, new Date('2026-05-31T17:30:00Z')).insuranceRate).toBe(0.8);
    expect(calcBill(100, true, [], oneDay, new Date('2026-06-01T16:59:00Z')).insuranceRate).toBe(0.8);
    expect(calcBill(100, true, [], oneDay, new Date('2026-05-31T16:59:00Z')).insuranceRate).toBe(0);
    expect(calcBill(100, true, [], oneDay, new Date('2026-06-01T17:00:00Z')).insuranceRate).toBe(0);
  });

  it('rounds the covered amount to whole đồng', () => {
    const bill = calcBill(0, true, [{ price: 33333, bhytCovered: true }], card(3), at);
    expect(bill.insuranceCovered).toBe(31666);
    expect(bill.payable).toBe(1667);
  });

  it('accepts only well-formed card numbers', () => {
    for (const valid of ['DN1490123456789', 'HC5000000000000']) expect(CARD_REGEX.test(valid)).toBe(true);
    for (const invalid of ['dn3490123456789', 'DN049012345678', 'DN34901234567890', 'D13490123456789', '']) expect(CARD_REGEX.test(invalid)).toBe(false);
  });
});
