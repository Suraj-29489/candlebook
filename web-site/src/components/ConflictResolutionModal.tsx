'use client';

import React from 'react';
import { AlertTriangle, GitMerge } from 'lucide-react';
import {
  formatIstDateTime,
  formatShortDate,
  fromDateKey,
} from '@/lib/dateUtils';
import { inspectEntryContent } from '@/lib/syncConflict';
import {
  ConflictChoice,
  ConflictRemoteVersion,
  JournalEntry,
} from '@/types/journal';

export function ConflictResolutionModal({
  localEntry,
  remoteVersion,
  onResolve,
  onClose,
}: {
  localEntry: JournalEntry;
  remoteVersion: ConflictRemoteVersion;
  onResolve: (choice: ConflictChoice) => void;
  onClose: () => void;
}) {
  const dateObj = fromDateKey(localEntry.entryDateKey);
  const localStats = inspectEntryContent({
    title: localEntry.title,
    contentJson: localEntry.contentJson,
    plainText: localEntry.plainText,
  });
  const remoteStats = inspectEntryContent({
    title: remoteVersion.title,
    contentJson: remoteVersion.contentJson,
    plainText: remoteVersion.plainText,
  });

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-[#432815]/50 p-4 backdrop-blur-[1px]">
      <div className="cb-notebook-card max-h-[90vh] w-full max-w-2xl overflow-y-auto bg-[#FFF9F0] p-6">
        <div className="flex items-start gap-2.5">
          <AlertTriangle className="mt-0.5 h-6 w-6 shrink-0 text-[#A64B3A]" />
          <div>
            <h2 className="font-serif-editorial text-xl font-bold text-[#432815]">
              Resolve Conflict for {formatShortDate(dateObj)}
            </h2>
            <p className="mt-1 text-sm text-[#8C6B51]">
              Both this device and Google Drive contain different non-empty edits.
              Choose which version to keep or merge both without losing any notes or charts.
            </p>
          </div>
        </div>

        <div className="mt-5 space-y-3">
          <VersionBox
            label="This Device (Local)"
            timestamp={formatIstDateTime(localEntry.updatedAt)}
            title={localEntry.title.trim() || formatShortDate(dateObj)}
            wordCount={localStats.wordCount}
            imageCount={localStats.imageCount}
            excerpt={localStats.previewSnippet}
          />
          <VersionBox
            label="Cloud Version (Google Drive)"
            timestamp={formatIstDateTime(remoteVersion.updatedAt)}
            title={remoteVersion.title.trim() || formatShortDate(dateObj)}
            wordCount={remoteStats.wordCount}
            imageCount={remoteStats.imageCount}
            excerpt={remoteStats.previewSnippet}
          />
        </div>

        <div className="mt-5 flex flex-wrap items-center justify-end gap-2.5">
          <button
            type="button"
            onClick={onClose}
            className="rounded-xl border border-[#D6BE9F] px-3.5 py-2 text-xs font-semibold text-[#8C6B51] hover:bg-[#F0E1CC]"
          >
            Decide Later
          </button>
          <button
            type="button"
            onClick={() => onResolve('keepRemote')}
            className="rounded-xl border border-[#D6BE9F] px-4 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
          >
            Keep Cloud Version
          </button>
          <button
            type="button"
            onClick={() => onResolve('keepLocal')}
            className="rounded-xl border border-[#D6BE9F] px-4 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
          >
            Keep This Device
          </button>
          <button
            type="button"
            onClick={() => onResolve('mergeBoth')}
            className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-4 py-2 text-xs font-semibold text-[#FFF9F0] hover:bg-[#5D3920]"
          >
            <GitMerge className="h-4 w-4" />
            <span>Merge Both</span>
          </button>
        </div>
      </div>
    </div>
  );
}

function VersionBox({
  label,
  timestamp,
  title,
  wordCount,
  imageCount,
  excerpt,
}: {
  label: string;
  timestamp: string;
  title: string;
  wordCount: number;
  imageCount: number;
  excerpt: string;
}) {
  return (
    <div className="rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] p-3.5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="text-xs font-bold text-[#704628]">{label}</span>
        <span className="text-[11px] text-[#8C6B51]">{timestamp}</span>
      </div>
      <div className="mt-1.5 flex items-center justify-between gap-2">
        <p className="font-serif-editorial text-base font-semibold text-[#432815]">
          {title}
        </p>
        <span className="shrink-0 rounded-md border border-[#D6BE9F] bg-[#FFF9F0] px-2 py-0.5 text-[11px] font-medium text-[#8C6B51]">
          {wordCount} words · {imageCount} {imageCount === 1 ? 'img' : 'imgs'}
        </span>
      </div>
      <p className="mt-1.5 line-clamp-4 whitespace-pre-line text-xs text-[#68472E]">
        {excerpt}
      </p>
    </div>
  );
}
