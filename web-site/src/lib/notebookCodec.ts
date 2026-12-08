import {
  CanvasImageItem,
  DecodedNotebookDocument,
  JournalImageRecord,
  QuillDeltaOp,
} from '@/types/journal';

export type { QuillDeltaOp };

export type ImageSizePreset = 'S' | 'M' | 'L';

export interface CandlebookImageBlockPayload {
  imageId: string;
  storagePath?: string;
  displayWidth: number;
  sizePreset: ImageSizePreset;
  caption?: string;
}

export interface InlineDocumentImage {
  imageId: string;
  src: string;
  mimeType: string;
  extension: 'webp' | 'png' | 'jpg';
  isDataUri: boolean;
  storagePath?: string;
  displayWidth?: number;
  sizePreset?: ImageSizePreset;
}

const ALLOWED_INLINE_ATTRS = new Set([
  'bold',
  'italic',
  'underline',
  'strike',
  'code',
  'color',
  'background',
  'header',
  'size',
  'list',
  'align',
  'script',
  'indent',
  'blockquote',
  'code-block',
  'link',
  'font',
  'direction',
  'small',
  'line-height',
]);

export function sizePresetFromWidth(width?: number | null): ImageSizePreset {
  const w = typeof width === 'number' && Number.isFinite(width) ? width : 420;
  if (w <= 280) return 'S';
  if (w <= 480) return 'M';
  return 'L';
}

export function widthForSizePreset(preset: ImageSizePreset): number {
  switch (preset) {
    case 'S':
      return 260;
    case 'L':
      return 640;
    case 'M':
    default:
      return 420;
  }
}

export function defaultDeltaOps(): QuillDeltaOp[] {
  return [{ insert: '\n' }];
}

export function normalizeImageBlockPayload(raw: unknown): CandlebookImageBlockPayload | null {
  let obj: Record<string, unknown> | null = null;
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      if (parsed && typeof parsed === 'object') {
        obj = parsed as Record<string, unknown>;
      }
    } catch {
      return null;
    }
  } else if (raw && typeof raw === 'object') {
    obj = raw as Record<string, unknown>;
  }
  if (!obj) return null;

  const imageId = String(obj.imageId ?? obj.id ?? '').trim();
  if (!imageId) return null;

  const rawWidth = Number(obj.displayWidth ?? obj.width ?? 420);
  const displayWidth =
    Number.isFinite(rawWidth) && rawWidth > 0
      ? Math.min(720, Math.max(180, Math.round(rawWidth)))
      : 420;
  const rawPreset = String(obj.sizePreset ?? '').trim().toUpperCase();
  const sizePreset: ImageSizePreset =
    rawPreset === 'S' || rawPreset === 'M' || rawPreset === 'L'
      ? rawPreset
      : sizePresetFromWidth(displayWidth);

  const storagePath =
    typeof obj.storagePath === 'string' && obj.storagePath.trim()
      ? obj.storagePath.trim()
      : undefined;
  const caption =
    typeof obj.caption === 'string' && obj.caption.trim()
      ? obj.caption.trim()
      : undefined;

  return {
    imageId,
    ...(storagePath ? { storagePath } : {}),
    displayWidth,
    sizePreset,
    ...(caption ? { caption } : {}),
  };
}

function sanitizeOpAttributes(
  raw: Record<string, unknown> | undefined
): Record<string, unknown> | undefined {
  if (!raw || typeof raw !== 'object') return undefined;
  const clean: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(raw)) {
    if (v === null || v === undefined || v === false) continue;
    // Strip floating / absolute / erratic layout attributes (`float`, `position`,
    // `style`, `x`, `y`, `width`, `height`, `top`, `left`, `zIndex`, etc.)
    if (!ALLOWED_INLINE_ATTRS.has(k)) continue;
    clean[k] = v;
  }
  return Object.keys(clean).length > 0 ? clean : undefined;
}

