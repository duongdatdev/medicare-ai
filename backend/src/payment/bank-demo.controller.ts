import { Body, Controller, Get, Headers, HttpCode, Post, Query, Req } from '@nestjs/common';
import { ApiExcludeController } from '@nestjs/swagger';
import type { Request } from 'express';
import { Public } from '../auth/auth.decorators.js';
import { BankDemoService } from './bank-demo.service.js';

@ApiExcludeController()
@Public()
@Controller('bank/api')
export class BankDemoController {
  constructor(private readonly bankDemo: BankDemoService) {}

  @Post('preview')
  @HttpCode(200)
  preview(@Headers('authorization') auth: string | undefined, @Body() input: { payload?: unknown }, @Req() req: Request) {
    this.bankDemo.authorize(auth, req.ip);
    return this.bankDemo.preview(input?.payload);
  }

  @Post('pay')
  @HttpCode(200)
  pay(@Headers('authorization') auth: string | undefined, @Body() input: { payload?: unknown }, @Req() req: Request) {
    this.bankDemo.authorize(auth, req.ip);
    return this.bankDemo.pay(input?.payload);
  }

  @Get('status')
  status(@Headers('authorization') auth: string | undefined, @Query('code') code: string, @Req() req: Request) {
    this.bankDemo.authorize(auth, req.ip);
    return this.bankDemo.status(code);
  }
}
