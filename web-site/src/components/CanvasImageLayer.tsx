'use client';

import React, { useEffect, useState } from 'react';
import {
  ArrowDown,
  ArrowUp,
  Crop,
  ImagePlus,
  Lock,
  Maximize2,
  Trash2,
  Unlock,
  X,
} from 'lucide-react';
import { useCandlebook } from '@/lib/CandlebookContext';
import { CanvasImageItem } from '@/types/journal';

export function CanvasImageLayer({
  items,
  selectedItemId,
  containerWidth,
  onSelectItem,
  onChangeItems,
  onCropItem,
  onReplaceItem,
  onDeleteItem,
}: {
  items: CanvasImageItem[];
  selectedItemId: string | null;
  containerWidth: number;
  onSelectItem: (id: string | null) => void;
  onChangeItems: (next: CanvasImageItem[]) => void;
  onCropItem: (item: CanvasImageItem) => void;
  onReplaceItem: (item: CanvasImageItem) => void;
  onDeleteItem: (item: CanvasImageItem) => void;
}) {
  const { imageDataUrls, loadImageUrl } = useCandlebook();

  useEffect(() => {
    for (const item of items) {
      if (!imageDataUrls[item.imageId]) {
        void loadImageUrl(item.imageId);
      }
    }
  }, [items, imageDataUrls, loadImageUrl]);

  if (items.length === 0) return null;

  const sorted = [...items].sort((a, b) => a.zIndex - b.zIndex);

  const updateItem = (id: string, patch: Partial<CanvasImageItem>) => {
    onChangeItems(items.map((it) => (it.id === id ? { ...it, ...patch } : it)));
  };

  const applyPresetSize = (item: CanvasImageItem, preset: 'S' | 'M' | 'L') => {
    const ratio = preset === 'S' ? 0.34 : preset === 'M' ? 0.56 : 0.86;
    const maxW = Math.max(160, containerWidth - 24);
    const nextW = Math.min(maxW, Math.max(110, Math.round(maxW * ratio)));
    const nextH = Math.max(70, Math.round(nextW / Math.max(0.2, item.aspectRatio)));
    updateItem(item.id, { width: nextW, height: nextH });
  };

  const reorder = (item: CanvasImageItem, direction: 'up' | 'down') => {
    const ordered = [...items].sort((a, b) => a.zIndex - b.zIndex);
    const idx = ordered.findIndex((i) => i.id === item.id);
    if (idx === -1) return;
    const targetIdx = direction === 'up' ? idx + 1 : idx - 1;
    if (targetIdx < 0 || targetIdx >= ordered.length) return;
    const swapped = [...ordered];
    const tmp = swapped[idx];
    swapped[idx] = swapped[targetIdx];
    swapped[targetIdx] = tmp;
    onChangeItems(swapped.map((it, i) => ({ ...it, zIndex: i + 1 })));
  };

  return (
    <div className="pointer-events-none absolute inset-0 z-10 overflow-visible">
      {sorted.map((item) => (
        <CanvasDraggableCard
          key={item.id}
          item={item}
          src={imageDataUrls[item.imageId]}
          selected={selectedItemId === item.id}
          maxWidth={Math.max(240, containerWidth - 16)}
          onSelect={() => onSelectItem(item.id)}
          onChange={(patch) => updateItem(item.id, patch)}
          onPreset={(p) => applyPresetSize(item, p)}
          onForward={() => reorder(item, 'up')}
          onBackward={() => reorder(item, 'down')}
          onCrop={() => onCropItem(item)}
          onReplace={() => onReplaceItem(item)}
          onDelete={() => onDeleteItem(item)}
        />
      ))}
    </div>
  );
}

