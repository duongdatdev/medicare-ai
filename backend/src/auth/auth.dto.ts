import { IsDateString, IsEmail, IsIn, IsInt, IsString, Matches, Max, Min, MinLength } from 'class-validator';
import { Transform } from 'class-transformer';

// Multipart forms send numbers as strings; convert them, but leave blanks for @IsInt to reject.
const toNumber = () => Transform(({ value }) => (typeof value === 'string' && value.trim() !== '' ? Number(value) : value));

export class RegisterPatientDto {
  @IsEmail() email: string;
  @MinLength(8) password: string;
  @IsString() name: string;
  @IsIn(['male', 'female', 'other']) gender: string;
  @toNumber() @IsInt() @Min(0) @Max(150) age: number;
  @IsDateString() birthDate: string;
  @IsString() phone: string;
  @IsString() address: string;
  @Matches(/^\d{12}$/) cccd: string;
}

export class LoginDto {
  @IsEmail() email: string;
  @IsString() password: string;
}

export class RegisterDoctorDto {
  @IsEmail() email: string;
  @MinLength(8) password: string;
  @IsString() name: string;
  @toNumber() @IsInt() @Min(0) @Max(150) age: number;
  @IsDateString() dateOfBirth: string;
  @IsIn(['male', 'female', 'other']) gender: string;
  @IsString() phone: string;
  @IsString() address: string;
}
