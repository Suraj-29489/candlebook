'use client';

import React, { useState } from 'react';

export function UserAvatar({
  avatarUrl,
  displayName,
  size = 'md',
}: {
  avatarUrl: string | null | undefined;
  displayName: string | null | undefined;
  size?: 'sm' | 'md' | 'lg';
}) {
  const [failedUrl, setFailedUrl] = useState<string | null>(null);

  const cleanUrl = avatarUrl?.trim() || '';
  const showImage = Boolean(cleanUrl && failedUrl !== cleanUrl);
  const initial = ((displayName || 'S').trim() || 'S')
    .slice(0, 1)
    .toUpperCase();

  const sizeClass =
    size === 'sm'
      ? 'h-8 w-8 text-xs'
      : size === 'lg'
        ? 'h-12 w-12 text-lg'
        : 'h-11 w-11 text-base';

  if (showImage) {
    return (
      // eslint-disable-next-line @next/next/no-img-element
      <img
        src={cleanUrl}
        alt={displayName || 'Profile'}
        referrerPolicy="no-referrer"
        onError={() => setFailedUrl(cleanUrl)}
        className={`${sizeClass} shrink-0 rounded-full border border-[#D6BE9F] bg-[#E9D6BD] object-cover`}
      />
    );
  }

  return (
    <div
      className={`${sizeClass} flex shrink-0 items-center justify-center rounded-full border border-[#D6BE9F] bg-[#704628]/15 font-bold text-[#704628]`}
    >
      {initial}
    </div>
  );
}
