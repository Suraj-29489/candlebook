import { NextRequest, NextResponse } from 'next/server';
import {
  clearSessionCookie,
  getGoogleOAuthCredentials,
  isHttpsRequest,
  refreshGoogleAccessToken,
  SESSION_COOKIE,
  setSessionCookie,
  unsealSession,
} from '@/lib/serverOAuthSession';

export async function GET(req: NextRequest) {
  const { clientId, clientSecret } = getGoogleOAuthCredentials();
  if (!clientId || !clientSecret) {
    return NextResponse.json({
      authenticated: false,
      configured: false,
    });
  }

  const rawCookie = req.cookies.get(SESSION_COOKIE)?.value;
  let session = unsealSession(rawCookie, clientSecret);
  if (!session) {
    return NextResponse.json({
      authenticated: false,
      configured: true,
    });
  }

  let updatedCookie = false;
  // Refresh automatically when token expires in <= 2 minutes
  if (Date.now() > session.expiresAt - 120_000) {
    const refreshed = await refreshGoogleAccessToken(
      session,
      clientId,
      clientSecret
    );
    if (!refreshed) {
      const res = NextResponse.json({
        authenticated: true,
        configured: true,
        needsReauth: true,
        profile: {
          id: `gdrive:${session.sub}`,
          displayName:
            session.name || session.email?.split('@')[0] || 'Candlebook Author',
          email: session.email,
          avatarUrl: session.avatarUrl,
        },
        accessToken: null,
        expiresAt: 0,
        hasDriveScope: false,
      });
      return res;
    }
    session = refreshed;
    updatedCookie = true;
  }

  // Backfill profile avatar/name if missing on existing sessions
  if (session.accessToken && (!session.avatarUrl || !session.name)) {
    try {
      const uRes = await fetch('https://www.googleapis.com/oauth2/v3/userinfo', {
        headers: { Authorization: `Bearer ${session.accessToken}` },
      });
      if (uRes.ok) {
        const u = (await uRes.json()) as Record<string, unknown>;
        const pic = typeof u.picture === 'string' ? u.picture : null;
        const n = typeof u.name === 'string' ? u.name : null;
        if ((pic && pic !== session.avatarUrl) || (n && !session.name)) {
          session = {
            ...session,
            avatarUrl: pic || session.avatarUrl,
            name: session.name || n,
          };
          updatedCookie = true;
        }
      }
    } catch {
      // ignore non-fatal userinfo backfill failure
    }
  }

  const res = NextResponse.json({
    authenticated: true,
    configured: true,
    needsReauth: false,
    profile: {
      id: `gdrive:${session.sub}`,
      displayName:
        session.name || session.email?.split('@')[0] || 'Candlebook Author',
      email: session.email,
      avatarUrl: session.avatarUrl,
    },
    accessToken: session.accessToken,
    expiresAt: session.expiresAt,
    hasDriveScope: session.hasDriveScope,
  });

  if (updatedCookie) {
    setSessionCookie(res, session, clientSecret, isHttpsRequest(req));
  }
  return res;
}

export async function DELETE(req: NextRequest) {
  const { clientSecret } = getGoogleOAuthCredentials();
  const session = unsealSession(
    req.cookies.get(SESSION_COOKIE)?.value,
    clientSecret
  );
  if (session?.accessToken) {
    void fetch(
      `https://oauth2.googleapis.com/revoke?token=${encodeURIComponent(
        session.accessToken
      )}`,
      { method: 'POST' }
    ).catch(() => undefined);
  }
  const res = NextResponse.json({ ok: true });
  clearSessionCookie(res, isHttpsRequest(req));
  return res;
}
