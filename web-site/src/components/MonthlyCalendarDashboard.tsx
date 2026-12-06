'use client';

import React, { useMemo, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import {
  AlertTriangle,
  ArrowRight,
  BookOpenText,
  PenSquare,
  Search,
} from 'lucide-react';
import { AppShell } from '@/components/AppShell';
import { MonthlyCalendarGrid } from '@/components/MonthlyCalendarGrid';
import { NotebookPageCard } from '@/components/PaperCanvas';
import { SyncStatusBadge } from '@/components/SyncStatusBadge';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS } from '@/lib/constants';
import {
  formatReadableDate,
  formatShortDate,
  fromDateKey,
  toDateKey,
  todayLocal,
} from '@/lib/dateUtils';
import { JournalEntry } from '@/types/journal';

export function MonthlyCalendarDashboard({
  initialYear,
  initialMonth1Based,
}: {
  initialYear?: number;
  initialMonth1Based?: number;
}) {
  const router = useRouter();
  const { entries, tags, syncNow, isReady } = useCandlebook();
  const today = todayLocal();

  const [visibleMonth, setVisibleMonth] = useState<Date>(() => {
    if (
      initialYear &&
      initialMonth1Based &&
      initialMonth1Based >= 1 &&
      initialMonth1Based <= 12
    ) {
      return new Date(initialYear, initialMonth1Based - 1, 1);
    }
    return new Date(today.getFullYear(), today.getMonth(), 1);
  });
  const [selectedDate, setSelectedDate] = useState<Date>(today);
  const [recentQuery, setRecentQuery] = useState('');

  const entriesByDate = useMemo(() => {
    const map: Record<string, JournalEntry> = {};
    for (const e of entries) {
      map[e.entryDateKey] = e;
    }
    return map;
  }, [entries]);

  const tagsById = useMemo(
    () => new Map(tags.map((t) => [t.id, t])),
    [tags]
  );

  const selectedKey = toDateKey(selectedDate);
  const selectedEntry = entriesByDate[selectedKey] ?? null;

  const recentEntries = useMemo(() => {
    const q = recentQuery.trim().toLowerCase();
    return entries
      .filter((e) => e.plainText.trim().length > 0 || e.title.trim().length > 0)
      .filter((e) => {
        if (!q) return true;
        return (
          e.title.toLowerCase().includes(q) ||
          e.plainText.toLowerCase().includes(q) ||
          e.entryDateKey.includes(q)
        );
      })
      .slice(0, 8);
  }, [entries, recentQuery]);

  const openEditorForDate = (d: Date) => {
    router.push(`/editor/${toDateKey(d)}`);
  };

  return (
    <AppShell>
      <div className="mx-auto max-w-[1260px] px-4 py-6 sm:px-7">
        {/* Top bar */}
        <header className="mb-6 flex flex-wrap items-center justify-between gap-3">
          <div>
            <h1 className="font-serif-editorial text-2xl font-bold text-[#432815] sm:text-3xl">
              {APP_CONSTANTS.productName}
            </h1>
            <p className="mt-0.5 text-sm text-[#8C6B51]">
              {formatReadableDate(today)}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2.5">
            <SyncStatusBadge onClick={() => void syncNow(true)} />
            <Link
              href={`/editor/${toDateKey(today)}`}
              className="inline-flex items-center gap-2 rounded-xl bg-[#704628] px-4 py-2 text-sm font-semibold text-[#FFF9F0] shadow-sm transition hover:bg-[#5D3920]"
            >
              <PenSquare className="h-4 w-4" />
              <span>Write Today&apos;s Journal</span>
            </Link>
          </div>
        </header>

        {/* Two-column editorial workspace */}
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
          {/* Left: Calendar + Selected Date Preview */}
          <div className="space-y-5 lg:col-span-7">
            <NotebookPageCard className="p-5 sm:p-6">
              <MonthlyCalendarGrid
                visibleMonth={visibleMonth}
                selectedDate={selectedDate}
                entriesByDate={entriesByDate}
                onPreviousMonth={() =>
                  setVisibleMonth(
                    (prev) => new Date(prev.getFullYear(), prev.getMonth() - 1, 1)
                  )
                }
                onNextMonth={() =>
                  setVisibleMonth(
                    (prev) => new Date(prev.getFullYear(), prev.getMonth() + 1, 1)
                  )
                }
                onJumpToday={() => {
                  const now = todayLocal();
                  setVisibleMonth(new Date(now.getFullYear(), now.getMonth(), 1));
                  setSelectedDate(now);
                }}
                onSelectDate={(d) => setSelectedDate(d)}
                onOpenDate={openEditorForDate}
              />
            </NotebookPageCard>

            {/* Selected Day Preview Card */}
            <NotebookPageCard className="p-5 sm:p-6">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div>
                  <p className="font-handwriting text-xl font-bold text-[#704628]">
                    {formatReadableDate(selectedDate)}
                  </p>
                  <h2 className="font-serif-editorial mt-0.5 text-lg font-bold text-[#432815]">
                    {selectedEntry?.title.trim()
                      ? selectedEntry.title
                      : 'Blank Notebook Page'}
                  </h2>
                </div>

                <Link
                  href={`/editor/${selectedKey}`}
                  className="inline-flex items-center gap-1.5 rounded-xl border border-[#704628] bg-[#704628] px-3.5 py-2 text-xs font-semibold text-[#FFF9F0] transition hover:bg-[#5D3920]"
                >
                  <span>{selectedEntry ? 'Open Page' : 'Start Writing'}</span>
                  <ArrowRight className="h-3.5 w-3.5" />
                </Link>
              </div>

              {selectedEntry ? (
                <div className="mt-3 space-y-3">
                  {selectedEntry.syncStatus === 'conflict' && (
                    <div className="flex items-center gap-2 rounded-lg border border-[#A64B3A]/40 bg-[#A64B3A]/10 px-3 py-2 text-xs font-medium text-[#A64B3A]">
                      <AlertTriangle className="h-4 w-4 shrink-0" />
                      <span>
                        Two versions found across devices — open page to choose.
                      </span>
                    </div>
                  )}

                  <p className="line-clamp-4 whitespace-pre-line text-sm leading-relaxed text-[#68472E]">
                    {selectedEntry.plainText.trim() ||
                      'Untitled notes on this page.'}
                  </p>

                  {(selectedEntry.mood || selectedEntry.tagIds.length > 0) && (
                    <div className="flex flex-wrap items-center gap-1.5 pt-1">
                      {selectedEntry.mood && (
                        <span className="rounded-full border border-[#D6BE9F] bg-[#F4E9D9] px-2.5 py-0.5 text-xs font-medium text-[#704628]">
                          Mood: {selectedEntry.mood}
                        </span>
                      )}
                      {selectedEntry.tagIds.map((id) => {
                        const tag = tagsById.get(id);
                        if (!tag) return null;
                        return (
                          <span
                            key={tag.id}
                            style={{
                              borderColor: `${tag.color}55`,
                              backgroundColor: `${tag.color}15`,
                              color: tag.color,
                            }}
                            className="rounded-full border px-2.5 py-0.5 text-xs font-semibold"
                          >
                            {tag.name}
                          </span>
                        );
                      })}
                    </div>
                  )}
                </div>
              ) : (
                <p className="mt-3 text-sm text-[#8C6B51]">
                  No reflection written for this day yet. Click &ldquo;Start
                  Writing&rdquo; to open the ruled notebook sheet.
                </p>
              )}
            </NotebookPageCard>
          </div>

          {/* Right: Recent Entries panel */}
          <div className="lg:col-span-5">
            <NotebookPageCard className="flex h-full flex-col p-5 sm:p-6">
              <div className="mb-4 flex items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <BookOpenText className="h-5 w-5 text-[#704628]" />
                  <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                    Recent Entries
                  </h2>
                </div>
                <Link
                  href="/entries"
                  className="text-xs font-semibold text-[#704628] hover:underline"
                >
                  All entries
                </Link>
              </div>

              <div className="relative mb-4">
                <Search className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-[#8C6B51]" />
                <input
                  type="search"
                  value={recentQuery}
                  onChange={(e) => setRecentQuery(e.target.value)}
                  placeholder="Search recent reflections..."
                  className="w-full rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/55 py-2 pr-3 pl-9 text-sm text-[#432815] placeholder:text-[#B3987E] focus:border-[#704628] focus:outline-none"
                />
              </div>

              {!isReady ? (
                <div className="py-12 text-center text-sm text-[#8C6B51]">
                  Opening notebook pages...
                </div>
              ) : recentEntries.length === 0 ? (
                <div className="flex flex-1 flex-col items-center justify-center py-12 text-center">
                  <p className="font-serif-editorial text-base font-semibold text-[#68472E]">
                    Your pages are ready
                  </p>
                  <p className="mt-1 max-w-xs text-xs text-[#8C6B51]">
                    Capture market observations, discipline check-ins, and chart
                    screenshots for any trading day.
                  </p>
                </div>
              ) : (
                <div className="space-y-2.5 overflow-y-auto">
                  {recentEntries.map((entry) => (
                    <Link
                      key={entry.id}
                      href={`/editor/${entry.entryDateKey}`}
                      className="block rounded-xl border border-[#E1CCB0] bg-[#F4E9D9]/45 p-3.5 transition hover:border-[#704628]/45 hover:bg-[#F0E1CC]"
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-xs font-bold text-[#704628]">
                          {formatShortDate(fromDateKey(entry.entryDateKey))}
                        </span>
                        {entry.mood && (
                          <span className="rounded-full bg-[#E9D6BD] px-2 py-0.5 text-[11px] font-medium text-[#68472E]">
                            {entry.mood}
                          </span>
                        )}
                      </div>
                      <p className="font-serif-editorial mt-1 truncate text-sm font-bold text-[#432815]">
                        {entry.title.trim() || APP_CONSTANTS.journalPageTitle}
                      </p>
                      <p className="mt-0.5 line-clamp-2 text-xs text-[#68472E]">
                        {entry.plainText.trim() || 'Blank page'}
                      </p>
                    </Link>
                  ))}
                </div>
              )}
            </NotebookPageCard>
          </div>
        </div>
      </div>
    </AppShell>
  );
}
