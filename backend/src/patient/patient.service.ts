import { ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { createHash } from 'node:crypto';
import { Patient } from './patient.entity.js';
import { Appointment } from './appointment.entity.js';
import { CreateAppointmentDto } from './appointment.dto.js';
import { RescheduleAppointmentDto } from './appointment.dto.js';
import { BhytService } from '../billing/bhyt.service.js';
import { Doctor } from '../doctor/doctor.entity.js';
import { isOpenSlot, saveSlot } from '../doctor/availability.js';

@Injectable()
export class PatientService {
  constructor(
    @InjectRepository(Patient) private readonly patients: Repository<Patient>,
    @InjectRepository(Appointment) private readonly appointments: Repository<Appointment>,
    private readonly bhyt: BhytService,
  ) {}

  async getProfile(id: number) {
    const patient = await this.patients.findOneBy({ id });
    if (!patient) throw new NotFoundException();
    const card = await this.bhyt.findCard(patient.cccd, patient.birthDate);
    return { ...patient, insurance: BhytService.describe(card) };
  }

  async updateProfile(id: number, changes: Partial<Patient>) {
    const patient = await this.patients.findOneBy({ id });
    if (!patient) throw new NotFoundException();
    Object.assign(patient, changes);
    return this.patients.save(patient);
  }

  async createAppointment(patientId: number, input: CreateAppointmentDto) {
    const clientRequestId = input.clientRequestId?.toLowerCase();
    if (!clientRequestId) return this.createNewAppointment(this.appointments, patientId, input);

    // Keep the original request hash even when appointment fields are edited later.
    const hash = createHash('sha256').update(JSON.stringify([
      input.doctorId, new Date(input.apTime).toISOString(), input.address, input.note ?? null,
    ])).digest('hex');

    return this.appointments.manager.transaction(async (manager) => {
      // Concurrent retries for this patient and key must pass one at a time.
      await manager.query('SELECT pg_advisory_xact_lock($1::int, hashtext($2::text))', [patientId, clientRequestId]);
      const appointments = manager.getRepository(Appointment);
      const existing = await appointments.createQueryBuilder('appointment')
        .addSelect('appointment.clientRequestHash')
        .where('appointment.patientId = :patientId AND appointment.clientRequestId = :clientRequestId', { patientId, clientRequestId })
        .getOne();
      if (existing) {
        if (existing.clientRequestHash !== hash) throw new ConflictException('clientRequestId already used for another request');
        delete existing.clientRequestHash;
        return existing;
      }
      return this.createNewAppointment(appointments, patientId, input, clientRequestId, hash);
    });
  }

  private async createNewAppointment(
    appointments: Repository<Appointment>, patientId: number, input: CreateAppointmentDto,
    clientRequestId?: string, clientRequestHash?: string,
  ) {
    const doctor = await appointments.manager.findOne(Doctor, {
      where: { id: input.doctorId },
    });
    if (!doctor) throw new NotFoundException('Không tìm thấy bác sĩ');
    if (!(await isOpenSlot(appointments.manager, input.doctorId, new Date(input.apTime)))) {
      throw new ConflictException('Khung giờ không còn trống');
    }
    const appointment = appointments.create({
      apTime: new Date(input.apTime),
      confirmDate: null,
      address: input.address,
      note: input.note ?? null,
      doctorNote: null,
      confirmCondition: 1,
      cancelReason: null,
      canceledBy: null,
      rescheduled: false,
      doctorName: doctor.name,
      patientId,
      doctorId: input.doctorId,
      ...(clientRequestId ? { clientRequestId, clientRequestHash } : {}),
    });
    const saved = await saveSlot(appointments.save(appointment));
    delete saved.clientRequestHash;
    return saved;
  }

  listAppointments(patientId: number) {
    return this.appointments.find({ where: { patientId }, relations: { doctor: true }, order: { apTime: 'DESC' } });
  }

  async getAppointment(patientId: number, id: number) {
    const appointment = await this.appointments.findOne({ where: { id }, relations: { patient: true, doctor: true, items: true } });
    if (!appointment) throw new NotFoundException();
    if (appointment.patientId !== patientId) throw new ForbiddenException();
    return appointment;
  }

  async cancelAppointment(patientId: number, id: number, reason: string) {
    const appointment = await this.getAppointment(patientId, id);
    if (appointment.confirmCondition === 2) throw new ConflictException('Lịch đã khám xong');
    appointment.cancelReason = reason;
    appointment.canceledBy = 'patient';
    return this.appointments.save(appointment);
  }

  async rescheduleAppointment(patientId: number, id: number, changes: RescheduleAppointmentDto) {
    const appointment = await this.getAppointment(patientId, id);
    if (appointment.rescheduled || appointment.cancelReason || appointment.confirmCondition === 2) {
      throw new ConflictException('Lịch không thể đổi thêm');
    }
    if (!(await isOpenSlot(this.appointments.manager, appointment.doctorId, new Date(changes.apTime)))) {
      throw new ConflictException('Khung giờ không còn trống');
    }
    appointment.apTime = new Date(changes.apTime);
    appointment.rescheduled = true;
    if (changes.note !== undefined) appointment.note = changes.note;
    if (appointment.confirmCondition === 0) appointment.confirmCondition = 1;
    return saveSlot(this.appointments.save(appointment));
  }
}
