'use client';

import React from 'react';
import {
  AlertCircle,
  CheckCircle2,
  Cloud,
  CloudOff,
  RefreshCw,
} from 'lucide-react';
import { useCandlebook } from '@/lib/CandlebookContext';

export function SyncStatusBadge({ onClick }: { onClick?: () => void }) {
  const { syncState, syncMessage, isGuest, hasDrivePermission, syncNow } =
    useCandlebook();

  let label = 'Local Notebook';
  let tone = 'bg-[#E9D6BD]/80 text-[#68472E] border-[#D6BE9F]';
  let Icon = CheckCircle2;
  let spin = false;

  if (syncState === 'syncing') {
    label = 'Syncing to Drive...';
    tone = 'bg-[#B57C36]/15 text-[#8A5A1E] border-[#B57C36]/40';
    Icon = RefreshCw;
    spin = true;
  } else if (syncState === 'offline') {
    label = 'Offline Mode';
    tone = 'bg-[#8C6B51]/15 text-[#68472E] border-[#D6BE9F]';
    Icon = CloudOff;
  } else if (!isGuest && !hasDrivePermission) {
    label = 'Grant Drive Access';
    tone = 'bg-[#B57C36]/15 text-[#8A5A1E] border-[#B57C36]/40';
    Icon = Cloud;
  } else if (syncState === 'error') {
    label = syncMessage || 'Sync Attention';
    tone = 'bg-[#A64B3A]/15 text-[#A64B3A] border-[#A64B3A]/35';
    Icon = AlertCircle;
  } else if (!isGuest && hasDrivePermission) {
    label = 'Synced to Drive';
    tone = 'bg-[#5D6F4B]/15 text-[#495A3A] border-[#5D6F4B]/35';
    Icon = Cloud;
  }

  const handleClick = () => {
    if (onClick) {
      onClick();
      return;
    }
    if (!isGuest) {
      void syncNow(true);
    }
  };

  return (
    <button
      type="button"
      onClick={handleClick}
      className={`inline-flex items-center gap-1.5 rounded-full border px-3 py-1 text-xs font-semibold transition hover:opacity-90 ${tone}`}
      title={syncMessage || label}
    >
      <Icon className={`h-3.5 w-3.5 shrink-0 ${spin ? 'animate-spin' : ''}`} />
      <span className="max-w-[170px] truncate">{label}</span>
    </button>
  );
}
