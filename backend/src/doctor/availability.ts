import { And, IsNull, LessThan, MoreThan, MoreThanOrEqual, QueryFailedError, type EntityManager } from 'typeorm';
import { ConflictException } from '@nestjs/common';
import { Appointment } from '../patient/appointment.entity.js';
import { ShiftAssignment } from './shift-assignment.entity.js';

const SLOT_MS = 30 * 60000;

/** Calendar day (YYYY-MM-DD) of an instant in the clinic's time zone. */
export const clinicDate = (time: Date) => time.toLocaleDateString('en-CA', { timeZone: 'Asia/Ho_Chi_Minh' });

/**
 * Free 30-minute slots (ISO strings) inside a doctor's active shifts on a clinic calendar day.
 * Booked (not cancelled) and past slots are excluded. Single source of truth for listing,
 * booking and rescheduling, compared as Date values so the server time zone does not matter.
 */
export async function openSlots(manager: EntityManager, doctorId: number, date: string, now = Date.now()) {
  const start = new Date(`${date}T00:00:00+07:00`);
  const end = new Date(start.getTime() + 86400000);
  const booked = await manager.find(Appointment, {
    where: { doctorId, cancelReason: IsNull(), apTime: And(MoreThanOrEqual(start), LessThan(end)) },
    select: { apTime: true },
  });
  const occupied = new Set(booked.map((item) => item.apTime.toISOString()));
  // Overlap test, so shifts crossing midnight count on both days.
  const shifts = await manager.find(ShiftAssignment, {
    where: { doctorId, status: 'ACTIVE', startTime: LessThan(end), endTime: MoreThan(start) },
  });
  const slots = new Set<string>();
  for (const shift of shifts) {
    const shiftStart = Math.max(start.getTime(), shift.startTime.getTime());
    const shiftEnd = Math.min(end.getTime(), shift.endTime.getTime());
    for (let time = shiftStart; time + SLOT_MS <= shiftEnd; time += SLOT_MS) {
      const slot = new Date(time).toISOString();
      if (time > now && !occupied.has(slot)) slots.add(slot);
    }
  }
  return [...slots].sort();
}

export async function isOpenSlot(manager: EntityManager, doctorId: number, apTime: Date) {
  if (!Number.isFinite(apTime.getTime())) return false;
  return (await openSlots(manager, doctorId, clinicDate(apTime))).includes(apTime.toISOString());
}

/** Saves an appointment, turning a lost race for the slot (unique index violation) into HTTP 409. */
export function saveSlot<T>(save: Promise<T>): Promise<T> {
  return save.catch((error: unknown) => {
    const driver = (error as QueryFailedError & { driverError?: { code?: string; constraint?: string } }).driverError;
    if (error instanceof QueryFailedError && driver?.code === '23505' && driver.constraint === 'appointment_doctor_slot_active') {
      throw new ConflictException('Khung giờ đã được đặt');
    }
    throw error;
  });
}
