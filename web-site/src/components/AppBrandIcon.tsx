'use client';

import React from 'react';

export function AppBrandIcon({
  size = 40,
  className = '',
}: {
  size?: number;
  className?: string;
}) {
  return (
    <div
      style={{ width: size, height: size }}
      className={`shrink-0 overflow-hidden rounded-[12px] border border-[#D6BE9F] bg-[#F4E9D9] shadow-sm ${className}`}
    >
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img
        src="/icons/app_icon.png"
        alt="Candlebook"
        width={size}
        height={size}
        className="h-full w-full object-cover"
      />
    </div>
  );
}
