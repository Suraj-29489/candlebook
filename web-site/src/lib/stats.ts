import { addDays, formatMonthShort, toDateKey, toMonthKey, todayLocal } from '@/lib/dateUtils';
import { JournalEntry, JournalStats, JournalTag } from '@/types/journal';

export function countWords(text: string): number {
  const trimmed = text.trim();
  if (!trimmed) return 0;
  return trimmed.split(/\s+/).filter(Boolean).length;
}

export function computeJournalStats(
  entries: JournalEntry[],
  tags: JournalTag[]
): JournalStats {
  const nonEmptyEntries = entries.filter(
    (e) =>
      !e.deletedAt &&
      (e.plainText.trim().length > 0 || e.title.trim().length > 0)
  );

  const today = todayLocal();
  const thisMonthKey = toMonthKey(today);
  const dateSet = new Set(nonEmptyEntries.map((e) => e.entryDateKey));

  // Writing streak ending today or yesterday
  let currentStreak = 0;
  let cursor = dateSet.has(toDateKey(today))
    ? today
    : addDays(today, -1);
  while (dateSet.has(toDateKey(cursor))) {
    currentStreak += 1;
    cursor = addDays(cursor, -1);
  }

  let totalWords = 0;
  let thisMonthEntries = 0;
  const tagMap = new Map<string, number>();
  const moodMap = new Map<string, number>();

  for (const entry of nonEmptyEntries) {
    totalWords += countWords(`${entry.title} ${entry.plainText}`);
    if (entry.entryDateKey.startsWith(thisMonthKey)) {
      thisMonthEntries += 1;
    }
    for (const tagId of entry.tagIds) {
      tagMap.set(tagId, (tagMap.get(tagId) ?? 0) + 1);
    }
    if (entry.mood && entry.mood.trim()) {
      moodMap.set(entry.mood, (moodMap.get(entry.mood) ?? 0) + 1);
    }
  }

  // Last 6 months
  const monthlyCounts: { monthKey: string; label: string; count: number }[] = [];
  for (let offset = 5; offset >= 0; offset--) {
    const d = new Date(today.getFullYear(), today.getMonth() - offset, 1);
    const key = toMonthKey(d);
    const count = nonEmptyEntries.filter((e) =>
      e.entryDateKey.startsWith(key)
    ).length;
    monthlyCounts.push({
      monthKey: key,
      label: formatMonthShort(d),
      count,
    });
  }

  const tagById = new Map(tags.map((t) => [t.id, t]));
  const tagCounts = Array.from(tagMap.entries())
    .map(([id, count]) => ({ tag: tagById.get(id), count }))
    .filter((item): item is { tag: JournalTag; count: number } => Boolean(item.tag))
    .sort((a, b) => b.count - a.count)
    .slice(0, 6);

  const moodCounts = Array.from(moodMap.entries())
    .map(([mood, count]) => ({ mood, count }))
    .sort((a, b) => b.count - a.count);

  return {
    totalEntries: nonEmptyEntries.length,
    currentStreak,
    thisMonthEntries,
    totalWords,
    monthlyCounts,
    tagCounts,
    moodCounts,
  };
}
