'use client';

import React, { useRef, useState } from 'react';
import Link from 'next/link';
import {
  BookOpen,
  Check,
  Cloud,
  Download,
  FolderSync,
  LogIn,
  LogOut,
  RefreshCw,
  ShieldCheck,
  Tags,
  Upload,
} from 'lucide-react';
import { AppBrandIcon } from '@/components/AppBrandIcon';
import { AppShell } from '@/components/AppShell';
import { NotebookPageCard } from '@/components/PaperCanvas';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS, PAPER_THEME_CONFIG } from '@/lib/constants';
import { formatDateTimeShort } from '@/lib/dateUtils';
import {
  DriveRestoreConflictMode,
  isDriveWebOAuthConfigured,
} from '@/lib/googleDriveService';
import { PaperTheme, WritingFontFamily } from '@/types/journal';

export default function SettingsPage() {
  const {
    profile,
    isGuest,
    hasDrivePermission,
    preferences,
    syncNow,
    signOut,
    setPaperTheme,
    setDefaultMarginLine,
    setAutoSaveEnabled,
    setWritingTypography,
    setDriveAutoBackup,
    connectGoogleDrive,
    disconnectGoogleDrive,
    backupToDrive,
    restoreFromDrive,
    exportArchive,
    importArchive,
  } = useCandlebook();

  const [statusMessage, setStatusMessage] = useState<string | null>(null);
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const [showRestoreModal, setShowRestoreModal] = useState(false);
  const archiveInputRef = useRef<HTMLInputElement | null>(null);

  const driveMeta = preferences.driveMetadata;
  const driveReady = isDriveWebOAuthConfigured();

  const runAction = async (label: string, fn: () => Promise<void>) => {
    setBusyAction(label);
    setStatusMessage(null);
    try {
      await fn();
    } catch (err) {
      setStatusMessage(err instanceof Error ? err.message : String(err));
    } finally {
      setBusyAction(null);
    }
  };

  const handleExportArchive = async () => {
    await runAction('export', async () => {
      const json = await exportArchive();
      const blob = new Blob([json], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `candlebook-backup-${new Date().toISOString().slice(0, 10)}.candlebook.archive.v1.json`;
      a.click();
      URL.revokeObjectURL(url);
      setStatusMessage('Downloaded self-contained Candlebook JSON archive.');
    });
  };

  const handleImportFile = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    await runAction('import', async () => {
      const text = await file.text();
      const res = await importArchive(text);
      setStatusMessage(
        `Imported ${res.entriesImported} entries, ${res.tagsImported} tags, and ${res.imagesImported} screenshots.`
      );
    });
  };

  return (
    <AppShell>
      <div className="mx-auto max-w-[920px] px-4 py-6 sm:px-7">
        <header className="mb-6">
          <h1 className="font-serif-editorial text-2xl font-bold text-[#432815] sm:text-3xl">
            Settings
          </h1>
          <p className="mt-0.5 text-sm text-[#8C6B51]">
            Paper stationery preferences, Google Drive cloud sync, and personal
            notebook backups
          </p>
        </header>

        {statusMessage && (
          <div className="mb-5 rounded-xl border border-[#D6BE9F] bg-[#FFF9F0] px-4 py-3 text-sm font-medium text-[#432815] shadow-sm">
            {statusMessage}
          </div>
        )}

        <div className="space-y-5">
          {/* 1. Profile Card */}
          <NotebookPageCard className="p-5 sm:p-6">
            <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
              Profile
            </h2>
            <div className="mt-4 flex flex-wrap items-center justify-between gap-4">
              <div className="flex items-center gap-3.5">
                {profile.avatarUrl ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={profile.avatarUrl}
                    alt={profile.displayName || 'Profile'}
                    className="h-12 w-12 rounded-full border border-[#D6BE9F] object-cover"
                  />
                ) : (
                  <div className="flex h-12 w-12 items-center justify-center rounded-full border border-[#D6BE9F] bg-[#E9D6BD] text-lg font-bold text-[#704628]">
                    {(profile.displayName || 'L').slice(0, 1).toUpperCase()}
                  </div>
                )}
                <div>
                  <p className="text-base font-bold text-[#432815]">
                    {isGuest
                      ? 'Local Notebook (Offline)'
                      : profile.displayName || 'Candlebook Author'}
                  </p>
                  <p className="text-xs text-[#8C6B51]">
                    {isGuest
                      ? 'Saved in browser IndexedDB on this device'
                      : profile.email || 'Signed in with Google'}
                  </p>
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-2">
                {isGuest ? (
                  <Link
                    href="/auth"
                    className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-4 py-2 text-xs font-semibold text-[#FFF9F0] hover:bg-[#5D3920]"
                  >
                    <LogIn className="h-3.5 w-3.5" />
                    <span>Sign In with Google</span>
                  </Link>
                ) : (
                  <>
                    <button
                      type="button"
                      disabled={Boolean(busyAction)}
                      onClick={() =>
                        void runAction('sync', async () => {
                          await syncNow(true);
                          setStatusMessage('Synced with Google Drive.');
                        })
                      }
                      className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] px-3.5 py-2 text-xs font-semibold text-[#704628] hover:bg-[#E2CAAB]"
                    >
                      <RefreshCw
                        className={`h-3.5 w-3.5 ${
                          busyAction === 'sync' ? 'animate-spin' : ''
                        }`}
                      />
                      <span>
                        {hasDrivePermission
                          ? 'Sync with Drive'
                          : 'Grant Drive Access'}
                      </span>
                    </button>
                    <button
                      type="button"
                      onClick={() => void signOut()}
                      className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] px-3.5 py-2 text-xs font-semibold text-[#A64B3A] hover:bg-[#A64B3A]/10"
                    >
                      <LogOut className="h-3.5 w-3.5" />
                      <span>Sign Out</span>
                    </button>
                  </>
                )}
              </div>
            </div>
          </NotebookPageCard>

          {/* 2. Cloud Storage — Google Drive */}
          <NotebookPageCard className="p-5 sm:p-6">
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div>
                <div className="flex items-center gap-2">
                  <Cloud className="h-5 w-5 text-[#704628]" />
                  <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                    Cloud Storage — Google Drive
                  </h2>
                </div>
                <p className="mt-1 text-xs text-[#8C6B51]">
                  Candlebook stores your journal pages, PNG chart screenshots,
                  tags, and settings directly inside{' '}
                  <code>Candlebook/&lt;Year&gt;/&lt;Month&gt;/</code> in your
                  own Google Drive (<code>drive.file</code>).
                </p>
              </div>

              {hasDrivePermission ? (
                <button
                  type="button"
                  onClick={() => void disconnectGoogleDrive()}
                  className="rounded-xl border border-[#D6BE9F] px-3 py-1.5 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
                >
                  Pause Drive Sync
                </button>
              ) : (
                <button
                  type="button"
                  disabled={!driveReady || Boolean(busyAction)}
                  onClick={() =>
                    void runAction('connect-drive', async () => {
                      const token = await connectGoogleDrive();
                      setStatusMessage(
                        `Connected Google Drive (${token.email || 'authorized'}) and synced.`
                      );
                    })
                  }
                  className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-4 py-2 text-xs font-semibold text-[#FFF9F0] hover:bg-[#5D3920] disabled:opacity-50"
                >
                  <ShieldCheck className="h-3.5 w-3.5" />
                  <span>Allow Google Drive Access</span>
                </button>
              )}
            </div>

            {!driveReady && (
              <p className="mt-3 rounded-lg bg-[#F4E9D9] px-3 py-2 text-xs text-[#8C6B51]">
                Set <code>NEXT_PUBLIC_GOOGLE_WEB_CLIENT_ID</code> in{' '}
                <code>web-site/.env.local</code> to enable browser Google
                Sign-In &amp; Google Drive storage. You can still export &amp;
                import local JSON archives anytime below.
              </p>
            )}

            {driveMeta.connectedEmail && (
              <div className="mt-3 rounded-xl border border-[#E1CCB0] bg-[#F4E9D9]/55 p-3 text-xs text-[#68472E]">
                Google Drive account: <strong>{driveMeta.connectedEmail}</strong>
                {driveMeta.lastBackupAt && (
                  <span className="ml-2 text-[#8C6B51]">
                    • Last synced: {formatDateTimeShort(driveMeta.lastBackupAt)}
                  </span>
                )}
              </div>
            )}

            <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-[#E1CCB0] pt-4">
              <label className="flex items-center gap-2.5 text-sm font-medium text-[#432815]">
                <input
                  type="checkbox"
                  checked={driveMeta.autoBackupEnabled}
                  onChange={(e) => void setDriveAutoBackup(e.target.checked)}
                  className="h-4 w-4 accent-[#704628]"
                />
                <span>Auto-sync saved pages to Google Drive</span>
              </label>

              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  disabled={!driveReady || Boolean(busyAction)}
                  onClick={() =>
                    void runAction('backup', async () => {
                      const s = await backupToDrive();
                      setStatusMessage(
                        `Backed up ${s.entriesBackedUp} entries and ${s.imagesBackedUp} screenshots to Google Drive.`
                      );
                    })
                  }
                  className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-3.5 py-2 text-xs font-semibold text-[#FFF9F0] hover:bg-[#5D3920] disabled:opacity-50"
                >
                  <FolderSync className="h-3.5 w-3.5" />
                  <span>
                    {busyAction === 'backup' ? 'Backing Up...' : 'Back Up Now'}
                  </span>
                </button>

                <button
                  type="button"
                  disabled={!driveReady || Boolean(busyAction)}
                  onClick={() => setShowRestoreModal(true)}
                  className="rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] px-3.5 py-2 text-xs font-semibold text-[#704628] hover:bg-[#E2CAAB] disabled:opacity-50"
                >
                  Restore from Drive
                </button>

                <button
                  type="button"
                  disabled={Boolean(busyAction)}
                  onClick={() => void handleExportArchive()}
                  className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] px-3.5 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
                >
                  <Download className="h-3.5 w-3.5" />
                  <span>Export JSON Archive</span>
                </button>

                <button
                  type="button"
                  disabled={Boolean(busyAction)}
                  onClick={() => archiveInputRef.current?.click()}
                  className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] px-3.5 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
                >
                  <Upload className="h-3.5 w-3.5" />
                  <span>Import JSON Archive</span>
                </button>

                <input
                  ref={archiveInputRef}
                  type="file"
                  accept="application/json,.json"
                  onChange={handleImportFile}
                  className="hidden"
                />
              </div>
            </div>

            {driveMeta.history.length > 0 && (
              <div className="mt-4 border-t border-[#E1CCB0] pt-3">
                <p className="mb-2 text-xs font-bold text-[#8C6B51]">
                  Recent Backup History
                </p>
                <div className="space-y-1.5">
                  {driveMeta.history.slice(0, 4).map((h, idx) => (
                    <div
                      key={`${h.backedUpAt}-${idx}`}
                      className="flex items-center justify-between text-xs text-[#68472E]"
                    >
                      <span>{h.status}</span>
                      <span className="text-[#8C6B51]">
                        {formatDateTimeShort(h.backedUpAt)}
                      </span>
                    </div>
                  ))}
                </div>
              </div>
            )}
          </NotebookPageCard>

          {/* 3. Preferences */}
          <NotebookPageCard className="p-5 sm:p-6">
            <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
              Preferences
            </h2>

            {/* Paper Theme */}
            <div className="mt-4">
              <p className="text-xs font-bold uppercase tracking-wider text-[#8C6B51]">
                Paper Theme
              </p>
              <div className="mt-2.5 grid grid-cols-1 gap-3 sm:grid-cols-3">
                {(Object.keys(PAPER_THEME_CONFIG) as PaperTheme[]).map(
                  (key) => {
                    const cfg = PAPER_THEME_CONFIG[key];
                    const selected = preferences.themePaperTone === key;
                    return (
                      <button
                        key={key}
                        type="button"
                        onClick={() => void setPaperTheme(key)}
                        style={{ backgroundColor: cfg.card }}
                        className={`flex flex-col items-start rounded-xl border p-3.5 text-left transition ${
                          selected
                            ? 'border-[#704628] ring-2 ring-[#704628]/25'
                            : 'border-[#D6BE9F] hover:border-[#8C6B51]'
                        }`}
                      >
                        <div className="flex w-full items-center justify-between">
                          <span className="text-sm font-bold text-[#432815]">
                            {cfg.label}
                          </span>
                          {selected && (
                            <Check className="h-4 w-4 text-[#704628]" />
                          )}
                        </div>
                        <span className="mt-1 text-[11px] text-[#8C6B51]">
                          {cfg.description}
                        </span>
                      </button>
                    );
                  }
                )}
              </div>
            </div>

            {/* Toggles & Writing Typography */}
            <div className="mt-5 space-y-4 border-t border-[#E1CCB0] pt-5">
              <div className="flex items-center justify-between gap-4">
                <div>
                  <p className="text-sm font-semibold text-[#432815]">
                    Left Margin Rule
                  </p>
                  <p className="text-xs text-[#8C6B51]">
                    Show vertical red margin line on new journal sheets
                  </p>
                </div>
                <input
                  type="checkbox"
                  checked={preferences.defaultMarginLine}
                  onChange={(e) =>
                    void setDefaultMarginLine(e.target.checked)
                  }
                  className="h-4 w-4 accent-[#704628]"
                />
              </div>

              <div className="flex items-center justify-between gap-4">
                <div>
                  <p className="text-sm font-semibold text-[#432815]">
                    Auto-Save Pages
                  </p>
                  <p className="text-xs text-[#8C6B51]">
                    Automatically save edits shortly after you pause typing
                  </p>
                </div>
                <input
                  type="checkbox"
                  checked={preferences.autoSaveEnabled}
                  onChange={(e) => void setAutoSaveEnabled(e.target.checked)}
                  className="h-4 w-4 accent-[#704628]"
                />
              </div>

              <div className="flex flex-wrap items-center justify-between gap-4 border-t border-[#E1CCB0] pt-4">
                <div>
                  <p className="text-sm font-semibold text-[#432815]">
                    Writing Typography
                  </p>
                  <p className="text-xs text-[#8C6B51]">
                    Clean Sans or Editorial Serif ({preferences.writingFontSize}
                    pt)
                  </p>
                </div>

                <div className="flex flex-wrap items-center gap-3">
                  <div className="inline-flex rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] p-0.5">
                    {(
                      [
                        { key: 'sans', label: 'Clean Sans' },
                        { key: 'serif', label: 'Editorial Serif' },
                      ] as { key: WritingFontFamily; label: string }[]
                    ).map((opt) => (
                      <button
                        key={opt.key}
                        type="button"
                        onClick={() =>
                          void setWritingTypography({ fontFamily: opt.key })
                        }
                        className={`rounded-lg px-3 py-1 text-xs font-semibold ${
                          preferences.writingFontFamily === opt.key
                            ? 'bg-[#704628] text-[#FFF9F0]'
                            : 'text-[#68472E]'
                        }`}
                      >
                        {opt.label}
                      </button>
                    ))}
                  </div>

                  <input
                    type="range"
                    aria-label="Writing font size"
                    min={14}
                    max={18}
                    step={0.5}
                    value={preferences.writingFontSize}
                    onChange={(e) =>
                      void setWritingTypography({
                        fontSize: Number(e.target.value),
                      })
                    }
                    className="w-28 accent-[#704628]"
                  />
                </div>
              </div>

              <div className="flex flex-wrap gap-2.5 border-t border-[#E1CCB0] pt-4">
                <Link
                  href="/tags"
                  className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] px-3.5 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
                >
                  <Tags className="h-3.5 w-3.5" />
                  <span>Manage Tags</span>
                </Link>
                <Link
                  href="/entries"
                  className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] px-3.5 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
                >
                  <BookOpen className="h-3.5 w-3.5" />
                  <span>All Journal Entries</span>
                </Link>
              </div>
            </div>
          </NotebookPageCard>

          {/* 4. About Candlebook */}
          <NotebookPageCard className="flex items-center gap-4 p-5 sm:p-6">
            <AppBrandIcon size={48} />
            <div>
              <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                {APP_CONSTANTS.productName}
              </h2>
              <p className="text-xs text-[#8C6B51]">
                Version {APP_CONSTANTS.appVersion} • {APP_CONSTANTS.tagline}
              </p>
            </div>
          </NotebookPageCard>
        </div>
      </div>

      {/* Restore Mode Modal */}
      {showRestoreModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-[#432815]/50 p-4">
          <NotebookPageCard className="w-full max-w-md p-6">
            <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
              Restore from Google Drive
            </h2>
            <p className="mt-1.5 text-xs text-[#8C6B51]">
              Choose how existing journal pages on this browser should be
              handled if Drive also contains that date:
            </p>
            <div className="mt-4 space-y-2.5">
              {(
                [
                  {
                    mode: 'skipExisting',
                    title: 'Skip Existing Local Pages (Recommended)',
                    desc: 'Imports only missing pages and keeps everything already on this device untouched.',
                  },
                  {
                    mode: 'preserveLocalMarkConflict',
                    title: 'Preserve Both & Review Conflicts',
                    desc: 'Marks matching dates for side-by-side comparison in the editor.',
                  },
                ] as {
                  mode: DriveRestoreConflictMode;
                  title: string;
                  desc: string;
                }[]
              ).map((item) => (
                <button
                  key={item.mode}
                  type="button"
                  onClick={() => {
                    setShowRestoreModal(false);
                    void runAction('restore', async () => {
                      const res = await restoreFromDrive(item.mode);
                      setStatusMessage(
                        `Restored ${res.restoredEntries} entries, ${res.restoredTags} tags, ${res.restoredImages} images (${res.conflictsCreated} marked for review).`
                      );
                    });
                  }}
                  className="block w-full rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/60 p-3.5 text-left transition hover:bg-[#F0E1CC]"
                >
                  <p className="text-xs font-bold text-[#432815]">
                    {item.title}
                  </p>
                  <p className="mt-1 text-[11.5px] text-[#8C6B51]">
                    {item.desc}
                  </p>
                </button>
              ))}
            </div>
            <div className="mt-4 flex justify-end">
              <button
                type="button"
                onClick={() => setShowRestoreModal(false)}
                className="rounded-xl border border-[#D6BE9F] px-4 py-2 text-xs font-semibold text-[#68472E]"
              >
                Cancel
              </button>
            </div>
          </NotebookPageCard>
        </div>
      )}
    </AppShell>
  );
}
