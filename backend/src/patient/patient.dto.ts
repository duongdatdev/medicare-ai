import { IsDateString, IsIn, IsInt, IsString, Max, Min, MinLength, ValidateIf } from 'class-validator';

// Skip a field only when it is absent. Unlike @IsOptional, null is still validated (and rejected),
// because every profile column is NOT NULL.
export const Optional = () => ValidateIf((_object, value) => value !== undefined);

/** Fields a patient may edit on their own profile; anything else is stripped by the global whitelist. */
export class UpdatePatientDto {
  @Optional() @IsString() @MinLength(1) name?: string;
  @Optional() @IsIn(['male', 'female', 'other']) gender?: string;
  @Optional() @IsInt() @Min(0) @Max(150) age?: number;
  @Optional() @IsDateString() birthDate?: string;
  @Optional() @IsString() @MinLength(1) phone?: string;
  @Optional() @IsString() @MinLength(1) address?: string;
}
