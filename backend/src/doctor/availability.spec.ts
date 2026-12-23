import { describe, expect, it, vi } from 'vitest';
import { Appointment } from '../patient/appointment.entity.js';
import { isOpenSlot, openSlots } from './availability.js';

// One shift on 2030-01-02, 07:00–08:30 in Vietnam (00:00–01:30 UTC).
function manager({ booked = [] as { apTime: Date; cancelReason: string | null }[] } = {}) {
  const shifts = [{ startTime: new Date('2030-01-02T00:00:00Z'), endTime: new Date('2030-01-02T01:30:00Z'), status: 'ACTIVE' }];
  return { find: vi.fn(async (entity: unknown) => (entity === Appointment ? booked : shifts)) } as never;
}
const before = Date.parse('2030-01-01T00:00:00Z');

describe('openSlots', () => {
  it('lists 30-minute slots inside the shift and frees cancelled bookings', async () => {
    const slots = await openSlots(manager({ booked: [
      { apTime: new Date('2030-01-02T00:30:00Z'), cancelReason: null },
      { apTime: new Date('2030-01-02T01:00:00Z'), cancelReason: 'cancelled' },
    ] }), 4, '2030-01-02', before);

    expect(slots).toEqual(['2030-01-02T00:00:00.000Z', '2030-01-02T01:00:00.000Z']);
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
