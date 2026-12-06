'use client';

import React from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import {
  buildMonthGridCells,
  formatMonthYear,
  isSameLocalDate,
  toDateKey,
  todayLocal,
  WEEKDAY_HEADERS_MON_START,
} from '@/lib/dateUtils';
import { JournalEntry } from '@/types/journal';

export function MonthlyCalendarGrid({
  visibleMonth,
  selectedDate,
  entriesByDate,
  onPreviousMonth,
  onNextMonth,
  onJumpToday,
  onSelectDate,
  onOpenDate,
}: {
  visibleMonth: Date;
  selectedDate: Date;
  entriesByDate: Record<string, JournalEntry>;
  onPreviousMonth: () => void;
  onNextMonth: () => void;
  onJumpToday: () => void;
  onSelectDate: (date: Date) => void;
  onOpenDate: (date: Date) => void;
}) {
  const year = visibleMonth.getFullYear();
  const monthIdx = visibleMonth.getMonth();
  const cells = buildMonthGridCells(year, monthIdx);
  const today = todayLocal();

  return (
    <div className="select-none">
      {/* Month navigation header */}
      <div className="mb-4 flex items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <h2 className="font-serif-editorial text-xl font-bold text-[#432815]">
            {formatMonthYear(visibleMonth)}
          </h2>
          <button
            type="button"
            onClick={onJumpToday}
            className="rounded-full border border-[#D6BE9F] bg-[#F4E9D9] px-2.5 py-0.5 text-xs font-semibold text-[#704628] transition hover:bg-[#E2CAAB]"
          >
            Today
          </button>
        </div>

        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={onPreviousMonth}
            aria-label="Previous month"
            className="rounded-lg border border-[#E1CCB0] p-1.5 text-[#704628] transition hover:bg-[#F0E1CC]"
          >
            <ChevronLeft className="h-4 w-4" />
          </button>
          <button
            type="button"
            onClick={onNextMonth}
            aria-label="Next month"
            className="rounded-lg border border-[#E1CCB0] p-1.5 text-[#704628] transition hover:bg-[#F0E1CC]"
          >
            <ChevronRight className="h-4 w-4" />
          </button>
        </div>
      </div>

      {/* Weekday headers (Mon-Sun) */}
      <div className="mb-1.5 grid grid-cols-7 gap-1 text-center">
        {WEEKDAY_HEADERS_MON_START.map((day) => (
          <div
            key={day}
            className="py-1 text-[11.5px] font-bold uppercase tracking-wider text-[#8C6B51]"
          >
            {day}
          </div>
        ))}
      </div>

      {/* 42 calendar cells */}
      <div className="grid grid-cols-7 gap-1.5">
        {cells.map((cellDate) => {
          const inMonth = cellDate.getMonth() === monthIdx;
          const dateKey = toDateKey(cellDate);
          const entry = entriesByDate[dateKey];
          const isToday = isSameLocalDate(cellDate, today);
          const isSelected = isSameLocalDate(cellDate, selectedDate);
          const hasContent = Boolean(
            entry && (entry.plainText.trim() || entry.title.trim())
          );
          const hasConflict = entry?.syncStatus === 'conflict';

          return (
            <button
              key={dateKey}
              type="button"
              onClick={() => onSelectDate(cellDate)}
              onDoubleClick={() => onOpenDate(cellDate)}
              className={`relative flex h-12 flex-col items-center justify-center rounded-xl border text-sm transition sm:h-14 ${
                isSelected
                  ? 'border-[#704628] bg-[#704628] font-bold text-[#FFF9F0] shadow-sm'
                  : isToday
                    ? 'border-[#704628]/70 bg-[#E2CAAB]/65 font-bold text-[#432815]'
                    : hasContent
                      ? 'border-[#D6BE9F] bg-[#F4E9D9]/80 font-semibold text-[#432815] hover:bg-[#F0E1CC]'
                      : 'border-transparent bg-transparent text-[#68472E] hover:border-[#E1CCB0] hover:bg-[#F0E1CC]/55'
              } ${!inMonth && !isSelected ? 'opacity-35' : ''}`}
            >
              <span>{cellDate.getDate()}</span>

              {/* Entry ink dot or conflict dot */}
              {hasConflict ? (
                <span
                  title="Needs sync review"
                  className={`mt-0.5 h-1.5 w-1.5 rounded-full ${
                    isSelected ? 'bg-[#F6DF9F]' : 'bg-[#A64B3A]'
                  }`}
                />
              ) : hasContent ? (
                <span
                  className={`mt-0.5 h-1.5 w-1.5 rounded-full ${
                    isSelected ? 'bg-[#FFF9F0]' : 'bg-[#704628]'
                  }`}
                />
              ) : null}
            </button>
          );
        })}
      </div>
    </div>
  );
}
