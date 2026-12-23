import { describe, expect, it, vi } from 'vitest';
import { ConflictException } from '@nestjs/common';
import { And, IsNull, LessThan, MoreThan, MoreThanOrEqual, QueryFailedError } from 'typeorm';
import { Appointment } from '../patient/appointment.entity.js';
import { isOpenSlot, openSlots, saveSlot } from './availability.js';

// One shift on 2030-01-02, 07:00–08:30 in Vietnam (00:00–01:30 UTC).
function manager({ booked = [] as { apTime: Date; cancelReason: string | null }[] } = {}) {
  const shifts = [{ startTime: new Date('2030-01-02T00:00:00Z'), endTime: new Date('2030-01-02T01:30:00Z'), status: 'ACTIVE' }];
  return { find: vi.fn(async (entity: unknown) => (entity === Appointment ? booked : shifts)) } as never;
}
const before = Date.parse('2030-01-01T00:00:00Z');

describe('openSlots', () => {
  it('lists 30-minute slots inside the shift, querying only that day\'s live bookings and overlapping shifts', async () => {
    const db = manager({ booked: [{ apTime: new Date('2030-01-02T00:30:00Z'), cancelReason: null }] });
    const slots = await openSlots(db, 4, '2030-01-02', before);

    expect(slots).toEqual(['2030-01-02T00:00:00.000Z', '2030-01-02T01:00:00.000Z']);
    const [[, bookings], [, shifts]] = (db as unknown as { find: { mock: { calls: [unknown, { where: Record<string, unknown> }][] } } }).find.mock.calls;
    expect(bookings.where).toEqual({
      doctorId: 4, cancelReason: IsNull(),
      apTime: And(MoreThanOrEqual(new Date('2030-01-01T17:00:00Z')), LessThan(new Date('2030-01-02T17:00:00Z'))),
    });
    expect(shifts.where).toEqual({
      doctorId: 4, status: 'ACTIVE', startTime: LessThan(new Date('2030-01-02T17:00:00Z')), endTime: MoreThan(new Date('2030-01-01T17:00:00Z')),
    });
  });

  it('drops slots that already started', async () => {
    const slots = await openSlots(manager(), 4, '2030-01-02', Date.parse('2030-01-02T00:30:00Z'));
    expect(slots).toEqual(['2030-01-02T01:00:00.000Z']);
  });

  it('returns nothing on a day without shifts', async () => {
    expect(await openSlots(manager(), 4, '2030-01-05', before)).toEqual([]);
  });
});

describe('isOpenSlot', () => {
  it('accepts an open slot and rejects booked, misaligned, out-of-shift or invalid times', async () => {
    vi.useFakeTimers({ now: before });
    try {
      const busy = manager({ booked: [{ apTime: new Date('2030-01-02T00:30:00Z'), cancelReason: null }] });
      expect(await isOpenSlot(busy, 4, new Date('2030-01-02T00:00:00Z'))).toBe(true);
      expect(await isOpenSlot(busy, 4, new Date('2030-01-02T00:30:00Z'))).toBe(false);
      expect(await isOpenSlot(busy, 4, new Date('2030-01-02T00:10:00Z'))).toBe(false);
      expect(await isOpenSlot(busy, 4, new Date('2030-01-01T17:00:00Z'))).toBe(false);
      expect(await isOpenSlot(busy, 4, new Date('not-a-date'))).toBe(false);
    } finally {
      vi.useRealTimers();
    }
  });
});

describe('saveSlot', () => {
  const violation = (constraint: string) => new QueryFailedError('UPDATE', [], Object.assign(new Error('duplicate'), { code: '23505', constraint }));

  it('turns a lost race for the slot index into a 409', async () => {
    await expect(saveSlot(Promise.reject(violation('appointment_doctor_slot_active')))).rejects.toBeInstanceOf(ConflictException);
  });

  it('passes other errors and results through', async () => {
    const other = violation('appointment_paymentCode_key');
    await expect(saveSlot(Promise.reject(other))).rejects.toBe(other);
    await expect(saveSlot(Promise.resolve(7))).resolves.toBe(7);
  });
});
