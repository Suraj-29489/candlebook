'use client';

import React, { useMemo, useState } from 'react';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import {
  AlertTriangle,
  ArrowUpDown,
  BookOpen,
  Calendar,
  PenSquare,
  Search,
} from 'lucide-react';
import { AppShell } from '@/components/AppShell';
import { NotebookPageCard } from '@/components/PaperCanvas';
import { SyncStatusBadge } from '@/components/SyncStatusBadge';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS } from '@/lib/constants';
import {
  formatReadableDate,
  fromDateKey,
  toDateKey,
  todayLocal,
} from '@/lib/dateUtils';

export function EntriesView() {
  const searchParams = useSearchParams();
  const initialTag = searchParams.get('tag');
  const { entries, tags, syncNow, isReady } = useCandlebook();

  const [query, setQuery] = useState('');
  const [tagOverride, setTagOverride] = useState<string | null | undefined>(
    undefined
  );
  const [selectedMonth, setSelectedMonth] = useState<string>('all');
  const [sortNewestFirst, setSortNewestFirst] = useState(true);

  const selectedTagId =
    tagOverride !== undefined ? tagOverride : initialTag;

  const tagsById = useMemo(() => new Map(tags.map((t) => [t.id, t])), [tags]);

  const availableMonths = useMemo(() => {
    const months = Array.from(
      new Set(entries.map((e) => e.entryDateKey.slice(0, 7)))
    ).sort((a, b) => b.localeCompare(a));
    return months;
  }, [entries]);

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    const list = entries.filter((entry) => {
      if (selectedTagId && !entry.tagIds.includes(selectedTagId)) {
        return false;
      }
      if (
        selectedMonth !== 'all' &&
        !entry.entryDateKey.startsWith(selectedMonth)
      ) {
        return false;
      }
      if (!q) return true;
      return (
        entry.title.toLowerCase().includes(q) ||
        entry.plainText.toLowerCase().includes(q) ||
        entry.entryDateKey.includes(q) ||
        (entry.mood?.toLowerCase().includes(q) ?? false)
      );
    });

    list.sort((a, b) =>
      sortNewestFirst
        ? b.entryDateKey.localeCompare(a.entryDateKey)
        : a.entryDateKey.localeCompare(b.entryDateKey)
    );
    return list;
  }, [entries, query, selectedTagId, selectedMonth, sortNewestFirst]);

  return (
    <AppShell>
      <div className="mx-auto max-w-[1060px] px-4 py-6 sm:px-7">
        <header className="mb-6 flex flex-wrap items-center justify-between gap-3">
          <div>
            <h1 className="font-serif-editorial text-2xl font-bold text-[#432815] sm:text-3xl">
              Journal Entries
            </h1>
            <p className="mt-0.5 text-sm text-[#8C6B51]">
              Search and filter every page across your notebook
            </p>
          </div>
          <div className="flex items-center gap-2.5">
            <SyncStatusBadge onClick={() => void syncNow(true)} />
            <Link
              href={`/editor/${toDateKey(todayLocal())}`}
              className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-4 py-2 text-xs font-semibold text-[#FFF9F0] hover:bg-[#5D3920]"
            >
              <PenSquare className="h-3.5 w-3.5" />
              <span>Write Today</span>
            </Link>
          </div>
        </header>

        {/* Search & Filters Card */}
        <NotebookPageCard className="mb-5 p-4 sm:p-5">
          <div className="flex flex-wrap items-center gap-3">
            <div className="relative min-w-[220px] flex-1">
              <Search className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-[#8C6B51]" />
              <input
                type="search"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search notes, titles, dates, or mood..."
                className="w-full rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/55 py-2 pr-3 pl-9 text-sm text-[#432815] placeholder:text-[#B3987E] focus:border-[#704628] focus:outline-none"
              />
            </div>

            <div className="flex items-center gap-2">
              <Calendar className="h-4 w-4 text-[#8C6B51]" />
              <select
                aria-label="Filter by month"
                value={selectedMonth}
                onChange={(e) => setSelectedMonth(e.target.value)}
                className="rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/70 px-3 py-2 text-xs font-semibold text-[#68472E] focus:outline-none"
              >
                <option value="all">All Months</option>
                {availableMonths.map((m) => (
                  <option key={m} value={m}>
                    {m}
                  </option>
                ))}
              </select>
            </div>

            <button
              type="button"
              onClick={() => setSortNewestFirst((v) => !v)}
              className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/70 px-3 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#E2CAAB]"
            >
              <ArrowUpDown className="h-3.5 w-3.5" />
              <span>{sortNewestFirst ? 'Newest' : 'Oldest'}</span>
            </button>
          </div>

          {tags.length > 0 && (
            <div className="mt-3 flex flex-wrap items-center gap-1.5 border-t border-[#E1CCB0] pt-3">
              <button
                type="button"
                onClick={() => setTagOverride(null)}
                className={`rounded-full border px-3 py-1 text-xs font-semibold transition ${
                  selectedTagId === null
                    ? 'border-[#704628] bg-[#704628] text-[#FFF9F0]'
                    : 'border-[#D6BE9F] bg-[#F4E9D9]/60 text-[#68472E] hover:bg-[#E2CAAB]'
                }`}
              >
                All Tags
              </button>
              {tags.map((tag) => {
                const active = selectedTagId === tag.id;
                return (
                  <button
                    key={tag.id}
                    type="button"
                    onClick={() =>
                      setTagOverride(active ? null : tag.id)
                    }
                    style={{
                      borderColor: active ? tag.color : `${tag.color}55`,
                      backgroundColor: active ? tag.color : `${tag.color}14`,
                      color: active ? '#FFF9F0' : tag.color,
                    }}
                    className="rounded-full border px-3 py-1 text-xs font-semibold transition"
                  >
                    {tag.name}
                  </button>
                );
              })}
            </div>
          )}
        </NotebookPageCard>

        {/* Entries list */}
        {!isReady ? (
          <div className="py-12 text-center text-sm text-[#8C6B51]">
            Loading notebook entries...
          </div>
        ) : filtered.length === 0 ? (
          <NotebookPageCard className="flex flex-col items-center justify-center p-12 text-center">
            <BookOpen className="h-10 w-10 text-[#B3987E]" />
            <h2 className="font-serif-editorial mt-3 text-lg font-bold text-[#432815]">
              No matching pages found
            </h2>
            <p className="mt-1 text-sm text-[#8C6B51]">
              Try clearing your filters or write a new trading journal entry.
            </p>
          </NotebookPageCard>
        ) : (
          <div className="space-y-3.5">
            {filtered.map((entry) => (
              <Link
                key={entry.id}
                href={`/editor/${entry.entryDateKey}`}
                className="block"
              >
                <NotebookPageCard className="p-5 transition hover:border-[#704628]/45 hover:bg-[#F0E1CC]/45">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <span className="font-handwriting text-xl font-bold text-[#704628]">
                      {formatReadableDate(fromDateKey(entry.entryDateKey))}
                    </span>

                    <div className="flex items-center gap-2">
                      {entry.syncStatus === 'conflict' && (
                        <span className="inline-flex items-center gap-1 rounded-full bg-[#A64B3A]/15 px-2.5 py-0.5 text-xs font-semibold text-[#A64B3A]">
                          <AlertTriangle className="h-3.5 w-3.5" />
                          <span>Conflict</span>
                        </span>
                      )}
                      {entry.mood && (
                        <span className="rounded-full border border-[#D6BE9F] bg-[#F4E9D9] px-2.5 py-0.5 text-xs font-semibold text-[#68472E]">
                          {entry.mood}
                        </span>
                      )}
                    </div>
                  </div>

                  <h2 className="font-serif-editorial mt-1 text-lg font-bold text-[#432815]">
                    {entry.title.trim() || APP_CONSTANTS.journalPageTitle}
                  </h2>

                  <p className="mt-1.5 line-clamp-3 whitespace-pre-line text-sm leading-relaxed text-[#68472E]">
                    {entry.plainText.trim() || 'Blank page'}
                  </p>

                  {entry.tagIds.length > 0 && (
                    <div className="mt-3 flex flex-wrap gap-1.5">
                      {entry.tagIds.map((id) => {
                        const tag = tagsById.get(id);
                        if (!tag) return null;
                        return (
                          <span
                            key={tag.id}
                            style={{
                              borderColor: `${tag.color}55`,
                              backgroundColor: `${tag.color}16`,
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
                </NotebookPageCard>
              </Link>
            ))}
          </div>
        )}
      </div>
    </AppShell>
  );
}