export function normalizeDeltaOps(raw: unknown): QuillDeltaOp[] {
  if (!Array.isArray(raw) || raw.length === 0) {
    return defaultDeltaOps();
  }
  const ops: QuillDeltaOp[] = [];
  for (const item of raw) {
    if (!item || typeof item !== 'object' || !('insert' in item)) continue;
    const rec = item as Record<string, unknown>;
    const insertVal = rec.insert;

    if (typeof insertVal === 'string') {
      const cleanAttrs = sanitizeOpAttributes(
        rec.attributes as Record<string, unknown> | undefined
      );
      ops.push({
        insert: insertVal,
        ...(cleanAttrs ? { attributes: cleanAttrs } : {}),
      });
      continue;
    }

    if (insertVal && typeof insertVal === 'object') {
      const ins = insertVal as Record<string, unknown>;

      // Unpack Flutter Quill `custom` embed payloads (`candlebook_divider`, `candlebook_image`)
      let normalizedInsert: Record<string, unknown> = ins;
      if (typeof ins.custom === 'string') {
        try {
          const parsed = JSON.parse(ins.custom) as Record<string, unknown>;
          if ('candlebook_divider' in parsed) {
            normalizedInsert = { candlebook_divider: true };
          } else if ('candlebook_image' in parsed) {
            const payload = normalizeImageBlockPayload(parsed.candlebook_image);
            if (!payload) continue;
            normalizedInsert = { candlebook_image: payload };
          }
        } catch {
          // leave as-is if unrecognized
        }
      } else if ('candlebook_image' in ins) {
        const payload = normalizeImageBlockPayload(ins.candlebook_image);
        if (!payload) continue;
        normalizedInsert = { candlebook_image: payload };
      } else if ('candlebook_divider' in ins) {
        normalizedInsert = { candlebook_divider: true };
      } else if (typeof ins.image === 'string') {
        const src = ins.image.trim();
        if (!src) continue;
        normalizedInsert = { image: src };
      }

      // Ensure every block embed sits cleanly on its own line in flow
      if (ops.length > 0) {
        const prev = ops[ops.length - 1];
        if (typeof prev.insert !== 'string' || !prev.insert.endsWith('\n')) {
          ops.push({ insert: '\n' });
        }
      }
      ops.push({ insert: normalizedInsert });
    }
  }

  if (ops.length === 0) {
    return defaultDeltaOps();
  }
  const last = ops[ops.length - 1];
  if (typeof last.insert !== 'string' || !last.insert.endsWith('\n')) {
    ops.push({ insert: '\n' });
  }
  return ops;
}

export function normalizeCanvasImageItem(raw: unknown): CanvasImageItem | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const imageId =
    typeof r.imageId === 'string' && r.imageId.trim()
      ? r.imageId.trim()
      : typeof r.id === 'string' && r.id.trim()
        ? r.id.trim()
        : '';
  if (!imageId) return null;
  const id =
    typeof r.id === 'string' && r.id.trim() ? r.id.trim() : imageId;
  const width =
    typeof r.width === 'number' && Number.isFinite(r.width) ? r.width : 240;
  const height =
    typeof r.height === 'number' && Number.isFinite(r.height) ? r.height : 160;
  const rawAspect =
    typeof r.aspectRatio === 'number' && r.aspectRatio > 0
      ? r.aspectRatio
      : typeof r.naturalAspectRatio === 'number' && r.naturalAspectRatio > 0
        ? r.naturalAspectRatio
        : width / Math.max(1, height);
  const lock =
    typeof r.lockAspectRatio === 'boolean'
      ? r.lockAspectRatio
      : typeof r.lockAspect === 'boolean'
        ? r.lockAspect
        : true;
  return {
    id,
    imageId,
    ...(typeof r.storagePath === 'string' && r.storagePath
      ? { storagePath: r.storagePath }
      : {}),
    x: typeof r.x === 'number' && Number.isFinite(r.x) ? r.x : 16,
    y: typeof r.y === 'number' && Number.isFinite(r.y) ? r.y : 16,
    width: Math.max(80, width),
    height: Math.max(60, height),
    lockAspectRatio: lock,
    aspectRatio: rawAspect,
    zIndex: typeof r.zIndex === 'number' ? r.zIndex : 1,
  };
}

