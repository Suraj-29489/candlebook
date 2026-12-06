'use client';

import React from 'react';
import { useCandlebook } from '@/lib/CandlebookContext';
import { PAPER_THEME_CONFIG } from '@/lib/constants';

export function PaperBackground({
  children,
  className = '',
}: {
  children: React.ReactNode;
  className?: string;
}) {
  const { preferences } = useCandlebook();
  const theme = PAPER_THEME_CONFIG[preferences.themePaperTone];

  return (
    <div
      className={`cb-paper-canvas min-h-screen text-[#432815] ${className}`}
      style={
        {
          '--cb-canvas-bg': theme.background,
          '--cb-card-bg': theme.card,
          '--cb-ruled-color': theme.ruled,
        } as React.CSSProperties
      }
    >
      {children}
    </div>
  );
}

export function NotebookPageCard({
  children,
  className = '',
  onClick,
}: {
  children: React.ReactNode;
  className?: string;
  onClick?: () => void;
}) {
  const { preferences } = useCandlebook();
  const theme = PAPER_THEME_CONFIG[preferences.themePaperTone];

  return (
    <div
      onClick={onClick}
      style={{ backgroundColor: theme.card }}
      className={`cb-notebook-card ${onClick ? 'cursor-pointer transition-colors hover:bg-[#F0E1CC]' : ''} ${className}`}
    >
      {children}
    </div>
  );
}
