'use client';

import React, { useEffect, useMemo } from 'react';
import Link from 'next/link';
import { Images, ExternalLink } from 'lucide-react';
import { AppShell } from '@/components/AppShell';
import { NotebookPageCard } from '@/components/PaperCanvas';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS } from '@/lib/constants';
import { formatShortDate, fromDateKey, toIstDateKey } from '@/lib/dateUtils';
import { decodeNotebookDocument, extractInlineImagesFromOps } from '@/lib/notebookCodec';
import { JournalEntry, JournalImageRecord } from '@/types/journal';

export default function GalleryPage() {
  const { entries, images, imageDataUrls, loadImageUrl, isReady } =
    useCandlebook();

  const { groupedByDate, inlineSrcById } = useMemo(() => {
    const entryById = new Map(entries.map((e) => [e.id, e]));
    const entryByImageId = new Map<string, JournalEntry>();
    const inlineUrls: Record<string, string> = {};
    for (const e of entries) {
      const decoded = decodeNotebookDocument(e.contentJson);
      for (const ci of decoded.canvasImages) {
        entryByImageId.set(ci.imageId, e);
      }
      for (const ii of extractInlineImagesFromOps(decoded.ops)) {
        entryByImageId.set(ii.imageId, e);
        if (ii.isDataUri) {
          inlineUrls[ii.imageId] = ii.src;
        }
      }
    }

    const groups = new Map<
      string,
      {
        dateKey: string;
        title: string;
        items: JournalImageRecord[];
      }
    >();

    const seenIds = new Set<string>();
    for (const img of images) {
      seenIds.add(img.id);
      const entry =
        entryById.get(img.entryId) ?? entryByImageId.get(img.id);
      const dateKey = entry?.entryDateKey || toIstDateKey(img.createdAt);
      const existing = groups.get(dateKey);
      if (existing) {
        existing.items.push(img);
      } else {
        groups.set(dateKey, {
          dateKey,
          title: entry?.title.trim() || APP_CONSTANTS.journalPageTitle,
          items: [img],
        });
      }
    }

    // Fallback: surface BOTH canvasImages AND inline document images referenced
    // inside entry contentJson even if metadata records haven't hydrated yet.
    for (const e of entries) {
      const decoded = decodeNotebookDocument(e.contentJson);
      for (const ci of decoded.canvasImages) {
        if (seenIds.has(ci.imageId)) continue;
        seenIds.add(ci.imageId);
        const fallbackImg: JournalImageRecord = {
          id: ci.imageId,
          userId: e.userId,
          entryId: e.id,
          storagePath: ci.storagePath || `${e.userId}/${e.id}/${ci.imageId}.webp`,
          originalFilename: 'Chart Screenshot',
          width: Math.round(ci.width),
          height: Math.round(ci.height),
          displayWidth: ci.width,
          createdAt: e.updatedAt,
          deletedAt: null,
          syncStatus: 'synced',
        };
        const existing = groups.get(e.entryDateKey);
        if (existing) {
          existing.items.push(fallbackImg);
        } else {
          groups.set(e.entryDateKey, {
            dateKey: e.entryDateKey,
            title: e.title.trim() || APP_CONSTANTS.journalPageTitle,
            items: [fallbackImg],
          });
        }
      }
      for (const ii of extractInlineImagesFromOps(decoded.ops)) {
        if (seenIds.has(ii.imageId)) continue;
        seenIds.add(ii.imageId);
        const fallbackImg: JournalImageRecord = {
          id: ii.imageId,
          userId: e.userId,
          entryId: e.id,
          storagePath: `${e.userId}/${e.id}/${ii.imageId}.${ii.extension}`,
          originalFilename: `inline_chart.${ii.extension}`,
          width: null,
          height: null,
          displayWidth: 420,
          createdAt: e.updatedAt,
          deletedAt: null,
          syncStatus: 'synced',
        };
        const existing = groups.get(e.entryDateKey);
        if (existing) {
          existing.items.push(fallbackImg);
        } else {
          groups.set(e.entryDateKey, {
            dateKey: e.entryDateKey,
            title: e.title.trim() || APP_CONSTANTS.journalPageTitle,
            items: [fallbackImg],
          });
        }
      }
    }

    return {
      groupedByDate: Array.from(groups.values()).sort((a, b) =>
        b.dateKey.localeCompare(a.dateKey)
      ),
      inlineSrcById: inlineUrls,
    };
  }, [entries, images]);

  useEffect(() => {
    for (const group of groupedByDate) {
      for (const img of group.items) {
        if (!imageDataUrls[img.id]) {
          void loadImageUrl(img.id);
        }
      }
    }
  }, [groupedByDate, imageDataUrls, loadImageUrl]);

  return (
    <AppShell>
      <div className="mx-auto max-w-[1160px] px-4 py-6 sm:px-7">
        <header className="mb-6">
          <h1 className="font-serif-editorial text-2xl font-bold text-[#432815] sm:text-3xl">
            Chart Gallery
          </h1>
          <p className="mt-0.5 text-sm text-[#8C6B51]">
            All screenshots pinned across your notebook pages, grouped by date
          </p>
        </header>

        {!isReady ? (
          <div className="py-12 text-center text-sm text-[#8C6B51]">
            Loading screenshots...
          </div>
        ) : groupedByDate.length === 0 ? (
          <NotebookPageCard className="flex flex-col items-center justify-center p-12 text-center">
            <Images className="h-10 w-10 text-[#B3987E]" />
            <h2 className="font-serif-editorial mt-3 text-lg font-bold text-[#432815]">
              No screenshots saved yet
            </h2>
            <p className="mt-1 max-w-md text-sm text-[#8C6B51]">
              Open any journal page and click &ldquo;Insert Screenshot&rdquo; to
              crop and pin charts directly to your notebook.
            </p>
          </NotebookPageCard>
        ) : (
          <div className="space-y-6">
            {groupedByDate.map((group) => (
              <section key={group.dateKey}>
                <div className="mb-3 flex items-center justify-between gap-2">
                  <div>
                    <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                      {formatShortDate(fromDateKey(group.dateKey))}
                    </h2>
                    <p className="text-xs text-[#8C6B51]">{group.title}</p>
                  </div>
                  <Link
                    href={`/editor/${group.dateKey}`}
                    className="inline-flex items-center gap-1 text-xs font-semibold text-[#704628] hover:underline"
                  >
                    <span>Open Page</span>
                    <ExternalLink className="h-3.5 w-3.5" />
                  </Link>
                </div>

                <div className="grid grid-cols-2 gap-3.5 sm:grid-cols-3 lg:grid-cols-4">
                  {group.items.map((img) => {
                    const url = imageDataUrls[img.id] || inlineSrcById[img.id];
                    return (
                      <Link
                        key={img.id}
                        href={`/editor/${group.dateKey}`}
                        className="group block overflow-hidden rounded-2xl border border-[#D6BE9F] bg-[#FFF9F0] shadow-sm transition hover:border-[#704628]"
                      >
                        <div className="aspect-[4/3] w-full overflow-hidden bg-[#F4E9D9]">
                          {url ? (
                            // eslint-disable-next-line @next/next/no-img-element
                            <img
                              src={url}
                              alt={img.originalFilename || 'Chart screenshot'}
                              className="h-full w-full object-cover transition duration-300 group-hover:scale-105"
                            />
                          ) : (
                            <div className="flex h-full items-center justify-center text-xs text-[#8C6B51]">
                              Loading...
                            </div>
                          )}
                        </div>
                        <div className="border-t border-[#E1CCB0] px-3 py-2">
                          <p className="truncate text-xs font-medium text-[#68472E]">
                            {img.originalFilename || 'Chart Screenshot'}
                          </p>
                          {img.width && img.height && (
                            <p className="text-[10.5px] text-[#8C6B51]">
                              {img.width} × {img.height}
                            </p>
                          )}
                        </div>
                      </Link>
                    );
                  })}
                </div>
              </section>
            ))}
          </div>
        )}
      </div>
    </AppShell>
  );
}
