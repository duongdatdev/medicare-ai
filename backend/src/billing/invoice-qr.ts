import type { ConfigService } from '@nestjs/config';
import { buildVietQr } from './vietqr.util.js';

export function invoiceQr(config: ConfigService, amount: number, content: string) {
  const bin = config.get<string>('PAYMENT_BANK_BIN');
  const accountNo = config.get<string>('PAYMENT_ACCOUNT_NO');
  if (!bin || !accountNo) return undefined;
  return {
    payload: buildVietQr({ bin, accountNo, amount, content }),
    bankName: config.get('PAYMENT_BANK_NAME', bin),
    accountNo,
    accountName: config.get('PAYMENT_ACCOUNT_NAME', ''),
    amount,
    content,
  };
}
