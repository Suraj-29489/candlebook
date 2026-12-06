'use client';

import React, { Suspense, useMemo, useState } from 'react';
import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import {
  ArrowLeft,
  CheckCircle2,
  Cloud,
  Lock,
  LogOut,
  NotebookPen,
  RefreshCw,
  ShieldCheck,
} from 'lucide-react';
import { AppBrandIcon } from '@/components/AppBrandIcon';
import { NotebookPageCard, PaperBackground } from '@/components/PaperCanvas';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS } from '@/lib/constants';

function AuthView() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const oauthError = searchParams.get('oauth_error');
  const connectedParam = searchParams.get('connected');
  const driveParam = searchParams.get('drive');

  const {
    profile,
    isSignedIn,
    isGoogleAuthReady,
    hasDrivePermission,
    syncState,
    signInWithGoogle,
    grantDriveAccess,
    syncNow,
    signOut,
    continueOffline,
  } = useCandlebook();

  const [isLoading, setIsLoading] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);

  const displayError = errorMsg || oauthError;
  const displayStatus = useMemo(() => {
    if (statusMsg) return statusMsg;
    if (connectedParam === '1') {
      return driveParam === '1'
        ? 'Signed in with Google and connected to your Google Drive Candlebook folder.'
        : 'Signed in! Now grant Google Drive access below so your notebook backs up to the cloud.';
    }
    return null;
  }, [connectedParam, driveParam, statusMsg]);

  const handleGoogleSignIn = async () => {
    setIsLoading(true);
    setErrorMsg(null);
    setStatusMsg(null);
    const res = await signInWithGoogle();
    if (res.error) {
      setErrorMsg(res.error);
      setIsLoading(false);
    }
  };

  const handleGrantDrive = async () => {
    setIsLoading(true);
    setErrorMsg(null);
    try {
      await grantDriveAccess();
      setStatusMsg('Google Drive access granted! Notebook synced to cloud.');
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : String(err));
    } finally {
      setIsLoading(false);
    }
  };

  return (
    <PaperBackground className="flex min-h-screen items-center justify-center p-4 sm:p-6">
      <main className="w-full max-w-[480px]">
        <div className="mb-4">
          <Link
            href="/calendar"
            className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#704628] hover:underline"
          >
            <ArrowLeft className="h-3.5 w-3.5" />
            <span>Back to Journal</span>
          </Link>
        </div>

        <NotebookPageCard className="p-6 sm:p-8">
          <div className="flex flex-col items-center text-center">
            <AppBrandIcon size={72} className="rounded-[18px]" />
            <h1 className="font-serif-editorial mt-4 text-3xl font-bold text-[#432815]">
              {APP_CONSTANTS.productName}
            </h1>
            <p className="mt-1 text-sm text-[#8C6B51]">
              {APP_CONSTANTS.tagline}
            </p>
          </div>

          {displayError && (
            <div className="mt-5 rounded-xl border border-[#A64B3A]/40 bg-[#A64B3A]/10 px-3.5 py-2.5 text-xs font-medium text-[#A64B3A]">
              {displayError}
            </div>
          )}

          {displayStatus && (
            <div className="mt-5 rounded-xl border border-[#5D6F4B]/35 bg-[#5D6F4B]/10 px-3.5 py-2.5 text-xs font-medium text-[#495A3A]">
              {displayStatus}
            </div>
          )}

          {isSignedIn ? (
            <div className="mt-6 space-y-5">
              <div className="flex items-center gap-3 rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/65 p-4">
                {profile.avatarUrl ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={profile.avatarUrl}
                    alt={profile.displayName || 'Google User'}
                    className="h-11 w-11 rounded-full border border-[#D6BE9F] object-cover"
                  />
                ) : (
                  <div className="flex h-11 w-11 items-center justify-center rounded-full bg-[#704628]/15 text-base font-bold text-[#704628]">
                    {(profile.displayName || 'G').slice(0, 1).toUpperCase()}
                  </div>
                )}
                <div className="min-w-0 flex-1">
                  <p className="truncate text-sm font-bold text-[#432815]">
                    {profile.displayName || 'Google Account'}
                  </p>
                  {profile.email && (
                    <p className="truncate text-xs text-[#68472E]">
                      {profile.email}
                    </p>
                  )}
                </div>
              </div>

              {!hasDrivePermission ? (
                <div className="space-y-3 rounded-xl border border-[#B57C36]/45 bg-[#F6DF9F]/35 p-4">
                  <div className="flex items-start gap-2.5">
                    <Cloud className="mt-0.5 h-5 w-5 shrink-0 text-[#704628]" />
                    <div>
                      <p className="text-sm font-bold text-[#432815]">
                        Grant Google Drive Storage Access
                      </p>
                      <p className="mt-1 text-xs leading-relaxed text-[#68472E]">
                        Allow Candlebook to access only the{' '}
                        <code>Candlebook/</code> folder in your Google Drive so
                        journal entries, tags, screenshots, and preferences
                        store and sync in the cloud.
                      </p>
                    </div>
                  </div>
                  <button
                    type="button"
                    disabled={isLoading}
                    onClick={() => void handleGrantDrive()}
                    className="flex w-full items-center justify-center gap-2 rounded-xl bg-[#704628] px-4 py-2.5 text-sm font-semibold text-[#FFF9F0] hover:bg-[#5D3920] disabled:opacity-50"
                  >
                    <ShieldCheck className="h-4 w-4" />
                    <span>
                      {isLoading
                        ? 'Authorizing Google Drive...'
                        : 'Allow Google Drive Access'}
                    </span>
                  </button>
                </div>
              ) : (
                <div className="rounded-xl border border-[#5D6F4B]/35 bg-[#5D6F4B]/10 p-4 text-center">
                  <CheckCircle2 className="mx-auto h-7 w-7 text-[#5D6F4B]" />
                  <p className="mt-2 text-sm font-bold text-[#432815]">
                    Google Drive Cloud Storage Active
                  </p>
                  <p className="mt-0.5 text-xs text-[#68472E]">
                    Pages and chart screenshots automatically sync to your{' '}
                    <code>Candlebook/</code> Drive folder.
                  </p>
                </div>
              )}

              <div className="space-y-2.5">
                {hasDrivePermission && (
                  <button
                    type="button"
                    disabled={syncState === 'syncing'}
                    onClick={() => void syncNow(true)}
                    className="flex w-full items-center justify-center gap-2 rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] px-4 py-2.5 text-sm font-semibold text-[#704628] hover:bg-[#E2CAAB]"
                  >
                    <RefreshCw
                      className={`h-4 w-4 ${
                        syncState === 'syncing' ? 'animate-spin' : ''
                      }`}
                    />
                    <span>
                      {syncState === 'syncing'
                        ? 'Syncing with Google Drive...'
                        : 'Sync with Google Drive Now'}
                    </span>
                  </button>
                )}

                <button
                  type="button"
                  onClick={() => router.push('/calendar')}
                  className="w-full rounded-xl bg-[#704628] px-4 py-3 text-sm font-semibold text-[#FFF9F0] hover:bg-[#5D3920]"
                >
                  Return to Journal
                </button>
                <button
                  type="button"
                  onClick={() => void signOut()}
                  className="flex w-full items-center justify-center gap-2 rounded-xl border border-[#D6BE9F] px-4 py-2.5 text-sm font-semibold text-[#A64B3A] hover:bg-[#A64B3A]/10"
                >
                  <LogOut className="h-4 w-4" />
                  <span>Sign Out</span>
                </button>
              </div>
            </div>
          ) : (
            <div className="mt-6 space-y-4">
              <button
                type="button"
                disabled={isLoading}
                onClick={() => void handleGoogleSignIn()}
                className="flex w-full items-center justify-center gap-2.5 rounded-xl bg-[#704628] px-4 py-3 text-sm font-semibold text-[#FFF9F0] shadow-sm transition hover:bg-[#5D3920] disabled:opacity-50"
              >
                <svg className="h-4 w-4" viewBox="0 0 24 24" aria-hidden="true">
                  <path
                    fill="currentColor"
                    d="M21.35 11.1h-9.17v2.98h5.27c-.45 2.38-2.49 3.92-5.27 3.92a6 6 0 1 1 0-12c1.54 0 2.93.58 4 1.52l2.24-2.24A9 9 0 1 0 12.18 21c4.97 0 9.17-3.42 9.17-9 0-.31-.03-.6-.08-.9Z"
                  />
                </svg>
                <span>
                  {isLoading
                    ? 'Redirecting to Google...'
                    : 'Continue with Google'}
                </span>
              </button>

              {!isGoogleAuthReady && (
                <div className="rounded-xl border border-[#B57C36]/45 bg-[#F6DF9F]/35 px-3.5 py-2.5 text-xs text-[#68472E]">
                  Set <code>NEXT_PUBLIC_GOOGLE_WEB_CLIENT_ID</code> and{' '}
                  <code>GOOGLE_CLIENT_SECRET</code> in{' '}
                  <code>web-site/.env.local</code> to enable Google Sign-In
                  &amp; Drive storage.
                </div>
              )}

              <div className="rounded-xl border border-[#E1CCB0] bg-[#F4E9D9]/70 p-3.5 text-xs text-[#68472E]">
                <div className="flex items-center gap-1.5 font-bold text-[#432815]">
                  <Lock className="h-3.5 w-3.5 text-[#704628]" />
                  <span>Private Google Drive Cloud Storage</span>
                </div>
                <p className="mt-1 leading-relaxed text-[#8C6B51]">
                  After signing in, Candlebook asks for permission to store
                  your journal entries, screenshots, tags, and preferences
                  inside your own Google Drive (<code>drive.file</code> — only
                  files created by Candlebook).
                </p>
              </div>

              <button
                type="button"
                onClick={() => {
                  continueOffline();
                  router.push('/calendar');
                }}
                className="flex w-full items-center justify-center gap-2 rounded-xl border border-[#D6BE9F] bg-transparent px-4 py-2.5 text-sm font-semibold text-[#68472E] transition hover:bg-[#F0E1CC]"
              >
                <NotebookPen className="h-4 w-4" />
                <span>Continue Offline (Local Notebook)</span>
              </button>
            </div>
          )}
        </NotebookPageCard>
      </main>
    </PaperBackground>
  );
}

export default function AuthPage() {
  return (
    <Suspense
      fallback={
        <div className="flex min-h-screen items-center justify-center bg-[#F4E9D9] text-sm text-[#8C6B51]">
          Loading sign-in...
        </div>
      }
    >
      <AuthView />
    </Suspense>
  );
}
