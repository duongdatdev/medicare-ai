import { IsDateString, IsInt, IsOptional, IsString, IsUUID, MinLength } from 'class-validator';

export class CreateAppointmentDto {
  @IsDateString() apTime: string;
  @IsString() address: string;
  @IsInt() doctorId: number;
  @IsOptional() @IsString() note?: string;
  @IsOptional() @IsUUID() clientRequestId?: string;
}

export class CancelAppointmentDto {
  @IsString() @MinLength(1) reason: string;
}

export class RescheduleAppointmentDto {
  @IsDateString() apTime: string;
  @IsOptional() @IsString() note?: string;
}
