'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import {
  BarChart3,
  BookOpen,
  CalendarDays,
  ChevronRight,
  Images,
  Menu,
  PenSquare,
  Settings,
  Tags,
  X,
} from 'lucide-react';
import { AppBrandIcon } from '@/components/AppBrandIcon';
import { PaperBackground } from '@/components/PaperCanvas';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS, PAPER_THEME_CONFIG } from '@/lib/constants';
import { toDateKey, todayLocal } from '@/lib/dateUtils';

const NAV_ITEMS = [
  { label: 'Calendar', href: '/calendar', icon: CalendarDays },
  { label: 'Entries', href: '/entries', icon: BookOpen },
  { label: 'Gallery', href: '/gallery', icon: Images },
  { label: 'Tags', href: '/tags', icon: Tags },
  { label: 'Insights', href: '/insights', icon: BarChart3 },
  { label: 'Settings', href: '/settings', icon: Settings },
];

export function AppShell({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  const { profile, isGuest, preferences } = useCandlebook();
  const [drawerOpen, setDrawerOpen] = useState(false);

  const todayKey = toDateKey(todayLocal());
  const theme = PAPER_THEME_CONFIG[preferences.themePaperTone];

  const isNavActive = (href: string) => {
    if (href === '/calendar') {
      return (
        pathname === '/' ||
        pathname === '/calendar' ||
        pathname.startsWith('/calendar/')
      );
    }
    return pathname === href || pathname.startsWith(`${href}/`);
  };

  const sidebarContent = (onNavigate?: () => void) => (
    <div
      style={{ backgroundColor: theme.card }}
      className="flex h-full flex-col border-r border-[#E1CCB0]"
    >
      {/* Brand header */}
      <div className="flex items-center gap-3 px-4 pt-5 pb-3">
        <AppBrandIcon size={40} />
        <div className="min-w-0 flex-1">
          <p className="font-serif-editorial truncate text-[19px] font-bold leading-tight text-[#432815]">
            {APP_CONSTANTS.productName}
          </p>
          <p className="truncate text-[11.5px] font-medium text-[#8C6B51]">
            {APP_CONSTANTS.journalPageTitle}
          </p>
        </div>
      </div>

      {/* Primary Write Today CTA */}
      <div className="px-4 py-2">
        <Link
          href={`/editor/${todayKey}`}
          onClick={onNavigate}
          className="flex w-full items-center justify-center gap-2 rounded-[14px] bg-[#704628] px-4 py-3 text-sm font-semibold text-[#FFF9F0] shadow-sm transition hover:bg-[#5D3920]"
        >
          <PenSquare className="h-4 w-4" />
          <span>Write Today&apos;s Journal</span>
        </Link>
      </div>

      {/* Navigation links */}
      <nav aria-label="Primary" className="mt-2 flex-1 space-y-1 px-2.5">
        {NAV_ITEMS.map((item) => {
          const active = isNavActive(item.href);
          const Icon = item.icon;
          return (
            <Link
              key={item.href}
              href={item.href}
              onClick={onNavigate}
              className={`flex items-center gap-3 rounded-xl px-3.5 py-2.5 text-[14.5px] transition ${
                active
                  ? 'bg-[#E2CAAB]/80 font-bold text-[#704628]'
                  : 'font-medium text-[#68472E] hover:bg-[#F0E1CC]/70'
              }`}
            >
              <Icon
                className={`h-[19px] w-[19px] shrink-0 ${
                  active ? 'text-[#704628]' : 'text-[#8C6B51]'
                }`}
              />
              <span>{item.label}</span>
            </Link>
          );
        })}
      </nav>

      {/* Bottom account strip */}
      <div className="border-t border-[#E1CCB0] p-3">
        <Link
          href={isGuest ? '/auth' : '/settings'}
          onClick={onNavigate}
          className="flex items-center gap-2.5 rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] px-3 py-2.5 transition hover:bg-[#F0E1CC]"
        >
          <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-[#704628]/15 text-xs font-bold text-[#704628]">
            {(profile.displayName || 'L').slice(0, 1).toUpperCase()}
          </div>
          <div className="min-w-0 flex-1">
            <p className="truncate text-[13px] font-semibold text-[#432815]">
              {isGuest
                ? 'Local Notebook'
                : profile.displayName || 'Signed In'}
            </p>
            <p className="truncate text-[11px] text-[#8C6B51]">
              {isGuest ? 'Sign in for cloud sync' : profile.email || 'Synced'}
            </p>
          </div>
          <ChevronRight className="h-4 w-4 shrink-0 text-[#8C6B51]" />
        </Link>
      </div>
    </div>
  );

  return (
    <PaperBackground className="flex min-h-screen flex-col md:flex-row">
      {/* Desktop fixed left sidebar */}
      <aside className="hidden w-[244px] shrink-0 md:sticky md:top-0 md:block md:h-screen">
        {sidebarContent()}
      </aside>

      {/* Mobile top bar */}
      <header
        style={{ backgroundColor: theme.card }}
        className="sticky top-0 z-30 flex items-center justify-between border-b border-[#E1CCB0] px-4 py-3 md:hidden"
      >
        <div className="flex items-center gap-2.5">
          <button
            type="button"
            onClick={() => setDrawerOpen(true)}
            aria-label="Open navigation menu"
            className="rounded-lg p-1.5 text-[#704628] hover:bg-[#F0E1CC]"
          >
            <Menu className="h-5 w-5" />
          </button>
          <AppBrandIcon size={30} />
          <span className="font-serif-editorial text-lg font-bold text-[#432815]">
            {APP_CONSTANTS.productName}
          </span>
        </div>

        <Link
          href={`/editor/${todayKey}`}
          className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-3 py-1.5 text-xs font-semibold text-[#FFF9F0]"
        >
          <PenSquare className="h-3.5 w-3.5" />
          <span>Write Today</span>
        </Link>
      </header>

      {/* Mobile drawer overlay */}
      {drawerOpen && (
        <div className="fixed inset-0 z-50 flex md:hidden">
          <div
            className="fixed inset-0 bg-[#432815]/40 backdrop-blur-[1px]"
            onClick={() => setDrawerOpen(false)}
          />
          <div className="relative z-10 h-full w-[264px]">
            <button
              type="button"
              onClick={() => setDrawerOpen(false)}
              aria-label="Close menu"
              className="absolute top-3 right-3 z-20 rounded-lg p-1.5 text-[#8C6B51] hover:bg-[#F0E1CC]"
            >
              <X className="h-5 w-5" />
            </button>
            {sidebarContent(() => setDrawerOpen(false))}
          </div>
        </div>
      )}

      {/* Main page content */}
      <main className="min-w-0 flex-1">{children}</main>
    </PaperBackground>
  );
}
