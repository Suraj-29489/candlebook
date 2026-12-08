import type { Metadata } from 'next';
import { MonthlyCalendarDashboard } from '@/components/MonthlyCalendarDashboard';

export const metadata: Metadata = {
  title: 'Candlebook',
};

export default function HomePage() {
  return <MonthlyCalendarDashboard />;
}
