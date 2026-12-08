import { toIstIsoString } from '@/lib/dateUtils';
import {
  decodeNotebookDocument,
  deltaToPlainText,
  extractInlineImagesFromOps,
  healToInFlowDocument,
  QuillDeltaOp,
  sizePresetFromWidth,
  widthForSizePreset,
} from '@/lib/notebookCodec';
import { computeContentHash } from '@/lib/syncConflict';
import { JournalEntry } from '@/types/journal';

export interface DriveTxtImageRef {
  id: string;
  path: string;
  preset: 'S' | 'M' | 'L';
  width: number;
}

export interface ParsedDriveTxtEntry {
  entryId: string;
  entryDateKey: string;
  title: string;
  mood: string | null;
  showMarginLine: boolean;
  tagIds: string[];
  createdAtUtc: string;
  updatedAtUtc: string;
  updatedAtIst: string;
  contentHash: string;
  contentJson: string;
  plainText: string;
  images: DriveTxtImageRef[];
}

function encodeUtf8Base64(text: string): string {
  const bytes = new TextEncoder().encode(text);
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

function decodeUtf8Base64(b64: string): string {
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return new TextDecoder().decode(bytes);
}

function hasRichAttributesOutsideBasicMarkdown(ops: QuillDeltaOp[]): boolean {
  for (const op of ops) {
    const attrs = op.attributes;
    if (!attrs) continue;
    for (const key of Object.keys(attrs)) {
      if (
        key === 'color' ||
        key === 'background' ||
        key === 'underline' ||
        key === 'align' ||
        key === 'size' ||
        key === 'font' ||
        key === 'script' ||
        key === 'link'
      ) {
        return true;
      }
    }
  }
  return false;
}

function deltaOpsToMarkdown(ops: QuillDeltaOp[]): string {
  const lines: string[] = [];
  let currentLine = '';
  let orderedCounter = 1;

  const wrapInline = (
    text: string,
    attrs?: Record<string, unknown>
  ): string => {
    if (!text || !attrs) return text;
    let out = text;
    if (attrs.code === true) out = `\`${out}\``;
    if (attrs.bold === true) out = `**${out}**`;
    if (attrs.italic === true) out = `*${out}*`;
    if (attrs.strike === true) out = `~~${out}~~`;
    if (attrs.underline === true) out = `<u>${out}</u>`;
    return out;
  };

  const flushLine = (blockAttrs?: Record<string, unknown>) => {
    const raw = currentLine;
    currentLine = '';
    let prefix = '';
    if (blockAttrs) {
      const h = blockAttrs.header;
      if (typeof h === 'number' && h >= 1 && h <= 6) {
        prefix = `${'#'.repeat(h)} `;
      } else if (blockAttrs.blockquote === true) {
        prefix = '> ';
      } else if (blockAttrs.list === 'bullet') {
        prefix = '- ';
      } else if (blockAttrs.list === 'ordered') {
        prefix = `${orderedCounter++}. `;
      } else if (blockAttrs.list === 'checked') {
        prefix = '- [x] ';
      } else if (blockAttrs.list === 'unchecked') {
        prefix = '- [ ] ';
      }
      if (blockAttrs.list !== 'ordered') orderedCounter = 1;
    } else {
      orderedCounter = 1;
    }
    lines.push(`${prefix}${raw}`);
  };

  for (const op of ops) {
    if (typeof op.insert === 'string') {
      const ins = op.insert;
      let idx = 0;
      while (idx < ins.length) {
        const nl = ins.indexOf('\n', idx);
        if (nl < 0) {
          currentLine += wrapInline(ins.slice(idx), op.attributes);
          break;
        }
        if (nl > idx) {
          currentLine += wrapInline(ins.slice(idx, nl), op.attributes);
        }
        const isTrailing = nl === ins.length - 1;
        flushLine(isTrailing ? op.attributes : undefined);
        idx = nl + 1;
      }
    } else if (op.insert && typeof op.insert === 'object') {
      const imgs = extractInlineImagesFromOps([op]);
      if (imgs.length > 0) {
        if (currentLine.length > 0) flushLine();
        lines.push(`![Chart Screenshot](images/${imgs[0].imageId}.webp)`);
      } else if ('candlebook_divider' in op.insert) {
        if (currentLine.length > 0) flushLine();
        lines.push('---');
      }
    }
  }

  if (currentLine.length > 0) flushLine();
  while (lines.length > 0 && lines[lines.length - 1] === '') lines.pop();
  return lines.join('\n');
}

function markdownToDeltaOps(
  markdown: string,
  imageRefMap: Map<string, DriveTxtImageRef>,
  entryDateKey: string
): QuillDeltaOp[] {
  const ops: QuillDeltaOp[] = [];
  const lines = markdown.replace(/\r\n/g, '\n').split('\n');
  const imgRe =
    /^!\[[^\]]*\]\((?:images\/)?([^)/]+?)(?:\.[a-zA-Z0-9]+)?\)$/;

  const appendInline = (text: string) => {
    if (!text) return;
    const tokenRe =
      /(\*\*[^*]+\*\*|~~[^~]+~~|<u>[^<]+<\/u>|`[^`]+`|\*[^*]+\*)/g;
    let pos = 0;
    for (const m of text.matchAll(tokenRe)) {
      const start = m.index ?? 0;
      if (start > pos) {
        ops.push({ insert: text.slice(pos, start) });
      }
      const tok = m[0];
      if (tok.startsWith('**') && tok.endsWith('**')) {
        ops.push({ insert: tok.slice(2, -2), attributes: { bold: true } });
      } else if (tok.startsWith('~~') && tok.endsWith('~~')) {
        ops.push({ insert: tok.slice(2, -2), attributes: { strike: true } });
      } else if (tok.startsWith('<u>') && tok.endsWith('</u>')) {
        ops.push({ insert: tok.slice(3, -4), attributes: { underline: true } });
      } else if (tok.startsWith('`') && tok.endsWith('`')) {
        ops.push({ insert: tok.slice(1, -1), attributes: { code: true } });
      } else if (tok.startsWith('*') && tok.endsWith('*')) {
        ops.push({ insert: tok.slice(1, -1), attributes: { italic: true } });
      }
      pos = start + tok.length;
    }
    if (pos < text.length) {
      ops.push({ insert: text.slice(pos) });
    }
  };

  for (const line of lines) {
    const trimmed = line.trim();
    const imgMatch = trimmed.match(imgRe);
    if (imgMatch) {
      const rawId = imgMatch[1].trim();
      const ref = imageRefMap.get(rawId);
      const width = ref?.width ?? 360;
      const preset = ref?.preset ?? sizePresetFromWidth(width);
      ops.push({
        insert: {
          candlebook_image: {
            imageId: rawId,
            storagePath: `entries/${entryDateKey}/images/${rawId}.webp`,
            displayWidth: width,
            sizePreset: preset,
          },
        },
      });
      ops.push({ insert: '\n' });
      continue;
    }

    if (trimmed === '---') {
      ops.push({ insert: { candlebook_divider: true } });
      ops.push({ insert: '\n' });
      continue;
    }

    let lineAttrs: Record<string, unknown> | undefined;
    let content = line;

    const hMatch = line.match(/^(#{1,6})\s+(.*)$/);
    if (hMatch) {
      lineAttrs = { header: hMatch[1].length };
      content = hMatch[2];
    } else if (/^- \[[xX]\] /.test(line)) {
      lineAttrs = { list: 'checked' };
      content = line.slice(6);
    } else if (line.startsWith('- [ ] ')) {
      lineAttrs = { list: 'unchecked' };
      content = line.slice(6);
    } else if (line.startsWith('- ') || line.startsWith('* ')) {
      lineAttrs = { list: 'bullet' };
      content = line.slice(2);
    } else if (/^\d+\.\s+/.test(line)) {
      lineAttrs = { list: 'ordered' };
      content = line.replace(/^\d+\.\s+/, '');
    } else if (line.startsWith('> ')) {
      lineAttrs = { blockquote: true };
      content = line.slice(2);
    }

    appendInline(content);
    ops.push(lineAttrs ? { insert: '\n', attributes: lineAttrs } : { insert: '\n' });
  }

  if (ops.length === 0) ops.push({ insert: '\n' });
  return ops;
}

export function serializeEntryToDriveTxt(
  entry: JournalEntry,
  extraImageRefs: DriveTxtImageRef[] = []
): string {
  const healed = healToInFlowDocument(entry.contentJson);
  const inlineImgs = extractInlineImagesFromOps(healed.ops);

  const imageRefs: DriveTxtImageRef[] = [];
  const seen = new Set<string>();
  for (const im of inlineImgs) {
    if (seen.has(im.imageId)) continue;
    seen.add(im.imageId);
    const preset = im.sizePreset ?? sizePresetFromWidth(im.displayWidth);
    const width = im.displayWidth ?? widthForSizePreset(preset);
    imageRefs.push({
      id: im.imageId,
      path: `images/${im.imageId}.webp`,
      preset,
      width,
    });
  }
  for (const ex of extraImageRefs) {
    if (ex.id && !seen.has(ex.id)) {
      seen.add(ex.id);
      imageRefs.push(ex);
    }
  }

  const mdBody = deltaOpsToMarkdown(healed.ops);
  const plainText = entry.plainText.trim() || healed.plainText;
  const contentHash = computeContentHash({
    entryDateKey: entry.entryDateKey,
    title: entry.title,
    contentJson: healed.contentJson,
    plainText,
    mood: entry.mood,
    showMarginLine: entry.showMarginLine,
  });

  const needsRichDelta = hasRichAttributesOutsideBasicMarkdown(healed.ops);
  const deltaB64 = needsRichDelta ? encodeUtf8Base64(healed.contentJson) : null;

  const lines: string[] = [
    '---',
    'format: candlebook-txt-v2',
    `id: ${JSON.stringify(entry.id)}`,
    `date: ${entry.entryDateKey}`,
    `title: ${JSON.stringify(entry.title)}`,
    `mood: ${entry.mood === null ? 'null' : JSON.stringify(entry.mood)}`,
    `margin_line: ${entry.showMarginLine}`,
    `tags: ${JSON.stringify(entry.tagIds)}`,
    `created_at: ${new Date(entry.createdAt).toISOString()}`,
    `created_at_ist: ${toIstIsoString(entry.createdAt)}`,
    `updated_at: ${new Date(entry.updatedAt).toISOString()}`,
    `updated_at_ist: ${toIstIsoString(entry.updatedAt)}`,
    `content_hash: ${contentHash}`,
  ];

  if (imageRefs.length === 0) {
    lines.push('images: []');
  } else {
    lines.push('images:');
    for (const ref of imageRefs) {
      lines.push(
        `  - id: ${ref.id} | path: ${ref.path} | preset: ${ref.preset} | width: ${Math.round(ref.width)}`
      );
    }
  }
  if (deltaB64) {
    lines.push(`delta_b64: ${deltaB64}`);
  }
  lines.push('---');
  if (mdBody.trim()) {
    lines.push('');
    lines.push(mdBody);
  }
  return `${lines.join('\n')}\n`;
}

export function parseDriveTxtEntry(
  rawTxt: string,
  opts?: { fallbackDateKey?: string; fallbackModifiedUtc?: string }
): ParsedDriveTxtEntry | null {
  const normalized = rawTxt.replace(/\r\n/g, '\n');
  let frontmatter = '';
  let body = normalized;

  if (normalized.startsWith('---\n')) {
    const endIdx = normalized.indexOf('\n---\n', 4);
    if (endIdx > 0) {
      frontmatter = normalized.slice(4, endIdx);
      body = normalized.slice(endIdx + 5).replace(/^\n+/, '');
    } else if (normalized.endsWith('\n---')) {
      frontmatter = normalized.slice(4, -4);
      body = '';
    }
  }

  const meta = new Map<string, string>();
  const imageRefs: DriveTxtImageRef[] = [];
  let readingImages = false;

  for (const line of frontmatter.split('\n')) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    if (readingImages && trimmed.startsWith('- ')) {
      const parts = trimmed.slice(2).split('|');
      const kv = new Map<string, string>();
      for (const p of parts) {
        const c = p.indexOf(':');
        if (c > 0) kv.set(p.slice(0, c).trim(), p.slice(c + 1).trim());
      }
      const id = kv.get('id') ?? '';
      if (id) {
        const rawPreset = (kv.get('preset') ?? 'M').toUpperCase();
        const preset: 'S' | 'M' | 'L' =
          rawPreset === 'S' || rawPreset === 'L' ? rawPreset : 'M';
        const width =
          Number.parseFloat(kv.get('width') ?? '') || widthForSizePreset(preset);
        imageRefs.push({
          id,
          path: kv.get('path') ?? `images/${id}.webp`,
          preset,
          width,
        });
      }
      continue;
    }
    readingImages = false;
    const colon = line.indexOf(':');
    if (colon <= 0) continue;
    const key = line.slice(0, colon).trim();
    const val = line.slice(colon + 1).trim();
    if (key === 'images') {
      if (!val || val !== '[]') readingImages = true;
      continue;
    }
    meta.set(key, val);
  }

  const decodeScalar = (raw?: string, fallback = ''): string => {
    if (!raw || raw === 'null') return fallback;
    if (raw.startsWith('"') && raw.endsWith('"')) {
      try {
        const parsed = JSON.parse(raw);
        if (typeof parsed === 'string') return parsed;
      } catch {
        // ignore
      }
    }
    return raw;
  };

  const entryDateKey = decodeScalar(
    meta.get('date'),
    opts?.fallbackDateKey ?? ''
  ).trim();
  if (!entryDateKey) return null;

  const entryId = decodeScalar(
    meta.get('id'),
    `gdrive-${entryDateKey}`
  ).trim();
  const title = decodeScalar(meta.get('title'));
  const moodRaw = meta.get('mood');
  const mood =
    !moodRaw || moodRaw === 'null' ? null : decodeScalar(moodRaw) || null;
  const showMarginLine = meta.get('margin_line') !== 'false';

  let tagIds: string[] = [];
  if (meta.has('tags')) {
    try {
      const parsedTags = JSON.parse(meta.get('tags')!);
      if (Array.isArray(parsedTags)) {
        tagIds = parsedTags.map((x) => String(x)).filter(Boolean);
      }
    } catch {
      // ignore
    }
  }

  const nowIso = opts?.fallbackModifiedUtc ?? new Date().toISOString();
  const createdAtUtc =
    decodeScalar(meta.get('created_at')) ||
    decodeScalar(meta.get('created_at_ist')) ||
    nowIso;
  const updatedAtUtc =
    decodeScalar(meta.get('updated_at')) ||
    decodeScalar(meta.get('updated_at_ist')) ||
    nowIso;
  const updatedAtIst =
    decodeScalar(meta.get('updated_at_ist')) || toIstIsoString(updatedAtUtc);

  const imageRefMap = new Map(imageRefs.map((r) => [r.id, r]));

  let deltaOps: QuillDeltaOp[] | null = null;
  const deltaB64 = meta.get('delta_b64');
  if (deltaB64) {
    try {
      const parsed = JSON.parse(decodeUtf8Base64(deltaB64));
      if (Array.isArray(parsed)) {
        deltaOps = decodeNotebookDocument(JSON.stringify(parsed)).ops;
      }
    } catch {
      // ignore
    }
  }

  const mdOps = markdownToDeltaOps(body, imageRefMap, entryDateKey);
  const mdPlain = deltaToPlainText(mdOps);
  const deltaPlain = deltaOps ? deltaToPlainText(deltaOps) : '';

  const useMd =
    !deltaOps ||
    (mdPlain.trim().length > 0 &&
      deltaPlain.trim().length > 0 &&
      mdPlain.trim() !== deltaPlain.trim());
  const finalOps = useMd ? mdOps : deltaOps!;

  const healed = healToInFlowDocument(JSON.stringify(finalOps));
  const contentHash =
    meta.get('content_hash') ||
    computeContentHash({
      entryDateKey,
      title,
      contentJson: healed.contentJson,
      plainText: healed.plainText,
      mood,
      showMarginLine,
    });

  return {
    entryId,
    entryDateKey,
    title,
    mood,
    showMarginLine,
    tagIds,
    createdAtUtc,
    updatedAtUtc,
    updatedAtIst,
    contentHash,
    contentJson: healed.contentJson,
    plainText: healed.plainText,
    images: imageRefs,
  };
}
