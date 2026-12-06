import type { Metadata } from 'next';
import { CandlebookProvider } from '@/lib/CandlebookContext';
import './globals.css';

export const metadata: Metadata = {
  title: {
    default: 'Candlebook — Trading Journal',
    template: '%s — Candlebook',
  },
  description:
    'Quiet pages for deliberate reflection. A ruled-paper trading journal for daily market notes, mindset tracking, and chart screenshots.',
  icons: {
    icon: '/icons/app_icon.png',
    apple: '/icons/app_icon.png',
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" className="h-full antialiased">
      <body className="min-h-full bg-[#F4E9D9] text-[#432815]">
        <CandlebookProvider>{children}</CandlebookProvider>
      </body>
    </html>
  );
}
