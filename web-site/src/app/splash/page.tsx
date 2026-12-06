'use client';

import React, { useEffect } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { AppBrandIcon } from '@/components/AppBrandIcon';
import { PaperBackground } from '@/components/PaperCanvas';
import { APP_CONSTANTS } from '@/lib/constants';

export default function SplashPage() {
  const router = useRouter();

  useEffect(() => {
    const timer = setTimeout(() => {
      router.replace('/calendar');
    }, 1700);
    return () => clearTimeout(timer);
  }, [router]);

  return (
    <PaperBackground className="flex min-h-screen items-center justify-center p-6">
      <main className="flex flex-col items-center text-center animate-fadeIn">
        <AppBrandIcon size={92} className="rounded-[22px] shadow-md" />
        <div className="mt-5 h-[2px] w-14 rounded-full bg-[#704628]/40" />
        <h1 className="font-serif-editorial mt-4 text-4xl font-bold tracking-tight text-[#432815]">
          {APP_CONSTANTS.productName}
        </h1>
        <p className="mt-2 text-sm text-[#8C6B51]">
          {APP_CONSTANTS.tagline}
        </p>
        <Link
          href="/calendar"
          className="mt-6 rounded-full border border-[#D6BE9F] bg-[#FFF9F0] px-4 py-1.5 text-xs font-semibold text-[#704628] hover:bg-[#F0E1CC]"
        >
          Open Notebook
        </Link>
      </main>
    </PaperBackground>
  );
}
