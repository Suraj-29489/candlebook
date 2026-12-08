import {
  decodeNotebookDocument,
  deltaToPlainText,
  extractAllImageIdsFromContent,
  extractInlineImagesFromOps,
  healToInFlowDocument,
  sizePresetFromWidth,
} from '@/lib/notebookCodec';

export interface EntryContentStats {
  trimmedTitle: string;
  trimmedBody: string;
  wordCount: number;
  imageIds: string[];
  imageCount: number;
  isEmpty: boolean;
  previewSnippet: string;
}

export type SyncMergeOutcome =
  | 'identical'
  | 'adoptRemote'
  | 'keepLocal'
  | 'conflict';

export function inspectEntryContent(opts: {
  title: string;
  contentJson: string;
  plainText: string;
  extraImageIds?: string[];
}): EntryContentStats {
  const decoded = decodeNotebookDocument(opts.contentJson);
  const deltaPlain = deltaToPlainText(decoded.ops);
  const trimmedBody =
    opts.plainText.trim().length > 0 ? opts.plainText.trim() : deltaPlain.trim();
  const trimmedTitle = opts.title.trim();

  const seen = new Set<string>();
  const imageIds: string[] = [];
  for (const id of extractAllImageIdsFromContent(opts.contentJson)) {
    if (id && !seen.has(id)) {
      seen.add(id);
      imageIds.push(id);
    }
  }
  for (const id of opts.extraImageIds ?? []) {
    if (id && !seen.has(id)) {
      seen.add(id);
      imageIds.push(id);
    }
  }

  const wordCount = trimmedBody
    ? trimmedBody.split(/\s+/).filter(Boolean).length
    : 0;
  const isEmpty =
    trimmedTitle.length === 0 &&
    trimmedBody.length === 0 &&
    imageIds.length === 0;

  let previewSnippet = 'Blank notebook page';
  if (trimmedBody.length > 0) {
    previewSnippet =
      trimmedBody.length > 220
        ? `${trimmedBody.slice(0, 220)}…`
        : trimmedBody;
  } else if (trimmedTitle.length > 0) {
    previewSnippet = trimmedTitle;
  } else if (imageIds.length > 0) {
    previewSnippet = `${imageIds.length} chart screenshot${imageIds.length === 1 ? '' : 's'} attached`;
  }

  return {
    trimmedTitle,
    trimmedBody,
    wordCount,
    imageIds,
    imageCount: imageIds.length,
    isEmpty,
    previewSnippet,
  };
}

function fnv64Hex(input: string): string {
  const bytes = new TextEncoder().encode(input);
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b9;
  const len = bytes.length;
  for (let i = 0; i < len; i++) {
    h1 = Math.imul(h1 ^ bytes[i], 0x01000193) >>> 0;
    h2 = Math.imul(h2 ^ bytes[len - 1 - i], 0x01000193) >>> 0;
  }
  return `${h1.toString(16).padStart(8, '0')}${h2.toString(16).padStart(8, '0')}`;
}

export function computeContentHash(opts: {
  entryDateKey: string;
  title: string;
  contentJson: string;
  plainText: string;
  mood?: string | null;
  showMarginLine?: boolean;
}): string {
  const healed = healToInFlowDocument(opts.contentJson);
  const canonicalOps: unknown[] = [];

  for (const op of healed.ops) {
    if (typeof op.insert === 'string') {
      canonicalOps.push({
        t: op.insert,
        ...(op.attributes ? { a: op.attributes } : {}),
      });
    } else if (op.insert && typeof op.insert === 'object') {
      const imgs = extractInlineImagesFromOps([op]);
      if (imgs.length > 0) {
        const im = imgs[0];
        canonicalOps.push({
          img: im.imageId,
          p: im.sizePreset ?? sizePresetFromWidth(im.displayWidth),
        });
      } else if ('candlebook_divider' in op.insert) {
        canonicalOps.push({ div: 1 });
      }
    }
  }

  const payload = JSON.stringify({
    d: opts.entryDateKey,
    title: opts.title.trim(),
    body: opts.plainText.trim() || healed.plainText.trim(),
    ops: canonicalOps,
    mood: (opts.mood ?? '').trim(),
    margin: opts.showMarginLine !== false,
  });

  return fnv64Hex(payload);
}

export function evaluateSyncMerge(opts: {
  entryDateKey: string;
  localTitle: string;
  localContentJson: string;
  localPlainText: string;
  localMood?: string | null;
  localMargin?: boolean;
  localUpdatedAt: string;
  localBaseUpdatedAt?: string | null;
  localHasPendingEdits: boolean;
  remoteTitle: string;
  remoteContentJson: string;
  remotePlainText: string;
  remoteMood?: string | null;
  remoteMargin?: boolean;
  remoteUpdatedAt: string;
  flagDivergentWhenBothNonEmpty?: boolean;
}): SyncMergeOutcome {
  const localStats = inspectEntryContent({
    title: opts.localTitle,
    contentJson: opts.localContentJson,
    plainText: opts.localPlainText,
  });
  const remoteStats = inspectEntryContent({
    title: opts.remoteTitle,
    contentJson: opts.remoteContentJson,
    plainText: opts.remotePlainText,
  });

  if (localStats.isEmpty && remoteStats.isEmpty) {
    return opts.remoteUpdatedAt > opts.localUpdatedAt
      ? 'adoptRemote'
      : 'identical';
  }
  if (localStats.isEmpty && !remoteStats.isEmpty) {
    return 'adoptRemote';
  }
  if (!localStats.isEmpty && remoteStats.isEmpty) {
    return 'keepLocal';
  }

  const localHash = computeContentHash({
    entryDateKey: opts.entryDateKey,
    title: opts.localTitle,
    contentJson: opts.localContentJson,
    plainText: opts.localPlainText,
    mood: opts.localMood,
    showMarginLine: opts.localMargin,
  });
  const remoteHash = computeContentHash({
    entryDateKey: opts.entryDateKey,
    title: opts.remoteTitle,
    contentJson: opts.remoteContentJson,
    plainText: opts.remotePlainText,
    mood: opts.remoteMood,
    showMarginLine: opts.remoteMargin,
  });

  if (localHash === remoteHash) {
    return 'identical';
  }

  if (!opts.localHasPendingEdits) {
    if (opts.remoteUpdatedAt > opts.localUpdatedAt) {
      return 'adoptRemote';
    }
    const localImgSet = new Set(localStats.imageIds);
    if (remoteStats.imageIds.some((id) => !localImgSet.has(id))) {
      return 'adoptRemote';
    }
    return 'identical';
  }

  const remoteMovedForward = !opts.localBaseUpdatedAt
    ? true
    : opts.remoteUpdatedAt > opts.localBaseUpdatedAt;

  if (remoteMovedForward || opts.flagDivergentWhenBothNonEmpty) {
    return 'conflict';
  }

  return 'keepLocal';
}
