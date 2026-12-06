'use client';

import React from 'react';
import { AlertTriangle, GitMerge } from 'lucide-react';
import {
  formatDateTimeShort,
  formatShortDate,
  fromDateKey,
} from '@/lib/dateUtils';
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

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-[#432815]/50 p-4 backdrop-blur-[1px]">
      <div className="cb-notebook-card max-h-[90vh] w-full max-w-2xl overflow-y-auto bg-[#FFF9F0] p-6">
        <div className="flex items-start gap-2.5">
          <AlertTriangle className="mt-0.5 h-6 w-6 shrink-0 text-[#A64B3A]" />
          <div>
            <h2 className="font-serif-editorial text-xl font-bold text-[#432815]">
              Two Versions Found for {formatShortDate(dateObj)}
            </h2>
            <p className="mt-1 text-sm text-[#8C6B51]">
              This journal page was edited on another device while this device
              had unsynced changes. Both versions have been preserved safely.
            </p>
          </div>
        </div>

        <div className="mt-5 space-y-3">
          <VersionBox
            label="This Device (Local)"
            timestamp={formatDateTimeShort(localEntry.updatedAt)}
            title={localEntry.title.trim() || formatShortDate(dateObj)}
            excerpt={localEntry.plainText.trim() || 'Blank page'}
          />
          <VersionBox
            label="Other Device (Cloud)"
            timestamp={formatDateTimeShort(remoteVersion.updatedAt)}
            title={remoteVersion.title.trim() || formatShortDate(dateObj)}
            excerpt={remoteVersion.plainText.trim() || 'Blank page'}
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
            Use Other Device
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
            <span>Combine Both Versions</span>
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
  excerpt,
}: {
  label: string;
  timestamp: string;
  title: string;
  excerpt: string;
}) {
  return (
    <div className="rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] p-3.5">
      <div className="flex items-center justify-between gap-2">
        <span className="text-xs font-bold text-[#704628]">{label}</span>
        <span className="text-[11px] text-[#8C6B51]">{timestamp}</span>
      </div>
      <p className="font-serif-editorial mt-1.5 text-base font-semibold text-[#432815]">
        {title}
      </p>
      <p className="mt-1 line-clamp-4 whitespace-pre-line text-xs text-[#68472E]">
        {excerpt}
      </p>
    </div>
  );
}
