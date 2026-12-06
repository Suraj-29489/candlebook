import type { Metadata } from 'next';
import { MonthlyCalendarDashboard } from '@/components/MonthlyCalendarDashboard';

export const metadata: Metadata = {
  title: 'Calendar',
  description: 'Monthly overview of daily trading journal entries in Candlebook.',
};

export default function CalendarPage() {
  return <MonthlyCalendarDashboard />;
}
