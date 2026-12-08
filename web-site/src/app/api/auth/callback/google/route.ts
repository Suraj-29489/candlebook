import { NextRequest, NextResponse } from 'next/server';
import {
  DRIVE_FILE_SCOPE,
  formatMissingOAuthEnvMessage,
  getGoogleOAuthCredentials,
  getGoogleRedirectUri,
  getOriginFromRequest,
  isHttpsRequest,
  OAUTH_STATE_COOKIE,
  SESSION_COOKIE,
  setSessionCookie,
  StoredGoogleSession,
  unsealSession,
} from '@/lib/serverOAuthSession';

export async function GET(req: NextRequest) {
  const origin = getOriginFromRequest(req);
  const { clientId, clientSecret } = getGoogleOAuthCredentials();

  const errorParam = req.nextUrl.searchParams.get('error');
  if (errorParam) {
    return NextResponse.redirect(
      `${origin}/auth?oauth_error=${encodeURIComponent(errorParam)}`
    );
  }

  const code = req.nextUrl.searchParams.get('code');
  const returnedState = req.nextUrl.searchParams.get('state');
  const expectedState = req.cookies.get(OAUTH_STATE_COOKIE)?.value;

  if (!code || !returnedState || returnedState !== expectedState) {
    return NextResponse.redirect(
      `${origin}/auth?oauth_error=${encodeURIComponent(
        'Invalid or expired OAuth state. Please try signing in again.'
      )}`
    );
  }

  if (!clientId || !clientSecret) {
    return NextResponse.redirect(
      `${origin}/auth?oauth_error=${encodeURIComponent(
        formatMissingOAuthEnvMessage(clientId, clientSecret)
      )}`
    );
  }

  try {
    const redirectUri = getGoogleRedirectUri(req);
    const tokenBody = new URLSearchParams({
      code,
      client_id: clientId,
      client_secret: clientSecret,
      redirect_uri: redirectUri,
      grant_type: 'authorization_code',
    });

    const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: tokenBody.toString(),
    });

    const tokenData = (await tokenRes.json()) as {
      access_token?: string;
      refresh_token?: string;
      id_token?: string;
      expires_in?: number;
      scope?: string;
      error?: string;
      error_description?: string;
    };

    if (!tokenRes.ok || !tokenData.access_token) {
      const msg =
        tokenData.error_description ||
        tokenData.error ||
        'Token exchange with Google failed.';
      return NextResponse.redirect(
        `${origin}/auth?oauth_error=${encodeURIComponent(msg)}`
      );
    }

    const userRes = await fetch(
      'https://www.googleapis.com/oauth2/v3/userinfo',
      {
        headers: { Authorization: `Bearer ${tokenData.access_token}` },
      }
    );
    const userInfo = (
      userRes.ok ? await userRes.json() : {}
    ) as Record<string, unknown>;

    let idClaims: Record<string, unknown> = {};
    if (tokenData.id_token) {
      try {
        const parts = tokenData.id_token.split('.');
        if (parts.length >= 2) {
          idClaims = JSON.parse(
            Buffer.from(parts[1], 'base64url').toString('utf8')
          ) as Record<string, unknown>;
        }
      } catch {
        idClaims = {};
      }
    }

    const email =
      (typeof userInfo.email === 'string' && userInfo.email) ||
      (typeof idClaims.email === 'string' && idClaims.email) ||
      null;
    const name =
      (typeof userInfo.name === 'string' && userInfo.name) ||
      (typeof idClaims.name === 'string' && idClaims.name) ||
      null;
    const avatarUrl =
      (typeof userInfo.picture === 'string' && userInfo.picture) ||
      (typeof idClaims.picture === 'string' && idClaims.picture) ||
      null;
    const sub =
      (typeof userInfo.sub === 'string' && userInfo.sub) ||
      (typeof idClaims.sub === 'string' && idClaims.sub) ||
      email ||
      'google-user';

    const existing = unsealSession(
      req.cookies.get(SESSION_COOKIE)?.value,
      clientSecret
    );
    const grantedScope = tokenData.scope || '';
    const hasDriveScope = grantedScope.includes(DRIVE_FILE_SCOPE);

    const session: StoredGoogleSession = {
      sub,
      email,
      name,
      avatarUrl,
      accessToken: tokenData.access_token,
      refreshToken: tokenData.refresh_token || existing?.refreshToken || null,
      expiresAt:
        Date.now() +
        (typeof tokenData.expires_in === 'number'
          ? tokenData.expires_in
          : 3600) *
          1000,
      hasDriveScope,
    };

    const res = NextResponse.redirect(
      `${origin}/auth?connected=1&drive=${hasDriveScope ? '1' : '0'}`
    );
    res.cookies.delete(OAUTH_STATE_COOKIE);
    setSessionCookie(res, session, clientSecret, isHttpsRequest(req));
    return res;
  } catch (err) {
    return NextResponse.redirect(
      `${origin}/auth?oauth_error=${encodeURIComponent(
        err instanceof Error ? err.message : 'Google OAuth callback error'
      )}`
    );
  }
}
