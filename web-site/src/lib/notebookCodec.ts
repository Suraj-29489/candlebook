import {
  CanvasImageItem,
  DecodedNotebookDocument,
  QuillDeltaOp,
} from '@/types/journal';

export interface InlineDocumentImage {
  imageId: string;
  src: string;
  mimeType: string;
  extension: 'webp' | 'png' | 'jpg';
  isDataUri: boolean;
}

export function defaultDeltaOps(): QuillDeltaOp[] {
  return [{ insert: '\n' }];
}

export function normalizeDeltaOps(raw: unknown): QuillDeltaOp[] {
  if (!Array.isArray(raw) || raw.length === 0) {
    return defaultDeltaOps();
  }
  const ops: QuillDeltaOp[] = [];
  for (const item of raw) {
    if (item && typeof item === 'object' && 'insert' in item) {
      const rec = item as Record<string, unknown>;
      const insertVal = rec.insert;
      if (typeof insertVal === 'string' || (insertVal && typeof insertVal === 'object')) {
        ops.push({
          insert: insertVal as string | Record<string, unknown>,
          ...(rec.attributes && typeof rec.attributes === 'object'
            ? { attributes: rec.attributes as Record<string, unknown> }
            : {}),
        });
      }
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
  const width = typeof r.width === 'number' && Number.isFinite(r.width) ? r.width : 240;
  const height = typeof r.height === 'number' && Number.isFinite(r.height) ? r.height : 160;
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

export function decodeNotebookDocument(rawJson: string | null | undefined): DecodedNotebookDocument {
  if (!rawJson || !rawJson.trim()) {
    return { ops: defaultDeltaOps(), canvasImages: [] };
  }
  try {
    const parsed = JSON.parse(rawJson);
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

export function encodeNotebookDocument(
  ops: QuillDeltaOp[],
  canvasImages: CanvasImageItem[]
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
      const parsed =
        typeof customPayload === 'string'
          ? (() => {
              try {
                return JSON.parse(customPayload) as Record<string, unknown>;
              } catch {
                return null;
              }
            })()
          : (customPayload as Record<string, unknown>);
      const imgId =
        parsed && typeof parsed.imageId === 'string'
          ? parsed.imageId.trim()
          : '';
      if (imgId && !seen.has(imgId)) {
        seen.add(imgId);
        out.push({
          imageId: imgId,
          src: `candlebook://image/${imgId}`,
          mimeType: 'image/webp',
          extension: 'webp',
          isDataUri: false,
        });
      }
    }
  }

  return out;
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
  const localDoc = decodeNotebookDocument(localJson);
  const remoteDoc = decodeNotebookDocument(remoteJson);
  const mergedOps: QuillDeltaOp[] = [
    ...localDoc.ops,
    { insert: '\n' },
    { insert: { candlebook_divider: true } },
    { insert: '\n— Synced from another device —\n', attributes: { italic: true } },
    ...remoteDoc.ops,
  ];
  const seenImageIds = new Set(localDoc.canvasImages.map((img) => img.imageId));
  let nextZ =
    localDoc.canvasImages.reduce((acc, item) => Math.max(acc, item.zIndex), 0) + 1;
  const maxY =
    localDoc.canvasImages.reduce((acc, item) => Math.max(acc, item.y + item.height), 0) +
    24;
  const appendedRemote = remoteDoc.canvasImages
    .filter((item) => !seenImageIds.has(item.imageId))
    .map((item) => ({
      ...item,
      y: item.y + maxY,
      zIndex: nextZ++,
    }));

  const canvasImages = [...localDoc.canvasImages, ...appendedRemote];
  return {
    contentJson: encodeNotebookDocument(mergedOps, canvasImages),
    plainText: deltaToPlainText(mergedOps),
  };
}
