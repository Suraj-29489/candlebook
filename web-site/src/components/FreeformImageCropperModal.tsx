'use client';

import React, { useEffect, useRef, useState } from 'react';
import {
  Check,
  Eye,
  RotateCcw,
  RotateCw,
  X,
} from 'lucide-react';
import {
  CHART_WEBP_QUALITY,
  clampAspectDimensions,
  MAX_CHART_IMAGE_DIMENSION,
} from '@/lib/imageUtils';

export interface CroppedImageResult {
  blob: Blob;
  dataUrl: string;
  width: number;
  height: number;
  filename: string | null;
}

interface NormRect {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

type DragTarget =
  | 'none'
  | 'tl'
  | 'tr'
  | 'bl'
  | 'br'
  | 't'
  | 'b'
  | 'l'
  | 'r'
  | 'move';

const DEFAULT_RECT: NormRect = {
  left: 0.06,
  top: 0.06,
  right: 0.94,
  bottom: 0.94,
};

export function FreeformImageCropperModal({
  fileOrDataUrl,
  filename,
  onCancel,
  onConfirm,
}: {
  fileOrDataUrl: File | string;
  filename: string | null;
  onCancel: () => void;
  onConfirm: (result: CroppedImageResult) => void;
}) {
  const [workingUrl, setWorkingUrl] = useState<string | null>(null);
  const [imgSize, setImgSize] = useState<{ w: number; h: number }>({ w: 0, h: 0 });
  const [cropRect, setCropRect] = useState<NormRect>(DEFAULT_RECT);
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [showPreview, setShowPreview] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const stageRef = useRef<HTMLDivElement | null>(null);
  const dragStateRef = useRef<{
    target: DragTarget;
    startX: number;
    startY: number;
    startRect: NormRect;
  }>({
    target: 'none',
    startX: 0,
    startY: 0,
    startRect: DEFAULT_RECT,
  });

  // Load initial image and downscale to max 1800px
  useEffect(() => {
    let active = true;
    const load = async () => {
      try {
        const srcUrl =
          typeof fileOrDataUrl === 'string'
            ? fileOrDataUrl
            : await new Promise<string>((resolve, reject) => {
                const reader = new FileReader();
                reader.onloadend = () => resolve(String(reader.result || ''));
                reader.onerror = () => reject(new Error('Could not read file'));
                reader.readAsDataURL(fileOrDataUrl);
              });

        const img = await loadImageElement(srcUrl);
        const maxDim = 1920;
        let targetW = img.naturalWidth;
        let targetH = img.naturalHeight;
        if (targetW > maxDim || targetH > maxDim) {
          if (targetW >= targetH) {
            targetH = Math.round((targetH * maxDim) / targetW);
            targetW = maxDim;
          } else {
            targetW = Math.round((targetW * maxDim) / targetH);
            targetH = maxDim;
          }
        }
        const canvas = document.createElement('canvas');
        canvas.width = targetW;
        canvas.height = targetH;
        const ctx = canvas.getContext('2d');
        if (!ctx) throw new Error('Canvas unavailable');
        ctx.drawImage(img, 0, 0, targetW, targetH);

        if (!active) return;
        setWorkingUrl(canvas.toDataURL('image/png'));
        setImgSize({ w: targetW, h: targetH });
        setCropRect(DEFAULT_RECT);
      } catch (e) {
        if (!active) return;
        setError(e instanceof Error ? e.message : 'Unable to load image');
      }
    };
    void load();
    return () => {
      active = false;
    };
  }, [fileOrDataUrl]);

  const rotate90 = async (clockwise: boolean) => {
    if (!workingUrl) return;
    const img = await loadImageElement(workingUrl);
    const canvas = document.createElement('canvas');
    canvas.width = img.naturalHeight;
    canvas.height = img.naturalWidth;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.translate(canvas.width / 2, canvas.height / 2);
    ctx.rotate((clockwise ? 90 : -90) * (Math.PI / 180));
    ctx.drawImage(img, -img.naturalWidth / 2, -img.naturalHeight / 2);
    setWorkingUrl(canvas.toDataURL('image/png'));
    setImgSize({ w: canvas.width, h: canvas.height });
    setCropRect(DEFAULT_RECT);
    setShowPreview(false);
    setPreviewUrl(null);
  };

  const buildCropResult = async (): Promise<CroppedImageResult | null> => {
    if (!workingUrl) return null;
    const img = await loadImageElement(workingUrl);
    const left = Math.max(0, Math.round(cropRect.left * img.naturalWidth));
    const top = Math.max(0, Math.round(cropRect.top * img.naturalHeight));
    const right = Math.min(
      img.naturalWidth,
      Math.max(left + 4, Math.round(cropRect.right * img.naturalWidth))
    );
    const bottom = Math.min(
      img.naturalHeight,
      Math.max(top + 4, Math.round(cropRect.bottom * img.naturalHeight))
    );
    const rawW = Math.max(4, right - left);
    const rawH = Math.max(4, bottom - top);
    const target = clampAspectDimensions(rawW, rawH, MAX_CHART_IMAGE_DIMENSION);

    const canvas = document.createElement('canvas');
    canvas.width = target.width;
    canvas.height = target.height;
    const ctx = canvas.getContext('2d');
    if (!ctx) return null;
    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = 'high';
    ctx.drawImage(img, left, top, rawW, rawH, 0, 0, target.width, target.height);

    const blob = await new Promise<Blob>((resolve) => {
      canvas.toBlob(
        (b) => {
          if (b) {
            resolve(b);
            return;
          }
          canvas.toBlob(
            (pngBlob) => resolve(pngBlob ?? new Blob()),
            'image/png'
          );
        },
        'image/webp',
        CHART_WEBP_QUALITY
      );
    });

    const dataUrl = await new Promise<string>((resolve) => {
      const reader = new FileReader();
      reader.onloadend = () => resolve(String(reader.result || ''));
      reader.onerror = () => resolve(canvas.toDataURL('image/png'));
      reader.readAsDataURL(blob);
    });

    return {
      blob,
      dataUrl,
      width: target.width,
      height: target.height,
      filename,
    };
  };

  const handleTogglePreview = async () => {
    if (showPreview) {
      setShowPreview(false);
      return;
    }
    const res = await buildCropResult();
    if (res) {
      setPreviewUrl(res.dataUrl);
      setShowPreview(true);
    }
  };

  const handleApply = async () => {
    const res = await buildCropResult();
    if (res) onConfirm(res);
  };

  const startDrag = (target: DragTarget, e: React.PointerEvent) => {
    e.preventDefault();
    e.stopPropagation();
    dragStateRef.current = {
      target,
      startX: e.clientX,
      startY: e.clientY,
      startRect: { ...cropRect },
    };

    const onMove = (ev: PointerEvent) => {
      const stage = stageRef.current;
      if (!stage) return;
      const bounds = stage.getBoundingClientRect();
      if (bounds.width <= 0 || bounds.height <= 0) return;

      const dx = (ev.clientX - dragStateRef.current.startX) / bounds.width;
      const dy = (ev.clientY - dragStateRef.current.startY) / bounds.height;
      const s = dragStateRef.current.startRect;
      const minSpan = 0.08;

      let next: NormRect = { ...s };
      switch (dragStateRef.current.target) {
        case 'move': {
          const w = s.right - s.left;
          const h = s.bottom - s.top;
          const nl = Math.min(Math.max(0, s.left + dx), 1 - w);
          const nt = Math.min(Math.max(0, s.top + dy), 1 - h);
          next = { left: nl, top: nt, right: nl + w, bottom: nt + h };
          break;
        }
        case 'tl':
          next.left = Math.min(Math.max(0, s.left + dx), s.right - minSpan);
          next.top = Math.min(Math.max(0, s.top + dy), s.bottom - minSpan);
          break;
        case 'tr':
          next.right = Math.max(Math.min(1, s.right + dx), s.left + minSpan);
          next.top = Math.min(Math.max(0, s.top + dy), s.bottom - minSpan);
          break;
        case 'bl':
          next.left = Math.min(Math.max(0, s.left + dx), s.right - minSpan);
          next.bottom = Math.max(Math.min(1, s.bottom + dy), s.top + minSpan);
          break;
        case 'br':
          next.right = Math.max(Math.min(1, s.right + dx), s.left + minSpan);
          next.bottom = Math.max(Math.min(1, s.bottom + dy), s.top + minSpan);
          break;
        case 't':
          next.top = Math.min(Math.max(0, s.top + dy), s.bottom - minSpan);
          break;
        case 'b':
          next.bottom = Math.max(Math.min(1, s.bottom + dy), s.top + minSpan);
          break;
        case 'l':
          next.left = Math.min(Math.max(0, s.left + dx), s.right - minSpan);
          break;
        case 'r':
          next.right = Math.max(Math.min(1, s.right + dx), s.left + minSpan);
          break;
      }
      setCropRect(next);
    };

    const onUp = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };

    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-[#432815]/55 p-4 backdrop-blur-[2px]">
      <div className="cb-notebook-card flex max-h-[92vh] w-full max-w-3xl flex-col overflow-hidden bg-[#FFF9F0]">
        {/* Header */}
        <div className="flex items-center justify-between border-b border-[#E1CCB0] px-5 py-3.5">
          <div>
            <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
              Crop Chart Screenshot
            </h2>
            <p className="text-xs text-[#8C6B51]">
              Drag any corner or edge freely — no aspect ratio lock.
            </p>
          </div>
          <button
            type="button"
            onClick={onCancel}
            className="rounded-lg p-1.5 text-[#8C6B51] hover:bg-[#F0E1CC]"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {/* Canvas Stage */}
        <div className="flex flex-1 items-center justify-center overflow-auto bg-[#F4E9D9] p-5">
          {error ? (
            <p className="text-sm font-medium text-[#A64B3A]">{error}</p>
          ) : !workingUrl ? (
            <p className="text-sm text-[#8C6B51]">Preparing image...</p>
          ) : showPreview && previewUrl ? (
            <div className="text-center">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={previewUrl}
                alt="Cropped preview"
                className="max-h-[55vh] rounded-lg border border-[#D6BE9F] shadow-md"
              />
              <p className="mt-2 text-xs text-[#8C6B51]">Crop Preview</p>
            </div>
          ) : (
            <div
              ref={stageRef}
              className="relative inline-block max-h-[56vh] max-w-full select-none overflow-hidden rounded-lg border border-[#D6BE9F] shadow-md"
            >
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={workingUrl}
                alt="Source to crop"
                draggable={false}
                className="block max-h-[56vh] max-w-full object-contain"
              />

              {/* Outside crop shade */}
              <div
                onPointerDown={(e) => startDrag('move', e)}
                style={{
                  left: `${cropRect.left * 100}%`,
                  top: `${cropRect.top * 100}%`,
                  width: `${(cropRect.right - cropRect.left) * 100}%`,
                  height: `${(cropRect.bottom - cropRect.top) * 100}%`,
                  boxShadow: '0 0 0 9999px rgba(67, 40, 21, 0.45)',
                }}
                className="absolute cursor-move border-2 border-[#FFF9F0]"
              >
                {/* Rule of thirds guide lines */}
                <div className="pointer-events-none absolute inset-x-0 top-1/3 h-px bg-white/30" />
                <div className="pointer-events-none absolute inset-x-0 top-2/3 h-px bg-white/30" />
                <div className="pointer-events-none absolute inset-y-0 left-1/3 w-px bg-white/30" />
                <div className="pointer-events-none absolute inset-y-0 left-2/3 w-px bg-white/30" />

                {/* Corner handles */}
                <Handle target="tl" pos="-top-2 -left-2 cursor-nwse-resize" onDown={startDrag} />
                <Handle target="tr" pos="-top-2 -right-2 cursor-nesw-resize" onDown={startDrag} />
                <Handle target="bl" pos="-bottom-2 -left-2 cursor-nesw-resize" onDown={startDrag} />
                <Handle target="br" pos="-bottom-2 -right-2 cursor-nwse-resize" onDown={startDrag} />

                {/* Edge handles */}
                <Handle target="t" pos="-top-1.5 left-1/2 -translate-x-1/2 cursor-ns-resize" onDown={startDrag} />
                <Handle target="b" pos="-bottom-1.5 left-1/2 -translate-x-1/2 cursor-ns-resize" onDown={startDrag} />
                <Handle target="l" pos="-left-1.5 top-1/2 -translate-y-1/2 cursor-ew-resize" onDown={startDrag} />
                <Handle target="r" pos="-right-1.5 top-1/2 -translate-y-1/2 cursor-ew-resize" onDown={startDrag} />
              </div>
            </div>
          )}
        </div>

        {/* Footer controls */}
        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-[#E1CCB0] px-5 py-3.5">
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => void rotate90(false)}
              className="inline-flex items-center gap-1 rounded-lg border border-[#D6BE9F] px-2.5 py-1.5 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
            >
              <RotateCcw className="h-3.5 w-3.5" />
              <span>Rotate Left</span>
            </button>
            <button
              type="button"
              onClick={() => void rotate90(true)}
              className="inline-flex items-center gap-1 rounded-lg border border-[#D6BE9F] px-2.5 py-1.5 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
            >
              <RotateCw className="h-3.5 w-3.5" />
              <span>Rotate Right</span>
            </button>
            <button
              type="button"
              onClick={() => {
                setCropRect(DEFAULT_RECT);
                setShowPreview(false);
              }}
              className="rounded-lg border border-[#D6BE9F] px-2.5 py-1.5 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
            >
              Reset
            </button>
            <button
              type="button"
              onClick={() => void handleTogglePreview()}
              className={`inline-flex items-center gap-1 rounded-lg border px-2.5 py-1.5 text-xs font-semibold ${
                showPreview
                  ? 'border-[#704628] bg-[#704628] text-[#FFF9F0]'
                  : 'border-[#D6BE9F] text-[#68472E] hover:bg-[#F0E1CC]'
              }`}
            >
              <Eye className="h-3.5 w-3.5" />
              <span>{showPreview ? 'Edit Crop' : 'Preview'}</span>
            </button>
            {imgSize.w > 0 && (
              <span className="text-[11px] text-[#8C6B51]">
                {Math.round((cropRect.right - cropRect.left) * imgSize.w)} ×{' '}
                {Math.round((cropRect.bottom - cropRect.top) * imgSize.h)} px
              </span>
            )}
          </div>

          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={onCancel}
              className="rounded-xl border border-[#D6BE9F] px-4 py-2 text-xs font-semibold text-[#68472E] hover:bg-[#F0E1CC]"
            >
              Cancel
            </button>
            <button
              type="button"
              onClick={() => void handleApply()}
              disabled={!workingUrl}
              className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-4 py-2 text-xs font-semibold text-[#FFF9F0] shadow-sm hover:bg-[#5D3920] disabled:opacity-50"
            >
              <Check className="h-3.5 w-3.5" />
              <span>Insert Screenshot</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}

function Handle({
  target,
  pos,
  onDown,
}: {
  target: DragTarget;
  pos: string;
  onDown: (target: DragTarget, e: React.PointerEvent) => void;
}) {
  return (
    <div
      onPointerDown={(e) => onDown(target, e)}
      className={`absolute h-3.5 w-3.5 rounded-full border-2 border-[#704628] bg-[#FFF9F0] shadow ${pos}`}
    />
  );
}

function loadImageElement(src: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.onload = () => resolve(img);
    img.onerror = () => reject(new Error('Failed to decode image'));
    img.src = src;
  });
}