function CanvasDraggableCard({
  item,
  src,
  selected,
  maxWidth,
  onSelect,
  onChange,
  onPreset,
  onForward,
  onBackward,
  onCrop,
  onReplace,
  onDelete,
}: {
  item: CanvasImageItem;
  src?: string;
  selected: boolean;
  maxWidth: number;
  onSelect: () => void;
  onChange: (patch: Partial<CanvasImageItem>) => void;
  onPreset: (p: 'S' | 'M' | 'L') => void;
  onForward: () => void;
  onBackward: () => void;
  onCrop: () => void;
  onReplace: () => void;
  onDelete: () => void;
}) {
  const [dragging, setDragging] = useState(false);
  const [zoomOpen, setZoomOpen] = useState(false);

  const clampedW = Math.min(item.width, maxWidth);
  const clampedH = item.lockAspectRatio
    ? Math.max(60, Math.round(clampedW / Math.max(0.2, item.aspectRatio)))
    : item.height;

  const startMove = (e: React.PointerEvent) => {
    e.preventDefault();
    e.stopPropagation();
    onSelect();
    setDragging(true);
    const startX = e.clientX;
    const startY = e.clientY;
    const initX = item.x;
    const initY = item.y;

    const onMove = (ev: PointerEvent) => {
      const nextX = Math.max(
        4,
        Math.min(maxWidth - clampedW + 4, initX + (ev.clientX - startX))
      );
      const nextY = Math.max(4, initY + (ev.clientY - startY));
      onChange({ x: Math.round(nextX), y: Math.round(nextY) });
    };
    const onUp = () => {
      setDragging(false);
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  };

  const startResize = (
    corner: 'tl' | 'tr' | 'bl' | 'br',
    e: React.PointerEvent
  ) => {
    e.preventDefault();
    e.stopPropagation();
    const startX = e.clientX;
    const startY = e.clientY;
    const initX = item.x;
    const initY = item.y;
    const initW = clampedW;
    const initH = clampedH;

    const onMove = (ev: PointerEvent) => {
      const dx = ev.clientX - startX;
      const dy = ev.clientY - startY;

      let nextW = initW;
      let nextH = initH;
      let nextX = initX;
      let nextY = initY;

      if (corner === 'br') {
        nextW = Math.max(96, Math.min(maxWidth, initW + dx));
        nextH = item.lockAspectRatio
          ? Math.max(60, Math.round(nextW / Math.max(0.2, item.aspectRatio)))
          : Math.max(60, initH + dy);
      } else if (corner === 'tr') {
        nextW = Math.max(96, Math.min(maxWidth, initW + dx));
        nextH = item.lockAspectRatio
          ? Math.max(60, Math.round(nextW / Math.max(0.2, item.aspectRatio)))
          : Math.max(60, initH - dy);
        nextY = Math.max(4, initY + (initH - nextH));
      } else if (corner === 'bl') {
        nextW = Math.max(96, Math.min(maxWidth, initW - dx));
        nextX = Math.max(4, initX + (initW - nextW));
        nextH = item.lockAspectRatio
          ? Math.max(60, Math.round(nextW / Math.max(0.2, item.aspectRatio)))
          : Math.max(60, initH + dy);
      } else {
        nextW = Math.max(96, Math.min(maxWidth, initW - dx));
        nextX = Math.max(4, initX + (initW - nextW));
        nextH = item.lockAspectRatio
          ? Math.max(60, Math.round(nextW / Math.max(0.2, item.aspectRatio)))
          : Math.max(60, initH - dy);
        nextY = Math.max(4, initY + (initH - nextH));
      }

      onChange({
        x: Math.round(nextX),
        y: Math.round(nextY),
        width: Math.round(nextW),
        height: Math.round(nextH),
      });
    };

    const onUp = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  };

  return (
    <div
      style={{
        left: item.x,
        top: item.y,
        width: clampedW,
        height: clampedH,
        zIndex: item.zIndex + (selected ? 20 : 0),
      }}
      onPointerDown={startMove}
      className={`pointer-events-auto absolute select-none rounded-lg border-2 bg-[#FFF9F0] shadow-md transition-shadow ${
        selected
          ? 'border-[#704628] shadow-lg'
          : 'border-[#D6BE9F] hover:border-[#8C6B51]'
      } ${dragging ? 'cursor-grabbing opacity-95' : 'cursor-grab'}`}
    >
      {src ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={src}
          alt="Journal chart screenshot"
          draggable={false}
          className={`h-full w-full rounded-[6px] ${
            item.lockAspectRatio ? 'object-contain' : 'object-fill'
          }`}
        />
      ) : (
        <div className="flex h-full w-full items-center justify-center text-xs text-[#8C6B51]">
          Loading image...
        </div>
      )}

      {selected && (
        <>
          {/* Contextual mini control bar */}
          <div
            onPointerDown={(e) => e.stopPropagation()}
            className="absolute -top-10 left-0 flex items-center gap-1 rounded-full border border-[#D6BE9F] bg-[#FFF9F0] px-2 py-1 text-[11px] font-semibold text-[#68472E] shadow-md whitespace-nowrap"
          >
            <button
              type="button"
              onClick={() =>
                onChange({ lockAspectRatio: !item.lockAspectRatio })
              }
              title={
                item.lockAspectRatio
                  ? 'Aspect ratio locked (click to stretch)'
                  : 'Free stretch'
              }
              className="rounded p-1 hover:bg-[#F0E1CC]"
            >
              {item.lockAspectRatio ? (
                <Lock className="h-3.5 w-3.5 text-[#704628]" />
              ) : (
                <Unlock className="h-3.5 w-3.5 text-[#A64B3A]" />
              )}
            </button>
            <span className="h-3.5 w-px bg-[#E1CCB0]" />
            {(['S', 'M', 'L'] as const).map((sz) => (
              <button
                key={sz}
                type="button"
                onClick={() => onPreset(sz)}
                className="rounded px-1.5 py-0.5 hover:bg-[#F0E1CC]"
              >
                {sz}
              </button>
            ))}
            <span className="h-3.5 w-px bg-[#E1CCB0]" />
            <button
              type="button"
              onClick={() => setZoomOpen(true)}
              title="Inspect full-res chart"
              className="rounded p-1 hover:bg-[#F0E1CC]"
            >
              <Maximize2 className="h-3.5 w-3.5" />
            </button>
            <button
              type="button"
              onClick={onCrop}
              title="Crop"
              className="rounded p-1 hover:bg-[#F0E1CC]"
            >
              <Crop className="h-3.5 w-3.5" />
            </button>
            <button
              type="button"
              onClick={onReplace}
              title="Replace"
              className="rounded p-1 hover:bg-[#F0E1CC]"
            >
              <ImagePlus className="h-3.5 w-3.5" />
            </button>
            <button
              type="button"
              onClick={onForward}
              title="Bring Forward"
              className="rounded p-1 hover:bg-[#F0E1CC]"
            >
              <ArrowUp className="h-3.5 w-3.5" />
            </button>
            <button
              type="button"
              onClick={onBackward}
              title="Send Backward"
              className="rounded p-1 hover:bg-[#F0E1CC]"
            >
              <ArrowDown className="h-3.5 w-3.5" />
            </button>
            <button
              type="button"
              onClick={onDelete}
              title="Delete screenshot"
              className="rounded p-1 text-[#A64B3A] hover:bg-[#A64B3A]/10"
            >
              <Trash2 className="h-3.5 w-3.5" />
            </button>
          </div>

          {/* 4-corner resize handles */}
          {(
            [
              { c: 'tl', cls: '-top-1.5 -left-1.5 cursor-nwse-resize' },
              { c: 'tr', cls: '-top-1.5 -right-1.5 cursor-nesw-resize' },
              { c: 'bl', cls: '-bottom-1.5 -left-1.5 cursor-nesw-resize' },
              { c: 'br', cls: '-bottom-1.5 -right-1.5 cursor-nwse-resize' },
            ] as const
          ).map(({ c, cls }) => (
            <div
              key={c}
              onPointerDown={(e) => startResize(c, e)}
              className={`absolute h-3.5 w-3.5 rounded-full border-2 border-[#704628] bg-[#FFF9F0] shadow ${cls}`}
            />
          ))}
        </>
      )}

      {zoomOpen && src && (
        <div
          onPointerDown={(e) => e.stopPropagation()}
          onClick={() => setZoomOpen(false)}
          className="fixed inset-0 z-50 flex items-center justify-center bg-[#432815]/85 p-6 backdrop-blur-[2px]"
        >
          <button
            type="button"
            onClick={() => setZoomOpen(false)}
            aria-label="Close chart preview"
            className="absolute top-5 right-5 rounded-full bg-[#FFF9F0] p-2 text-[#432815] shadow-md hover:bg-[#F0E1CC]"
          >
            <X className="h-5 w-5" />
          </button>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={src}
            alt="Full resolution chart"
            onClick={(e) => e.stopPropagation()}
            className="max-h-[90vh] max-w-[92vw] rounded-xl border border-[#D6BE9F] bg-[#FFF9F0] object-contain shadow-2xl"
          />
        </div>
      )}
    </div>
  );
}