export function decodeNotebookDocument(
  rawJson: string | null | undefined
): DecodedNotebookDocument {
  if (!rawJson || !rawJson.trim()) {
    return { ops: defaultDeltaOps(), canvasImages: [] };
  }
  try {
    let parsed: unknown = JSON.parse(rawJson);
    if (typeof parsed === 'string' && parsed.trim()) {
      parsed = JSON.parse(parsed);
    }
    if (Array.isArray(parsed)) {
      return {
        ops: normalizeDeltaOps(parsed),
        canvasImages: [],
      };
    }
    if (parsed && typeof parsed === 'object') {
      const obj = parsed as Record<string, unknown>;
      let rawDelta: unknown = obj.delta ?? obj.ops ?? null;
      if (rawDelta && !Array.isArray(rawDelta) && typeof rawDelta === 'object') {
        rawDelta = (rawDelta as Record<string, unknown>).ops ?? null;
      }
      const rawImages = Array.isArray(obj.canvasImages) ? obj.canvasImages : [];
      const canvasImages = rawImages
        .map(normalizeCanvasImageItem)
        .filter((x): x is CanvasImageItem => x !== null)
        .sort((a, b) => a.zIndex - b.zIndex);

      return {
        ops: normalizeDeltaOps(rawDelta),
        canvasImages,
      };
    }
  } catch {
    return {
      ops: [{ insert: `${rawJson.trimEnd()}\n` }],
      canvasImages: [],
    };
  }
  return { ops: defaultDeltaOps(), canvasImages: [] };
}

/**
 * Self-healing document sanitizer:
 * 1. Normalizes malformed or floating image attributes into locked-in-flow
 *    `candlebook_image` block embeds.
 * 2. Migrates any legacy `canvasImages` (like Dec 7's 2nd floating image)
 *    cleanly into in-flow block nodes at the end of `ops` and clears `canvasImages`.
 * 3. Cross-checks non-deleted `extraImages` associated with the date and cleanly
 *    re-anchors any missing/orphaned image at the end of `ops` without deleting it.
 */
export function healToInFlowDocument(
  rawJson: string | null | undefined,
  opts: {
    extraImages?: JournalImageRecord[];
    deletedImageIds?: Set<string>;
  } = {}
): {
  ops: QuillDeltaOp[];
  contentJson: string;
  plainText: string;
  changed: boolean;
} {
  const decoded = decodeNotebookDocument(rawJson);
  const ops = [...decoded.ops];
  let changed = decoded.canvasImages.length > 0;
  const deletedIds = opts.deletedImageIds ?? new Set<string>();

  const existingIds = new Set(
    extractInlineImagesFromOps(ops).map((ii) => ii.imageId)
  );

  const appendBlock = (
    imageId: string,
    storagePath?: string,
    displayWidth?: number | null
  ) => {
    if (!imageId || deletedIds.has(imageId) || existingIds.has(imageId)) return;
    existingIds.add(imageId);
    if (ops.length > 0) {
      const last = ops[ops.length - 1];
      if (typeof last.insert !== 'string' || !last.insert.endsWith('\n')) {
        ops.push({ insert: '\n' });
      }
    }
    const w =
      typeof displayWidth === 'number' && Number.isFinite(displayWidth)
        ? Math.min(680, Math.max(200, Math.round(displayWidth)))
        : 420;
    ops.push({
      insert: {
        candlebook_image: {
          imageId,
          ...(storagePath ? { storagePath } : {}),
          displayWidth: w,
          sizePreset: sizePresetFromWidth(w),
        },
      },
    });
    ops.push({ insert: '\n' });
    changed = true;
  };

  if (decoded.canvasImages.length > 0) {
    const sorted = [...decoded.canvasImages].sort((a, b) =>
      a.y !== b.y ? a.y - b.y : a.zIndex - b.zIndex
    );
    for (const ci of sorted) {
      appendBlock(ci.imageId, ci.storagePath, ci.width);
    }
  }

  for (const img of opts.extraImages ?? []) {
    if (img.deletedAt) continue;
    appendBlock(img.id, img.storagePath, img.displayWidth);
  }

  const normalizedOps = normalizeDeltaOps(ops);
  const encoded = encodeNotebookDocument(normalizedOps, []);
  if (encoded !== rawJson) {
    changed = true;
  }
  return {
    ops: normalizedOps,
    contentJson: encoded,
    plainText: deltaToPlainText(normalizedOps),
    changed,
  };
}

