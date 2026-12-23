import { ForbiddenException, ServiceUnavailableException } from '@nestjs/common';
import { describe, expect, it, vi } from 'vitest';
import { AiService } from './ai.service.js';

describe('AI report access', () => {
  it('rejects a patient attaching a report to another patient appointment', async () => {
    const appointments = { findOneBy: vi.fn().mockResolvedValue({ id: 7, patientId: 22 }) };
    const reports = { create: vi.fn(), save: vi.fn() };
    const service = new AiService({ get: () => 'http://localhost:8000' } as never, appointments as never, reports as never);
    const diagnose = vi.spyOn(service, 'diagnose');
    const chat = vi.spyOn(service, 'chat');

    await expect(service.report(23, undefined, 'symptoms', 7)).rejects.toBeInstanceOf(ForbiddenException);
    expect(diagnose).not.toHaveBeenCalled();
    expect(chat).not.toHaveBeenCalled();
    expect(reports.save).not.toHaveBeenCalled();
  });

  it('checks doctor ownership before returning a stored PDF', async () => {
    const appointments = { findOneBy: vi.fn().mockResolvedValue({ id: 7, doctorId: 10 }) };
    const service = new AiService({ get: () => 'http://localhost:8000' } as never, appointments as never, {} as never);

    await expect(service.getReport(7, 11)).rejects.toBeInstanceOf(ForbiddenException);
  });
});

describe('AI service outages', () => {
  // Port 9 (discard) has nothing listening locally, so fetch fails fast like a stopped AI service.
  const down = () => new AiService({ get: () => 'http://127.0.0.1:9' } as never, {} as never, {} as never);
  const image = { buffer: Buffer.from('x'), mimetype: 'image/png' };

  it('answers 503 when the AI service is unreachable', async () => {
    await expect(down().diagnose(image)).rejects.toBeInstanceOf(ServiceUnavailableException);
    await expect(down().chat('ngứa')).rejects.toBeInstanceOf(ServiceUnavailableException);
  });

  it('passes the AI service status through when it answers with an error', async () => {
    const fetchMock = vi.spyOn(globalThis, 'fetch').mockResolvedValue(new Response('{"detail":"model missing"}', { status: 503 }));
    await expect(down().diagnose(image)).rejects.toMatchObject({ status: 503 });
    fetchMock.mockRestore();
  });
});

describe('AI report PDF font', () => {
  it('embeds the Unicode font for Vietnamese symptoms, diagnoses and explanations', async () => {
    const reports = { create: vi.fn(), save: vi.fn() };
    const service = new AiService({ get: () => 'http://unused.invalid' } as never, {} as never, reports as never);
    vi.spyOn(service, 'diagnose').mockResolvedValue({ results: [{ disease: 'Vi\u00eam h\u1ecdng', confidence: 0.95 }] });
    vi.spyOn(service, 'chat').mockResolvedValue({ results: [{ disease: 'C\u1ea3m c\u00fam', reason: 'Tri\u1ec7u ch\u1ee9ng th\u1eed nghi\u1ec7m' }] });

    const pdf = await service.report(1, { buffer: Buffer.from('synthetic'), mimetype: 'image/png' }, '\u0110au h\u1ecdng, s\u1ed1t, m\u1ec7t m\u1ecfi'.normalize('NFD'));
    const structure = pdf.toString('latin1');
    expect(structure.startsWith('%PDF-')).toBe(true);
    expect(structure).toContain('Roboto-Regular');
    expect(structure).toContain('/FontFile2');
    expect(structure).toContain('/ToUnicode');
    expect(structure).toContain('/Identity-H');
    expect(structure).not.toContain('/BaseFont /Helvetica');
    expect(reports.save).not.toHaveBeenCalled();
  });
});
