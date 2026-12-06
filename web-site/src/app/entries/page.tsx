import React, { Suspense } from 'react';
import type { Metadata } from 'next';
import { EntriesView } from '@/components/EntriesView';

export const metadata: Metadata = {
  title: 'Entries',
  description: 'Browse, search, and filter all Candlebook trading journal entries.',
};

export default function EntriesPage() {
  return (
    <Suspense
      fallback={
        <div className="flex min-h-screen items-center justify-center bg-[#F4E9D9] text-sm text-[#8C6B51]">
          Loading entries...
        </div>
      }
    >
      <EntriesView />
    </Suspense>
  );
}
