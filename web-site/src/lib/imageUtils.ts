'use client';

export const MAX_CHART_IMAGE_DIMENSION = 1920;
export const CHART_WEBP_QUALITY = 0.81;

export interface WebpConversionResult {
  blob: Blob;
  bytes: Uint8Array;
  dataUrl: string;
  width: number;
  height: number;
  mimeType: 'image/webp' | 'image/png';
  extension: 'webp' | 'png';
}

export function isWebpBytes(bytes: Uint8Array): boolean {
  return (
    bytes.length >= 12 &&
    bytes[0] === 0x52 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x46 &&
    bytes[8] === 0x57 &&
    bytes[9] === 0x45 &&
    bytes[10] === 0x42 &&
    bytes[11] === 0x50
  );
}

export function isWebpDataUrl(dataUrl: string): boolean {
  return /^data:image\/webp\b/i.test(dataUrl.trim());
}

export function clampAspectDimensions(
  width: number,
  height: number,
  maxDimension = MAX_CHART_IMAGE_DIMENSION
): { width: number; height: number } {
  const safeW = Math.max(1, Math.round(width));
  const safeH = Math.max(1, Math.round(height));
  if (safeW <= maxDimension && safeH <= maxDimension) {
    return { width: safeW, height: safeH };
  }
  if (safeW >= safeH) {
    return {
      width: maxDimension,
      height: Math.max(1, Math.round((safeH * maxDimension) / safeW)),
    };
  }
  return {
    width: Math.max(1, Math.round((safeW * maxDimension) / safeH)),
    height: maxDimension,
  };
}

export async function blobToDataUrl(blob: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onloadend = () => resolve(String(reader.result || ''));
    reader.onerror = () => reject(new Error('Failed to encode image data URL'));
    reader.readAsDataURL(blob);
  });
}

export function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

export async function dataUrlOrBlobToBlob(input: Blob | string): Promise<Blob> {
  if (typeof input !== 'string') return input;
  const resp = await fetch(input);
  return resp.blob();
}

/**
 * Automatically converts & compresses any screenshot (PNG/JPG/BMP/WebP/data URL)
 * to WebP (quality ~81%, max width/height 1920px) using OffscreenCanvas when
 * available, falling back cleanly to HTMLCanvasElement.
 */
export async function convertImageToWebp(
  input: Blob | Uint8Array | string,
  opts?: {
    maxDimension?: number;
    quality?: number;
  }
): Promise<WebpConversionResult> {
  const maxDimension = opts?.maxDimension ?? MAX_CHART_IMAGE_DIMENSION;
  const quality = opts?.quality ?? CHART_WEBP_QUALITY;

  const sourceBlob =
    input instanceof Uint8Array
      ? new Blob([new Uint8Array(input)], { type: 'image/png' })
      : await dataUrlOrBlobToBlob(input);

  // Use OffscreenCanvas + createImageBitmap when available for fast conversion
  if (
    typeof createImageBitmap === 'function' &&
    typeof OffscreenCanvas !== 'undefined'
  ) {
    try {
      const bitmap = await createImageBitmap(sourceBlob);
      try {
        const target = clampAspectDimensions(
          bitmap.width,
          bitmap.height,
          maxDimension
        );
        const canvas = new OffscreenCanvas(target.width, target.height);
        const ctx = canvas.getContext('2d');
        if (ctx) {
          ctx.imageSmoothingEnabled = true;
          ctx.imageSmoothingQuality = 'high';
          ctx.drawImage(bitmap, 0, 0, target.width, target.height);
          const outBlob = await canvas.convertToBlob({
            type: 'image/webp',
            quality,
          });
          const buf = await outBlob.arrayBuffer();
          const bytes = new Uint8Array(buf);
          const isActualWebp =
            outBlob.type === 'image/webp' || isWebpBytes(bytes);
          return {
            blob: outBlob,
            bytes,
            dataUrl: await blobToDataUrl(outBlob),
            width: target.width,
            height: target.height,
            mimeType: isActualWebp ? 'image/webp' : 'image/png',
            extension: isActualWebp ? 'webp' : 'png',
          };
        }
      } finally {
        bitmap.close();
      }
    } catch {
      // Fall through to HTMLCanvasElement path below
    }
  }

  // Browser HTMLImageElement + HTMLCanvasElement fallback
  const objectUrl = URL.createObjectURL(sourceBlob);
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image();
      el.onload = () => resolve(el);
      el.onerror = () => reject(new Error('Unable to decode image'));
      el.src = objectUrl;
    });

    const target = clampAspectDimensions(
      img.naturalWidth || 1,
      img.naturalHeight || 1,
      maxDimension
    );
    const canvas = document.createElement('canvas');
    canvas.width = target.width;
    canvas.height = target.height;
    const ctx = canvas.getContext('2d');
    if (!ctx) {
      const fallbackBytes = new Uint8Array(await sourceBlob.arrayBuffer());
      return {
        blob: sourceBlob,
        bytes: fallbackBytes,
        dataUrl: await blobToDataUrl(sourceBlob),
        width: img.naturalWidth || 0,
        height: img.naturalHeight || 0,
        mimeType: 'image/png',
        extension: 'png',
      };
    }

    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = 'high';
    ctx.drawImage(img, 0, 0, target.width, target.height);

    const outBlob = await new Promise<Blob>((resolve) => {
      canvas.toBlob(
        (b) => {
          if (b && b.size > 0) {
            resolve(b);
            return;
          }
          canvas.toBlob(
            (png) => resolve(png ?? sourceBlob),
            'image/png'
          );
        },
        'image/webp',
        quality
      );
    });

    const bytes = new Uint8Array(await outBlob.arrayBuffer());
    const isActualWebp = outBlob.type === 'image/webp' || isWebpBytes(bytes);
    return {
      blob: outBlob,
      bytes,
      dataUrl: await blobToDataUrl(outBlob),
      width: target.width,
      height: target.height,
      mimeType: isActualWebp ? 'image/webp' : 'image/png',
      extension: isActualWebp ? 'webp' : 'png',
    };
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}