export function encodeNotebookDocument(
  ops: QuillDeltaOp[],
  canvasImages: CanvasImageItem[] = []
): string {
  const normalizedOps = normalizeDeltaOps(ops);
  const normalizedImages = canvasImages.map((img) => ({
    id: img.id || img.imageId,
    imageId: img.imageId,
    ...(img.storagePath ? { storagePath: img.storagePath } : {}),
    x: img.x,
    y: img.y,
    width: img.width,
    height: img.height,
    lockAspectRatio: img.lockAspectRatio,
    lockAspect: img.lockAspectRatio,
    aspectRatio: img.aspectRatio,
    naturalAspectRatio: img.aspectRatio,
    zIndex: img.zIndex,
  }));
  return JSON.stringify({
    version: 2,
    delta: normalizedOps,
    canvasImages: normalizedImages,
  });
}

/**
 * Computes a deterministic cross-platform ID matching Flutter's
 * `NotebookDocumentCodec.deterministicInlineImageId` so Web and Android
 * assign the exact same imageId to any inline `data:image/...` embed.
 */
export function deterministicInlineImageId(rawSrc: string): string {
  const commaIdx = rawSrc.indexOf(',');
  const payload = commaIdx >= 0 ? rawSrc.slice(commaIdx + 1) : rawSrc;
  const normalized = payload.replace(/\s+/g, '');

  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b9;
  const len = normalized.length;
  for (let i = 0; i < len; i++) {
    const c = normalized.charCodeAt(i) & 0xff;
    h1 = Math.imul(h1 ^ c, 0x01000193) >>> 0;
    const rev = normalized.charCodeAt(len - 1 - i) & 0xff;
    h2 = Math.imul(h2 ^ rev, 0x01000193) >>> 0;
  }
  const p1 = h1.toString(16).padStart(8, '0');
  const p2 = h2.toString(16).padStart(8, '0');
  const pLen = len.toString(16).padStart(6, '0');
  return `inline-${p1}${p2}${pLen}`;
}

export function parseImageDataUri(dataUri: string): {
  bytes: Uint8Array;
  blob: Blob;
  mimeType: string;
  extension: 'webp' | 'png' | 'jpg';
} | null {
  const match = dataUri.match(
    /^data:image\/([a-zA-Z0-9.+-]+)(?:;[^,]*)?;base64,([\s\S]+)$/i
  );
  if (!match) return null;
  const subtype = match[1].toLowerCase();
  const base64Clean = match[2].replace(/\s+/g, '');
  let binary: string;
  try {
    binary = atob(base64Clean);
  } catch {
    return null;
  }
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  const mimeType =
    subtype === 'webp'
      ? 'image/webp'
      : subtype === 'jpeg' || subtype === 'jpg'
        ? 'image/jpeg'
        : 'image/png';
  const extension: 'webp' | 'png' | 'jpg' =
    subtype === 'webp'
      ? 'webp'
      : subtype === 'jpeg' || subtype === 'jpg'
        ? 'jpg'
        : 'png';
  return {
    bytes,
    blob: new Blob([bytes], { type: mimeType }),
    mimeType,
    extension,
  };
}

