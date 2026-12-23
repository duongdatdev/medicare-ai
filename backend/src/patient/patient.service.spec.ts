import { ConflictException, ForbiddenException } from '@nestjs/common';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { PatientService } from './patient.service.js';
import { QueryFailedError } from 'typeorm';
import { isOpenSlot } from '../doctor/availability.js';

vi.mock('../doctor/availability.js', async (importOriginal) => ({ ...(await importOriginal<object>()), isOpenSlot: vi.fn(async () => true) }));

describe('PatientService', () => {
  beforeEach(() => { vi.mocked(isOpenSlot).mockClear().mockResolvedValue(true); });

  it('refuses to book a time that is not an open slot of the doctor', async () => {
    vi.mocked(isOpenSlot).mockResolvedValue(false);
    const appointments = { manager: { findOne: vi.fn().mockResolvedValue({ id: 3, name: 'Doctor' }) }, create: vi.fn(), save: vi.fn() };
    const service = new PatientService({} as never, appointments as never);

    await expect(service.createAppointment(8, { apTime: '2026-11-12T17:00:00Z', address: 'Clinic', doctorId: 3 })).rejects.toBeInstanceOf(ConflictException);
    expect(appointments.save).not.toHaveBeenCalled();
  });

  it('creates a new appointment in the pending state', async () => {
    const appointment = { apTime: new Date('2026-11-12T02:00:00Z'), confirmCondition: 1 };
    const appointments = {
      manager: { findOne: vi.fn().mockResolvedValue({ id: 3, name: 'Doctor' }) },
      create: vi.fn((value) => value),
      save: vi.fn().mockResolvedValue(appointment),
    };
    const service = new PatientService({} as never, appointments as never);

    const result = await service.createAppointment(8, {
      apTime: '2026-11-12T02:00:00Z', address: 'Clinic', doctorId: 3, note: 'Checkup',
    });

    expect(result.confirmCondition).toBe(1);
    expect(appointments.save).toHaveBeenCalledWith(expect.objectContaining({ patientId: 8, doctorId: 3 }));
    expect(appointments.create).toHaveBeenCalledWith(expect.objectContaining({ doctorName: 'Doctor' }));
  });

  it('rejects a booked slot as a conflict', async () => {
    const dbError = new QueryFailedError('INSERT', [], { code: '23505', constraint: 'appointment_doctor_slot_active' });
    const appointments = {
      manager: { findOne: vi.fn().mockResolvedValue({ id: 3, name: 'Doctor' }) },
      create: vi.fn((value) => value),
      save: vi.fn().mockRejectedValue(dbError),
    };
    const service = new PatientService({} as never, appointments as never);

    await expect(service.createAppointment(8, {
      apTime: '2026-11-12T02:00:00Z', address: 'Clinic', doctorId: 3,
    })).rejects.toBeInstanceOf(ConflictException);
  });

  it('denies access to another patient’s appointment', async () => {
    const appointments = {
      findOne: vi.fn().mockResolvedValue({ id: 4, patientId: 9 }),
    };
    const service = new PatientService({} as never, appointments as never, {} as never);

    await expect(service.getAppointment(8, 4)).rejects.toBeInstanceOf(ForbiddenException);
  });

  it('does not reschedule a canceled appointment or query available slots', async () => {
    const appointments = {
      findOne: vi.fn().mockResolvedValue({ id: 4, patientId: 8, confirmCondition: 1, cancelReason: 'busy' }),
      manager: {},
    };
    const service = new PatientService({} as never, appointments as never, {} as never);

    await expect(service.rescheduleAppointment(8, 4, { apTime: '2026-11-12T02:00:00Z' })).rejects.toBeInstanceOf(ConflictException);
    expect(isOpenSlot).not.toHaveBeenCalled();
  });

  it('moves a confirmed appointment back to pending after rescheduling into a free slot', async () => {
    const appointment = { id: 4, patientId: 8, doctorId: 3, confirmCondition: 0, rescheduled: false, cancelReason: null, note: null };
    const appointments = {
      findOne: vi.fn().mockResolvedValue(appointment),
      manager: {},
      save: vi.fn(async (value) => value),
    };
    const service = new PatientService({} as never, appointments as never, {} as never);

    await expect(service.rescheduleAppointment(8, 4, { apTime: '2026-11-13T02:00:00Z', note: 'New time' })).resolves.toMatchObject({
      apTime: new Date('2026-11-13T02:00:00Z'), confirmCondition: 1, rescheduled: true, note: 'New time',
    });
    expect(isOpenSlot).toHaveBeenCalledWith(appointments.manager, 3, new Date('2026-11-13T02:00:00Z'));
  });
});
