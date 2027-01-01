import nodemailer from 'nodemailer';
import { config, isProd } from '../config.js';
import { logger } from '../logger.js';

export interface SendEmailInput {
  to: string;
  subject: string;
  text: string;
  html: string;
}

/**
 * Email delivery service supporting Brevo (free 300/day):
 * 1. Brevo REST API (if BREVO_API_KEY is set — recommended on Render free tier)
 * 2. Brevo SMTP relay (`smtp-relay.brevo.com:587`) via Nodemailer
 * 3. Safe dev-only log fallback when neither is configured
 */
export async function sendEmail(input: SendEmailInput): Promise<{ sent: boolean; via: 'brevo-api' | 'brevo-smtp' | 'dev-log' }> {
  const fromRaw = config.EMAIL_FROM || 'Elvyntra Pace <no-reply@elvyntra.com>';
  const nameMatch = fromRaw.match(/^(.+?)\s*<([^>]+)>$/);
  const fromName = nameMatch ? nameMatch[1].trim() : 'Elvyntra Pace';
  const fromEmail = nameMatch ? nameMatch[2].trim() : fromRaw.trim();

  if (config.BREVO_API_KEY) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), config.EXTERNAL_TIMEOUT_MS);
    try {
      const res = await fetch('https://api.brevo.com/v3/smtp/email', {
        method: 'POST',
        headers: {
          'api-key': config.BREVO_API_KEY,
          'Content-Type': 'application/json',
          Accept: 'application/json',
        },
        body: JSON.stringify({
          sender: { name: fromName, email: fromEmail },
          to: [{ email: input.to }],
          subject: input.subject,
          textContent: input.text,
          htmlContent: input.html,
        }),
        signal: controller.signal,
      });
      if (!res.ok) {
        const body = await res.text();
        throw new Error(`Brevo API error (${res.status}): ${body.slice(0, 200)}`);
      }
      return { sent: true, via: 'brevo-api' };
    } finally {
      clearTimeout(timer);
    }
  }

  if (config.SMTP_HOST && config.SMTP_USER && config.SMTP_PASS) {
    const transporter = nodemailer.createTransport({
      host: config.SMTP_HOST,
      port: config.SMTP_PORT,
      secure: config.SMTP_PORT === 465,
      auth: {
        user: config.SMTP_USER,
        pass: config.SMTP_PASS,
      },
      connectionTimeout: config.EXTERNAL_TIMEOUT_MS,
      greetingTimeout: config.EXTERNAL_TIMEOUT_MS,
      socketTimeout: config.EXTERNAL_TIMEOUT_MS,
    });
    await transporter.sendMail({
      from: fromRaw,
      to: input.to,
      subject: input.subject,
      text: input.text,
      html: input.html,
    });
    return { sent: true, via: 'brevo-smtp' };
  }

  if (isProd) {
    logger.error({ to: input.to, subject: input.subject }, 'Email not sent: Brevo SMTP/API credentials missing');
    throw new Error('Email service is not configured on the server.');
  }

  logger.info({ to: input.to, subject: input.subject }, 'DEV email skipped (no Brevo SMTP credentials configured)');
  return { sent: true, via: 'dev-log' };
}

export async function sendOtpEmail(to: string, code: string, purpose: 'SIGNUP' | 'RESET_PW' | 'CHANGE_EMAIL' | 'CHANGE_PHONE') {
  const title =
    purpose === 'SIGNUP'
      ? 'Verify your Pace account email'
      : purpose === 'RESET_PW'
        ? 'Reset your Pace password'
        : purpose === 'CHANGE_EMAIL'
          ? 'Confirm your new Pace email'
          : 'Verify your Pace code';

  const text = `${title}\n\nYour 6-digit verification code is: ${code}\nIt expires in 10 minutes.\n\nIf you did not request this, ignore this email.\n\n— Pace (powered by elvyntra)`;
  const html = `
    <div style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:460px;margin:0 auto;padding:24px;background:#F8FAFC;color:#111827;border-radius:12px;">
      <div style="font-size:20px;font-weight:800;margin-bottom:2px;">pace<span style="color:#65A30D;">.</span></div>
      <div style="font-size:11px;font-weight:600;color:#64748B;margin-bottom:14px;">powered by elvyntra</div>
      <h2 style="font-size:17px;margin:0 0 10px;">${title}</h2>
      <p style="font-size:14px;color:#475569;margin:0 0 18px;">Use this 6-digit verification code within 10 minutes:</p>
      <div style="font-size:28px;font-weight:800;letter-spacing:6px;padding:14px 18px;background:#FFFFFF;border:1.5px solid #A3E635;border-radius:10px;text-align:center;color:#111827;">${code}</div>
      <p style="font-size:12px;color:#64748B;margin-top:18px;">If you did not request this code, you can safely ignore this email.</p>
    </div>
  `;
  return sendEmail({ to, subject: `${code} — ${title}`, text, html });
}
