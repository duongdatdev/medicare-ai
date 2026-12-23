import { BadRequestException, HttpException, HttpStatus, Injectable, ServiceUnavailableException, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { InjectRepository } from '@nestjs/typeorm';
import { timingSafeEqual } from 'node:crypto';
import { Repository } from 'typeorm';
import { Appointment } from '../patient/appointment.entity.js';
import { buildVietQr } from '../billing/vietqr.util.js';

const SEPAY_SANDBOX = 'https://userapi-sandbox.sepay.vn/v2';
const PAYMENT_CODE = /^TT\d{4}$/;
const MAX_PAYLOAD_LENGTH = 512;

@Injectable()
export class BankDemoService {
  private readonly rateLimits = new Map<string, number[]>();
  private readonly inFlight = new Set<string>();
  private readonly sent = new Set<string>();

  constructor(
    @InjectRepository(Appointment) private readonly appointments: Repository<Appointment>,
    private readonly config: ConfigService,
  ) {}

  authorize(header: string | undefined, ip = 'unknown') {
    const expected = this.config.get<string>('BANK_DEMO_KEY');
    if (!expected) throw new ServiceUnavailableException({ message: 'Ngân hàng thử nghiệm chưa được cấu hình' });
    const supplied = header?.match(/^Bearer\s+(.+)$/i)?.[1] ?? '';
    const left = Buffer.from(expected);
    const right = Buffer.from(supplied);
    if (left.length !== right.length || !timingSafeEqual(left, right)) throw new UnauthorizedException({ message: 'Không được phép truy cập' });

    const now = Date.now();
    const recent = (this.rateLimits.get(ip) ?? []).filter((time) => now - time < 60_000);
    if (recent.length >= 30) throw new HttpException({ message: 'Quá nhiều yêu cầu, vui lòng thử lại sau' }, HttpStatus.TOO_MANY_REQUESTS);
    recent.push(now);
    this.rateLimits.set(ip, recent);
  }

  async preview(payload: unknown) {
    const appointment = await this.findPendingByPayload(payload);
    return {
      bankName: this.config.get<string>('PAYMENT_BANK_NAME', this.config.get<string>('PAYMENT_BANK_BIN', '')),
      accountName: this.config.get<string>('PAYMENT_ACCOUNT_NAME', ''),
      accountNo: this.config.get<string>('PAYMENT_ACCOUNT_NO', ''),
      amount: appointment.payable,
      content: appointment.paymentCode,
    };
  }

  async pay(payload: unknown) {
    const appointment = await this.findPendingByPayload(payload);
    const token = this.config.get<string>('SEPAY_SANDBOX_TOKEN');
    const accountNo = this.config.get<string>('SEPAY_SANDBOX_ACCOUNT_NO');
    if (!token || !accountNo) throw new ServiceUnavailableException({ message: 'Sandbox payments are unavailable' });
    const code = appointment.paymentCode!;
    if (this.sent.has(code) || this.inFlight.has(code)) return { success: true, paid: false };
    this.inFlight.add(code);
    try {
      const accountResponse = await fetch(`${SEPAY_SANDBOX}/bank-accounts`, {
        headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
        signal: AbortSignal.timeout(8_000),
        redirect: 'error',
      });
      if (!accountResponse.ok) throw new Error('sandbox account lookup failed');
      const accountBody: unknown = await accountResponse.json();
      const bankAccountId = this.findSandboxAccountId(accountBody, accountNo);
      if (!bankAccountId) throw new Error('sandbox account not configured');
      const response = await fetch(`${SEPAY_SANDBOX}/transactions/simulate`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: 'application/json',
          'Content-Type': 'application/json',
          'Idempotency-Key': `dacn-${code}`,
        },
        body: JSON.stringify({
          type: 'va_credit',
          bank_account_xid: bankAccountId,
          va_number: this.config.get<string>('PAYMENT_ACCOUNT_NO'),
          amount: appointment.payable,
          overrides: { content: code },
        }),
        signal: AbortSignal.timeout(8_000),
        redirect: 'error',
      });
      if (!response.ok) throw new Error('sandbox simulation rejected');
      this.sent.add(code);
      // SePay delivers the authentic webhook asynchronously; only that handler settles the invoice.
      return { success: true, paid: false };
    } catch {
      throw new ServiceUnavailableException({ message: 'Không thể khởi tạo thanh toán thử nghiệm' });
    } finally {
      this.inFlight.delete(code);
    }
  }

  async status(code: unknown) {
    if (typeof code !== 'string' || !PAYMENT_CODE.test(code)) throw new BadRequestException({ message: 'Mã thanh toán không hợp lệ' });
    const appointment = await this.appointments.findOne({ where: { paymentCode: code, paymentMethod: 'qr' } });
    return { paid: appointment?.paymentStatus === 'paid' };
  }

  private async findPendingByPayload(payload: unknown): Promise<Appointment> {
    if (typeof payload !== 'string' || payload.length < 25 || payload.length > MAX_PAYLOAD_LENGTH) {
      throw new BadRequestException({ message: 'Mã QR thanh toán không hợp lệ' });
    }
    const code = this.readPaymentCode(payload);
    if (!code) throw new BadRequestException({ message: 'Mã QR thanh toán không hợp lệ' });
    const appointment = await this.appointments.findOne({ where: { paymentCode: code, paymentStatus: 'pending', paymentMethod: 'qr' } });
    const bin = this.config.get<string>('PAYMENT_BANK_BIN');
    const accountNo = this.config.get<string>('PAYMENT_ACCOUNT_NO');
    if (!appointment || appointment.cancelReason || appointment.payable === null || appointment.payable < 1000 || appointment.payable > 499_000_000 || !bin || !accountNo || !/^SBSEPAY[A-Z0-9]{12}$/.test(accountNo)) {
      throw new BadRequestException({ message: 'Mã QR thanh toán không hợp lệ' });
    }
    let expected: string;
    try {
      expected = buildVietQr({ bin, accountNo, amount: appointment.payable, content: code });
    } catch {
      throw new BadRequestException({ message: 'Mã QR thanh toán không hợp lệ' });
    }
    if (payload !== expected) throw new BadRequestException({ message: 'Mã QR thanh toán không hợp lệ' });
    return appointment;
  }

  private readPaymentCode(payload: string): string | null {
    // Parse EMVCo TLV fields and extract only the transfer description (62/08).
    let cursor = 0;
    while (cursor + 4 <= payload.length) {
      const id = payload.slice(cursor, cursor + 2);
      const length = Number(payload.slice(cursor + 2, cursor + 4));
      if (!/^\d{2}$/.test(id) || !/^\d{2}$/.test(payload.slice(cursor + 2, cursor + 4)) || !Number.isInteger(length) || cursor + 4 + length > payload.length) return null;
      const value = payload.slice(cursor + 4, cursor + 4 + length);
      if (id === '62') {
        let nested = 0;
        while (nested + 4 <= value.length) {
          const nestedId = value.slice(nested, nested + 2);
          const nestedLength = Number(value.slice(nested + 2, nested + 4));
          if (!/^\d{2}$/.test(nestedId) || !/^\d{2}$/.test(value.slice(nested + 2, nested + 4)) || !Number.isInteger(nestedLength) || nested + 4 + nestedLength > value.length) return null;
          const nestedValue = value.slice(nested + 4, nested + 4 + nestedLength);
          if (nestedId === '08') return PAYMENT_CODE.test(nestedValue) ? nestedValue : null;
          nested += 4 + nestedLength;
        }
        return null;
      }
      cursor += 4 + length;
    }
    return null;
  }

  private findSandboxAccountId(body: unknown, accountNo: string): string | null {
    if (!body || typeof body !== 'object') return null;
    const root = body as Record<string, unknown>;
    const data = root.data && typeof root.data === 'object' ? root.data as Record<string, unknown> : undefined;
    const candidates = [root.data, root.bank_accounts, root.accounts, body, data?.data, data?.bank_accounts, data?.accounts].flatMap((value) => Array.isArray(value) ? value : []);
    for (const candidate of candidates) {
      if (!candidate || typeof candidate !== 'object') continue;
      const row = candidate as Record<string, unknown>;
      const accountNumber = row.account_number ?? row.accountNumber ?? row.account_no ?? row.accountNo;
      const id = row.id ?? row.xid ?? row.bank_account_xid;
      if (String(accountNumber ?? '') === accountNo && typeof id === 'string' && id.length <= 100) return id;
    }
    return null;
  }
}
