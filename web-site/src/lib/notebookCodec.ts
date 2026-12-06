import {
  CanvasImageItem,
  DecodedNotebookDocument,
  QuillDeltaOp,
} from '@/types/journal';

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
      const rawDelta = Array.isArray(obj.delta)
        ? obj.delta
        : Array.isArray(obj.ops)
          ? obj.ops
          : null;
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
    // Plain text fallback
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