export function extractInlineImagesFromOps(
  ops: QuillDeltaOp[]
): InlineDocumentImage[] {
  const out: InlineDocumentImage[] = [];
  const seen = new Set<string>();

  for (const op of ops) {
    if (!op.insert || typeof op.insert !== 'object') continue;
    const ins = op.insert as Record<string, unknown>;

    if (typeof ins.image === 'string' && ins.image.trim()) {
      const src = ins.image.trim();
      let imageId = '';
      let mimeType = 'image/png';
      let extension: 'webp' | 'png' | 'jpg' = 'png';
      let isDataUri = false;

      if (src.startsWith('data:image/')) {
        isDataUri = true;
        imageId = deterministicInlineImageId(src);
        const lowerHeader = src.slice(0, 48).toLowerCase();
        if (lowerHeader.includes('image/webp')) {
          mimeType = 'image/webp';
          extension = 'webp';
        } else if (
          lowerHeader.includes('image/jpeg') ||
          lowerHeader.includes('image/jpg')
        ) {
          mimeType = 'image/jpeg';
          extension = 'jpg';
        }
      } else if (src.startsWith('candlebook://image/')) {
        imageId = src.slice('candlebook://image/'.length).trim();
        mimeType = 'image/webp';
        extension = 'webp';
      }

      if (imageId && !seen.has(imageId)) {
        seen.add(imageId);
        out.push({ imageId, src, mimeType, extension, isDataUri });
      }
      continue;
    }

    const customPayload =
      typeof ins.custom === 'string'
        ? (() => {
            try {
              const decoded = JSON.parse(ins.custom) as Record<string, unknown>;
              return decoded.candlebook_image;
            } catch {
              return null;
            }
          })()
        : ins.candlebook_image;

    if (customPayload) {
      const normalized = normalizeImageBlockPayload(customPayload);
      if (normalized && !seen.has(normalized.imageId)) {
        seen.add(normalized.imageId);
        out.push({
          imageId: normalized.imageId,
          src: `candlebook://image/${normalized.imageId}`,
          mimeType: 'image/webp',
          extension: 'webp',
          isDataUri: false,
          storagePath: normalized.storagePath,
          displayWidth: normalized.displayWidth,
          sizePreset: normalized.sizePreset,
        });
      }
    }
  }

  return out;
}

export function extractAllImageIdsFromContent(rawJson: string | null | undefined): string[] {
  const decoded = decodeNotebookDocument(rawJson);
  const seen = new Set<string>();
  const ids: string[] = [];
  for (const ii of extractInlineImagesFromOps(decoded.ops)) {
    if (!seen.has(ii.imageId)) {
      seen.add(ii.imageId);
      ids.push(ii.imageId);
    }
  }
  for (const ci of decoded.canvasImages) {
    if (!seen.has(ci.imageId)) {
      seen.add(ci.imageId);
      ids.push(ci.imageId);
    }
  }
  return ids;
}

export function deltaToPlainText(ops: QuillDeltaOp[]): string {
  return ops
    .map((op) => {
      if (typeof op.insert === 'string') return op.insert;
      if (op.insert && 'candlebook_divider' in op.insert) return '\n---\n';
      return '';
    })
    .join('')
    .trim();
}

export function mergeNotebookDocuments(
  localJson: string,
  remoteJson: string
): { contentJson: string; plainText: string } {
  const localHealed = healToInFlowDocument(localJson);
  const remoteHealed = healToInFlowDocument(remoteJson);
  const localIds = new Set(
    extractInlineImagesFromOps(localHealed.ops).map((i) => i.imageId)
  );

  // Deduplicate any image embeds in remoteOps that are already in localOps
  const dedupedRemoteOps = remoteHealed.ops.filter((op) => {
    const imgs = extractInlineImagesFromOps([op]);
    if (imgs.length === 0) return true;
    return imgs.some((im) => !localIds.has(im.imageId));
  });

  const mergedOps: QuillDeltaOp[] = [
    ...localHealed.ops,
    { insert: '\n' },
    { insert: { candlebook_divider: true } },
    {
      insert: '\n— Merged Version From Other Device —\n',
      attributes: { italic: true },
    },
    ...dedupedRemoteOps,
  ];

  const normalized = normalizeDeltaOps(mergedOps);
  return {
    contentJson: encodeNotebookDocument(normalized, []),
    plainText: deltaToPlainText(normalized),
  };
}
