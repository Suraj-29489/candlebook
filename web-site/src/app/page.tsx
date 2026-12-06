import type { Metadata } from 'next';
import { MonthlyCalendarDashboard } from '@/components/MonthlyCalendarDashboard';

export const metadata: Metadata = {
  title: 'Candlebook — Trading Journal',
};

export default function HomePage() {
  return <MonthlyCalendarDashboard />;
}
