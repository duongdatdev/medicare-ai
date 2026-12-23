import { IsBoolean, IsInt, IsOptional, IsString, Min, MinLength } from 'class-validator';
import { Optional } from '../patient/patient.dto.js';

export class CreateDiseaseDto {
  @IsString() @MinLength(1) name: string;
  @IsInt() @Min(0) price: number;
  @IsOptional() @IsBoolean() bhytCovered?: boolean;
}

export class UpdateDiseaseDto {
  @Optional() @IsString() @MinLength(1) name?: string;
  @Optional() @IsInt() @Min(0) price?: number;
  @Optional() @IsBoolean() active?: boolean;
  @Optional() @IsBoolean() bhytCovered?: boolean;
}
