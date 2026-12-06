import crypto from 'crypto';
import { NextRequest, NextResponse } from 'next/server';
import {
  getGoogleOAuthCredentials,
  getGoogleRedirectUri,
  getOriginFromRequest,
  GOOGLE_OAUTH_SCOPES,
  isHttpsRequest,
  OAUTH_STATE_COOKIE,
} from '@/lib/serverOAuthSession';

export async function GET(req: NextRequest) {
  const { clientId, clientSecret } = getGoogleOAuthCredentials();
  const origin = getOriginFromRequest(req);

  if (!clientId || !clientSecret) {
    return NextResponse.redirect(
      `${origin}/auth?oauth_error=${encodeURIComponent(
        'Missing NEXT_PUBLIC_GOOGLE_WEB_CLIENT_ID or GOOGLE_CLIENT_SECRET in web-site/.env.local'
      )}`
    );
  }

  const state = crypto.randomBytes(24).toString('base64url');
  const redirectUri = getGoogleRedirectUri(req);

  const mode = req.nextUrl.searchParams.get('mode');
  const prompt = mode === 'drive' ? 'consent' : 'select_account consent';

  const authUrl = new URL('https://accounts.google.com/o/oauth2/v2/auth');
  authUrl.searchParams.set('client_id', clientId);
  authUrl.searchParams.set('redirect_uri', redirectUri);
  authUrl.searchParams.set('response_type', 'code');
  authUrl.searchParams.set('scope', GOOGLE_OAUTH_SCOPES);
  authUrl.searchParams.set('access_type', 'offline');
  authUrl.searchParams.set('include_granted_scopes', 'true');
  authUrl.searchParams.set('prompt', prompt);
  authUrl.searchParams.set('state', state);

  const res = NextResponse.redirect(authUrl.toString());
  res.cookies.set(OAUTH_STATE_COOKIE, state, {
    httpOnly: true,
    sameSite: 'lax',
    secure: isHttpsRequest(req),
    path: '/',
    maxAge: 600,
  });
  return res;
}
