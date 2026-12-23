import { ArrayNotEmpty, ArrayUnique, IsArray, IsInt, Max, Min } from 'class-validator';
import { Optional } from '../patient/patient.dto.js';
import { IsDateString, IsEmail, IsIn, IsOptional, IsString, MinLength } from 'class-validator';

export class CompleteAppointmentDto {
  @IsArray() @ArrayNotEmpty() @ArrayUnique() @IsInt({ each: true }) diseaseIds: number[];
}

export class CreateDoctorDto {
  @IsEmail() email: string;
  @MinLength(8) password: string;
  @IsString() name: string;
  @IsInt() @Min(0) @Max(150) age: number;
  @IsString() dateOfBirth: string;
  @IsIn(['male', 'female', 'other']) gender: string;
  @IsString() phone: string;
  @IsString() address: string;
}

export class UpdateDoctorDto {
  @Optional() @IsString() @MinLength(1) name?: string;
  @Optional() @IsInt() @Min(0) @Max(150) age?: number;
  @Optional() @IsString() @MinLength(1) phone?: string;
  @Optional() @IsString() @MinLength(1) address?: string;
  @Optional() @IsIn(['male', 'female', 'other']) gender?: string;
  @Optional() @IsDateString() dateOfBirth?: string;
}

export class RegisterShiftDto {
  @IsInt() shiftId: number;
  @IsDateString() date: string;
}

export class ConfirmAppointmentDto {
  @IsOptional() @IsString() note?: string;
  @IsOptional() @IsDateString() confirmDate?: string;
}

export class ReExaminationDto {
  @IsInt() patientId: number;
  @IsDateString() apTime: string;
  @IsString() @MinLength(1) address: string;
  @IsOptional() @IsString() note?: string;
}
