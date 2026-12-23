import { ValidationPipe } from '@nestjs/common';
import { describe, expect, it } from 'vitest';
import { RegisterDoctorDto, RegisterPatientDto } from './auth.dto.js';

// Multipart registration forms send every field as a string.
const pipe = new ValidationPipe({ whitelist: true, transform: true });
const validate = (metatype: object, value: object) => pipe.transform(value, { type: 'body', metatype: metatype as never });

describe('registration DTOs from multipart form data', () => {
  it('accepts a numeric age string for patients and converts it to a number', async () => {
    const result = await validate(RegisterPatientDto, {
      email: 'patient@example.test', password: 'password123', name: 'Patient', gender: 'male', age: '30',
      birthDate: '1996-01-01', phone: '0900000000', address: 'HCM', cccd: '012345678901',
    });
    expect(result.age).toBe(30);
  });

  it('accepts a numeric age string for doctors', async () => {
    const result = await validate(RegisterDoctorDto, {
      email: 'doctor@example.test', password: 'password123', name: 'Doctor', age: '40',
      dateOfBirth: '1986-01-01', gender: 'female', phone: '0900000000', address: 'HCM',
    });
    expect(result.age).toBe(40);
  });

  it.each(['abc', '', '   '])('rejects a non-numeric or blank age %j instead of coercing it', async (age) => {
    await expect(validate(RegisterPatientDto, { age })).rejects.toMatchObject({
      response: { message: expect.arrayContaining(['age must be an integer number']) },
    });
  });

  it('still rejects a non-integer age', async () => {
    await expect(validate(RegisterPatientDto, { age: '30.5' })).rejects.toMatchObject({
      response: { message: expect.arrayContaining(['age must be an integer number']) },
    });
  });
});
