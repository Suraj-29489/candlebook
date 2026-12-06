import type { Metadata } from 'next';
import { MonthlyCalendarDashboard } from '@/components/MonthlyCalendarDashboard';

export const metadata: Metadata = {
  title: 'Monthly Calendar',
  description: 'Navigate monthly trading journal reflections in Candlebook.',
};

export default async function CalendarMonthPage({
  params,
}: {
  params: Promise<{ year: string; month: string }>;
}) {
  const { year, month } = await params;
  const parsedYear = Number(year);
  const parsedMonth = Number(month);

  return (
    <MonthlyCalendarDashboard
      initialYear={Number.isFinite(parsedYear) ? parsedYear : undefined}
      initialMonth1Based={Number.isFinite(parsedMonth) ? parsedMonth : undefined}
    />
  );
}
