'use client';

import React from 'react';
import Link from 'next/link';
import {
  BookOpenText,
  CalendarCheck,
  FileText,
  Flame,
  HeartHandshake,
  Tags as TagsIcon,
} from 'lucide-react';
import { AppShell } from '@/components/AppShell';
import { NotebookPageCard } from '@/components/PaperCanvas';
import { useCandlebook } from '@/lib/CandlebookContext';

export default function InsightsPage() {
  const { stats, isReady } = useCandlebook();
  const maxMonthCount = Math.max(
    1,
    ...stats.monthlyCounts.map((m) => m.count)
  );

  return (
    <AppShell>
      <div className="mx-auto max-w-[1060px] px-4 py-6 sm:px-7">
        <header className="mb-6">
          <h1 className="font-serif-editorial text-2xl font-bold text-[#432815] sm:text-3xl">
            Insights
          </h1>
          <p className="mt-0.5 text-sm text-[#8C6B51]">
            Consistency, themes, and personal journaling habits over time
          </p>
        </header>

        {!isReady ? (
          <div className="py-12 text-center text-sm text-[#8C6B51]">
            Calculating insights...
          </div>
        ) : (
          <div className="space-y-6">
            {/* Top 4 Stat Cards */}
            <div className="grid grid-cols-2 gap-3.5 lg:grid-cols-4">
              <StatCard
                icon={<BookOpenText className="h-5 w-5 text-[#704628]" />}
                label="Total Entries"
                value={String(stats.totalEntries)}
                sub="Journal pages written"
              />
              <StatCard
                icon={<Flame className="h-5 w-5 text-[#B57C36]" />}
                label="Writing Streak"
                value={`${stats.currentStreak}d`}
                sub="Consecutive days"
              />
              <StatCard
                icon={<CalendarCheck className="h-5 w-5 text-[#5D6F4B]" />}
                label="This Month"
                value={String(stats.thisMonthEntries)}
                sub="Days captured"
              />
              <StatCard
                icon={<FileText className="h-5 w-5 text-[#8B5E3C]" />}
                label="Words Written"
                value={stats.totalWords.toLocaleString()}
                sub="Deliberate reflection"
              />
            </div>

            {/* 6-month Bar Chart */}
            <NotebookPageCard className="p-5 sm:p-6">
              <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                Entries by Month
              </h2>
              <p className="mt-0.5 text-xs text-[#8C6B51]">
                Last 6 months of daily journaling activity
              </p>

              <div className="mt-6 flex h-44 items-end gap-3 sm:gap-6">
                {stats.monthlyCounts.map((m) => {
                  const pct = Math.round((m.count / maxMonthCount) * 100);
                  return (
                    <div
                      key={m.monthKey}
                      className="flex flex-1 flex-col items-center gap-2"
                    >
                      <span className="text-xs font-bold text-[#704628]">
                        {m.count}
                      </span>
                      <div className="flex h-28 w-full max-w-[54px] items-end rounded-xl bg-[#F4E9D9] p-1">
                        <div
                          style={{ height: `${Math.max(m.count > 0 ? 12 : 4, pct)}%` }}
                          className="w-full rounded-lg bg-[#704628] transition-all"
                        />
                      </div>
                      <span className="text-[11px] font-semibold text-[#8C6B51]">
                        {m.label}
                      </span>
                    </div>
                  );
                })}
              </div>
            </NotebookPageCard>

            {/* Tags & Moods */}
            <div className="grid grid-cols-1 gap-5 md:grid-cols-2">
              <NotebookPageCard className="p-5 sm:p-6">
                <div className="mb-4 flex items-center justify-between">
                  <div className="flex items-center gap-2">
                    <TagsIcon className="h-4 w-4 text-[#704628]" />
                    <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                      Most Used Tags
                    </h2>
                  </div>
                  <Link
                    href="/tags"
                    className="text-xs font-semibold text-[#704628] hover:underline"
                  >
                    Manage
                  </Link>
                </div>

                {stats.tagCounts.length === 0 ? (
                  <p className="text-sm text-[#8C6B51]">
                    Tag your journal pages to discover recurring market themes.
                  </p>
                ) : (
                  <div className="space-y-2.5">
                    {stats.tagCounts.map(({ tag, count }) => (
                      <Link
                        key={tag.id}
                        href={`/entries?tag=${encodeURIComponent(tag.id)}`}
                        className="flex items-center justify-between rounded-xl border border-[#E1CCB0] bg-[#F4E9D9]/45 px-3.5 py-2.5 transition hover:bg-[#F0E1CC]"
                      >
                        <span className="flex items-center gap-2.5">
                          <span
                            style={{ backgroundColor: tag.color }}
                            className="h-3 w-3 rounded-full"
                          />
                          <span className="text-sm font-semibold text-[#432815]">
                            {tag.name}
                          </span>
                        </span>
                        <span className="rounded-full bg-[#E9D6BD] px-2.5 py-0.5 text-xs font-bold text-[#704628]">
                          {count}
                        </span>
                      </Link>
                    ))}
                  </div>
                )}
              </NotebookPageCard>

              <NotebookPageCard className="p-5 sm:p-6">
                <div className="mb-4 flex items-center gap-2">
                  <HeartHandshake className="h-4 w-4 text-[#704628]" />
                  <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                    Reflection Markers
                  </h2>
                </div>

                {stats.moodCounts.length === 0 ? (
                  <p className="text-sm text-[#8C6B51]">
                    Select a mindset on your journal pages to track emotional
                    clarity across sessions.
                  </p>
                ) : (
                  <div className="space-y-2.5">
                    {stats.moodCounts.map(({ mood, count }) => (
                      <div
                        key={mood}
                        className="flex items-center justify-between rounded-xl border border-[#E1CCB0] bg-[#F4E9D9]/45 px-3.5 py-2.5"
                      >
                        <span className="text-sm font-semibold text-[#432815]">
                          {mood}
                        </span>
                        <span className="rounded-full bg-[#E9D6BD] px-2.5 py-0.5 text-xs font-bold text-[#704628]">
                          {count} {count === 1 ? 'page' : 'pages'}
                        </span>
                      </div>
                    ))}
                  </div>
                )}
              </NotebookPageCard>
            </div>
          </div>
        )}
      </div>
    </AppShell>
  );
}

function StatCard({
  icon,
  label,
  value,
  sub,
}: {
  icon: React.ReactNode;
  label: string;
  value: string;
  sub: string;
}) {
  return (
    <NotebookPageCard className="p-4 sm:p-5">
      <div className="flex items-center justify-between">
        <span className="text-xs font-semibold text-[#8C6B51]">{label}</span>
        {icon}
      </div>
      <p className="font-serif-editorial mt-2 text-2xl font-bold text-[#432815] sm:text-3xl">
        {value}
      </p>
      <p className="mt-0.5 text-[11.5px] text-[#8C6B51]">{sub}</p>
    </NotebookPageCard>
  );
}
