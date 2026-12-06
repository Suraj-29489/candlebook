import crypto from 'crypto';
import { NextRequest, NextResponse } from 'next/server';

export const OAUTH_STATE_COOKIE = 'cb_oauth_state';
export const SESSION_COOKIE = 'cb_google_session';
export const DRIVE_FILE_SCOPE = 'https://www.googleapis.com/auth/drive.file';
export const GOOGLE_OAUTH_SCOPES = [
  'openid',
  'email',
  'profile',
  DRIVE_FILE_SCOPE,
].join(' ');

export interface StoredGoogleSession {
  sub: string;
  email: string | null;
  name: string | null;
  avatarUrl: string | null;
  accessToken: string;
  refreshToken: string | null;
  expiresAt: number;
  hasDriveScope: boolean;
}

export function getGoogleOAuthCredentials(): {
  clientId: string;
  clientSecret: string;
} {
  return {
    clientId:
      process.env.NEXT_PUBLIC_GOOGLE_WEB_CLIENT_ID?.trim() ||
      process.env.GOOGLE_WEB_CLIENT_ID?.trim() ||
      process.env.GOOGLE_CLIENT_ID?.trim() ||
      '',
    clientSecret:
      process.env.GOOGLE_CLIENT_SECRET?.trim() ||
      process.env.GOOGLE_OAUTH_CLIENT_SECRET?.trim() ||
      '',
  };
}

export function formatMissingOAuthEnvMessage(
  clientId: string,
  clientSecret: string
): string {
  const missing: string[] = [];
  if (!clientId) missing.push('NEXT_PUBLIC_GOOGLE_WEB_CLIENT_ID');
  if (!clientSecret) missing.push('GOOGLE_CLIENT_SECRET');
  const varsList = missing.join(' and ');
  if (process.env.VERCEL === '1') {
    return `Missing ${varsList} in Vercel Project Settings → Environment Variables (enable for Production & Preview, then Redeploy).`;
  }
  return `Missing ${varsList} in web-site/.env.local.`;
}

export function getOriginFromRequest(req: NextRequest): string {
  const rawHost =
    req.headers.get('x-forwarded-host') ||
    req.headers.get('host') ||
    'localhost:3000';
  const host = rawHost.split(',')[0].trim();
  const rawProto =
    req.headers.get('x-forwarded-proto') ||
    (host.startsWith('localhost') || host.startsWith('127.0.0.1')
      ? 'http'
      : 'https');
  const proto = rawProto.split(',')[0].trim();
  return `${proto}://${host}`;
}

export function isHttpsRequest(req: NextRequest): boolean {
  return getOriginFromRequest(req).startsWith('https://');
}

export function getGoogleRedirectUri(req: NextRequest): string {
  const explicit = process.env.GOOGLE_OAUTH_REDIRECT_URI?.trim();
  if (explicit) return explicit;
  return `${getOriginFromRequest(req)}/api/auth/callback/google`;
}

function deriveAesKey(secret: string): Buffer {
  return crypto
    .createHash('sha256')
    .update(`candlebook-session:${secret}`)
    .digest();
}

export function sealSession(
  payload: StoredGoogleSession,
  secret: string
): string {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv(
    'aes-256-gcm',
    deriveAesKey(secret),
    iv
  );
  const json = Buffer.from(JSON.stringify(payload), 'utf8');
  const encrypted = Buffer.concat([cipher.update(json), cipher.final()]);
  const tag = cipher.getAuthTag();
  return Buffer.concat([iv, tag, encrypted]).toString('base64url');
}

export function unsealSession(
  token: string | undefined,
  secret: string
): StoredGoogleSession | null {
  if (!token || !secret) return null;
  try {
    const raw = Buffer.from(token, 'base64url');
    if (raw.length < 28) return null;
    const iv = raw.subarray(0, 12);
    const tag = raw.subarray(12, 28);
    const ciphertext = raw.subarray(28);
    const decipher = crypto.createDecipheriv(
      'aes-256-gcm',
      deriveAesKey(secret),
      iv
    );
    decipher.setAuthTag(tag);
    const decrypted = Buffer.concat([
      decipher.update(ciphertext),
      decipher.final(),
    ]);
    return JSON.parse(decrypted.toString('utf8')) as StoredGoogleSession;
  } catch {
    return null;
  }
}

export function setSessionCookie(
  res: NextResponse,
  session: StoredGoogleSession,
  secret: string,
  secure = false
): void {
  const sealed = sealSession(session, secret);
  res.cookies.set(SESSION_COOKIE, sealed, {
    httpOnly: true,
    sameSite: 'lax',
    secure,
    path: '/',
    maxAge: 60 * 60 * 24 * 30, // 30 days persistent login
  });
}

export function clearSessionCookie(res: NextResponse, secure = false): void {
  res.cookies.set(SESSION_COOKIE, '', {
    httpOnly: true,
    sameSite: 'lax',
    secure,
    path: '/',
    maxAge: 0,
  });
}

export async function refreshGoogleAccessToken(
  session: StoredGoogleSession,
  clientId: string,
  clientSecret: string
): Promise<StoredGoogleSession | null> {
  if (!session.refreshToken) return null;
  const body = new URLSearchParams({
    client_id: clientId,
    client_secret: clientSecret,
    refresh_token: session.refreshToken,
    grant_type: 'refresh_token',
  });
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: body.toString(),
  });
  if (!res.ok) return null;
  const data = (await res.json()) as {
    access_token?: string;
    expires_in?: number;
    scope?: string;
  };
  if (!data.access_token) return null;

  const grantedScope = data.scope || '';
  return {
    ...session,
    accessToken: data.access_token,
    expiresAt:
      Date.now() +
      (typeof data.expires_in === 'number' ? data.expires_in : 3600) * 1000,
    hasDriveScope: grantedScope
      ? grantedScope.includes(DRIVE_FILE_SCOPE)
      : session.hasDriveScope,
  };
}
