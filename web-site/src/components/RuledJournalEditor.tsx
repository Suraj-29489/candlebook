'use client';

import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import {
  AlertTriangle,
  ArrowLeft,
  Bold,
  Check,
  CheckSquare,
  ChevronLeft,
  ChevronRight,
  Highlighter,
  ImagePlus,
  Italic,
  List,
  ListOrdered,
  Minus,
  MoreVertical,
  Quote,
  Redo2,
  Save,
  Sparkles,
  Strikethrough,
  Tag as TagIcon,
  Trash2,
  Underline,
  Undo2,
  X,
} from 'lucide-react';
import 'quill/dist/quill.core.css';
import { AppShell } from '@/components/AppShell';
import { ConflictResolutionModal } from '@/components/ConflictResolutionModal';
import {
  CroppedImageResult,
  FreeformImageCropperModal,
} from '@/components/FreeformImageCropperModal';
import { SyncStatusBadge } from '@/components/SyncStatusBadge';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS, PAPER_THEME_CONFIG } from '@/lib/constants';
import {
  addDays,
  formatReadableDate,
  fromDateKey,
  toDateKey,
  toIstDateKey,
} from '@/lib/dateUtils';
import { convertImageToWebp } from '@/lib/imageUtils';
import {
  deltaToPlainText,
  encodeNotebookDocument,
  healToInFlowDocument,
  normalizeImageBlockPayload,
  sizePresetFromWidth,
  widthForSizePreset,
} from '@/lib/notebookCodec';
import {
  ConflictChoice,
  ConflictRemoteVersion,
  JournalEntry,
  QuillDeltaOp,
} from '@/types/journal';

type QuillInstance = import('quill').default;

let quillCustomBlotsRegistered = false;

export function RuledJournalEditor({ dateKey }: { dateKey: string }) {
  const router = useRouter();
  const {
    entries,
    tags,
    images,
    preferences,
    isReady,
    imageDataUrls,
    loadImageUrl,
    saveEntry,
    deleteEntry,
    resolveConflict,
    addImage,
    replaceImageBytes,
    deleteImage,
    saveTag,
    syncNow,
  } = useCandlebook();

  const currentDate = useMemo(() => fromDateKey(dateKey), [dateKey]);
  const existingEntry = useMemo<JournalEntry | null>(
    () => entries.find((e) => e.entryDateKey === dateKey) ?? null,
    [entries, dateKey]
  );

  const [title, setTitle] = useState('');
  const [mood, setMood] = useState<string | null>(null);
  const [selectedTagIds, setSelectedTagIds] = useState<string[]>([]);
  const [showMarginLine, setShowMarginLine] = useState(
    preferences.defaultMarginLine
  );
  const [plainText, setPlainText] = useState('');
  const [opsState, setOpsState] = useState<QuillDeltaOp[]>([{ insert: '\n' }]);

  const [isDirty, setIsDirty] = useState(false);
  const [saveStateLabel, setSaveStateLabel] = useState('Saved');
  const [showSectionsBar, setShowSectionsBar] = useState(false);
  const [showMoreMenu, setShowMoreMenu] = useState(false);
  const [showTagPopover, setShowTagPopover] = useState(false);
  const [newTagName, setNewTagName] = useState('');
  const [showHighlightMenu, setShowHighlightMenu] = useState(false);
  const [activeFormats, setActiveFormats] = useState<Record<string, unknown>>({});

  // Cropper, Lightbox & Conflict modals
  const [cropTask, setCropTask] = useState<{
    source: File | string;
    filename: string | null;
    targetImageId?: string;
    targetPreset?: 'S' | 'M' | 'L';
  } | null>(null);
  const [replaceTargetImageId, setReplaceTargetImageId] = useState<
    string | null
  >(null);
  const [zoomImageUrl, setZoomImageUrl] = useState<string | null>(null);
  const [showConflictModal, setShowConflictModal] = useState(false);

  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const paperSurfaceRef = useRef<HTMLDivElement | null>(null);
  const quillHostRef = useRef<HTMLDivElement | null>(null);
  const quillRef = useRef<QuillInstance | null>(null);
  const loadedEntrySignatureRef = useRef<string>('');
  const suppressQuillChangeRef = useRef(false);
  const autoSaveTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const healedEntryIdsRef = useRef<Set<string>>(new Set());

  const paperTheme = PAPER_THEME_CONFIG[preferences.themePaperTone];

  // Hydrate all in-flow image elements whenever URLs or ops change
  useEffect(() => {
    const host = quillHostRef.current;
    if (!host) return;
    const imgs = host.querySelectorAll<HTMLImageElement>(
      'img[data-cb-image-id], img[src^="candlebook://image/"]'
    );
    imgs.forEach((imgEl) => {
      const dataId = imgEl.getAttribute('data-cb-image-id');
      const rawSrc = imgEl.getAttribute('src') || '';
      const imgId =
        dataId ||
        (rawSrc.startsWith('candlebook://image/')
          ? rawSrc.replace('candlebook://image/', '').trim()
          : '');
      if (!imgId) return;
      const resolved = imageDataUrls[imgId];
      if (resolved) {
        if (imgEl.getAttribute('src') !== resolved) {
          imgEl.setAttribute('src', resolved);
        }
      } else {
        void loadImageUrl(imgId).then((url) => {
          if (url && imgEl.isConnected) {
            imgEl.setAttribute('src', url);
          }
        });
      }
    });
  }, [opsState, imageDataUrls, loadImageUrl]);

  // Register custom locked-in-flow Quill 2 embeds and initialize editor once
  useEffect(() => {
    let active = true;
    const mountEl = quillHostRef.current;
    if (!mountEl || quillRef.current) return;

    const setupQuill = async () => {
      const QuillModule = (await import('quill')).default;
      if (!active || !quillHostRef.current || quillRef.current) return;

      if (!quillCustomBlotsRegistered) {
        // eslint-disable-next-line @typescript-eslint/no-explicit-any
        const Embed = QuillModule.import('blots/block/embed') as any;

        class CandlebookDividerBlot extends Embed {
          static blotName = 'candlebook_divider';
          static tagName = 'div';
          static className = 'cb-divider-blot';
        }

        class CandlebookImageBlot extends Embed {
          static blotName = 'candlebook_image';
          static tagName = 'div';
          static className = 'cb-inline-image-block';

          static create(value: unknown) {
            const node = super.create() as HTMLElement;
            const norm = normalizeImageBlockPayload(value);
            const imageId = norm?.imageId ?? '';
            const storagePath = norm?.storagePath ?? '';
            const preset =
              norm?.sizePreset ?? sizePresetFromWidth(norm?.displayWidth);
            const displayWidth =
              norm?.displayWidth ?? widthForSizePreset(preset);

            node.setAttribute('contenteditable', 'false');
            node.dataset.imageId = imageId;
            node.dataset.storagePath = storagePath;
            node.dataset.preset = preset;
            node.dataset.displayWidth = String(displayWidth);

            const frame = document.createElement('div');
            frame.className = 'cb-inline-image-frame';
            frame.style.width = `${displayWidth}px`;
            frame.style.maxWidth = '100%';

            const img = document.createElement('img');
            img.setAttribute('data-cb-image-id', imageId);
            img.setAttribute('src', `candlebook://image/${imageId}`);
            img.setAttribute('alt', 'Trading chart screenshot');
            img.setAttribute('draggable', 'false');
            img.addEventListener('click', (ev) => {
              ev.preventDefault();
              ev.stopPropagation();
              node.dispatchEvent(
                new CustomEvent('cb-image-action', {
                  bubbles: true,
                  detail: { action: 'zoom', imageId, src: img.src },
                })
              );
            });
            frame.appendChild(img);

            const toolbar = document.createElement('div');
            toolbar.className = 'cb-inline-image-toolbar';

            const sizeGroup = document.createElement('div');
            sizeGroup.style.display = 'inline-flex';
            sizeGroup.style.gap = '4px';
            (['S', 'M', 'L'] as const).forEach((p) => {
              const btn = document.createElement('button');
              btn.type = 'button';
              btn.className = 'cb-img-preset-btn';
              btn.textContent = p;
              btn.setAttribute('data-active', String(preset === p));
              btn.addEventListener('click', (ev) => {
                ev.preventDefault();
                ev.stopPropagation();
                node.dispatchEvent(
                  new CustomEvent('cb-image-action', {
                    bubbles: true,
                    detail: { action: 'resize', imageId, preset: p },
                  })
                );
              });
              sizeGroup.appendChild(btn);
            });

            const actGroup = document.createElement('div');
            actGroup.style.display = 'inline-flex';
            actGroup.style.gap = '4px';

            const mkAction = (
              label: string,
              action: 'crop' | 'replace' | 'remove',
              danger = false
            ) => {
              const b = document.createElement('button');
              b.type = 'button';
              b.className = 'cb-img-action-btn';
              b.textContent = label;
              if (danger) b.setAttribute('data-danger', 'true');
              b.addEventListener('click', (ev) => {
                ev.preventDefault();
                ev.stopPropagation();
                node.dispatchEvent(
                  new CustomEvent('cb-image-action', {
                    bubbles: true,
                    detail: { action, imageId, preset },
                  })
                );
              });
              return b;
            };

            actGroup.appendChild(mkAction('Crop', 'crop'));
            actGroup.appendChild(mkAction('Replace', 'replace'));
            actGroup.appendChild(mkAction('Remove', 'remove', true));

            toolbar.appendChild(sizeGroup);
            toolbar.appendChild(actGroup);
            frame.appendChild(toolbar);
            node.appendChild(frame);
            return node;
          }

          static value(node: HTMLElement) {
            const imageId = node.dataset.imageId ?? '';
            const storagePath = node.dataset.storagePath ?? '';
            const rawPreset = (node.dataset.preset ?? 'M').toUpperCase();
            const sizePreset: 'S' | 'M' | 'L' =
              rawPreset === 'S' || rawPreset === 'L' ? rawPreset : 'M';
            const displayWidth =
              Number.parseFloat(node.dataset.displayWidth ?? '') ||
              widthForSizePreset(sizePreset);
            return {
              imageId,
              storagePath,
              displayWidth,
              sizePreset,
            };
          }
        }

        try {
          // eslint-disable-next-line @typescript-eslint/no-explicit-any
          QuillModule.register(CandlebookDividerBlot as any, true);
          // eslint-disable-next-line @typescript-eslint/no-explicit-any
          QuillModule.register(CandlebookImageBlot as any, true);
          quillCustomBlotsRegistered = true;
        } catch {
          // ignore if already registered
        }
      }

      const container = document.createElement('div');
      quillHostRef.current.innerHTML = '';
      quillHostRef.current.appendChild(container);

      const q = new QuillModule(container, {
        placeholder: 'Begin writing your trading reflections...',
        modules: {
          toolbar: false,
          history: {
            delay: 450,
            maxStack: 100,
            userOnly: true,
          },
        },
      });

      q.on('text-change', (_delta, _old, source) => {
        if (suppressQuillChangeRef.current) return;
        const currentOps = (q.getContents().ops || []) as QuillDeltaOp[];
        setOpsState(currentOps);
        setPlainText(deltaToPlainText(currentOps));
        if (source === 'user') {
          setIsDirty(true);
          setSaveStateLabel('Unsaved changes');
        }
        try {
          setActiveFormats(q.getFormat() || {});
        } catch {
          // ignore
        }
      });

      q.on('selection-change', (range) => {
        if (!range) return;
        try {
          setActiveFormats(q.getFormat(range) || {});
        } catch {
          // ignore
        }
      });

      quillRef.current = q;

      const entryImgs = images.filter(
        (im) =>
          !im.deletedAt &&
          (im.entryId === existingEntry?.id ||
            toIstDateKey(im.createdAt) === dateKey)
      );
      suppressQuillChangeRef.current = true;
      const healed = healToInFlowDocument(existingEntry?.contentJson, {
        extraImages: entryImgs,
      });
      q.setContents(
        healed.ops as Parameters<QuillInstance['setContents']>[0],
        'silent'
      );
      suppressQuillChangeRef.current = false;
    };

    void setupQuill();

    return () => {
      active = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Load & self-heal entry state (migrating any legacy floating images or orphaned
  // date images cleanly into locked in-flow block nodes without losing anything).
  useEffect(() => {
    if (!isReady) return;
    const entryImgs = images.filter(
      (im) =>
        !im.deletedAt &&
        (im.entryId === existingEntry?.id ||
          toIstDateKey(im.createdAt) === dateKey)
    );
    const sig = existingEntry
      ? `${dateKey}:${existingEntry.id}:${existingEntry.updatedAt}:${existingEntry.syncStatus}:${entryImgs.map((i) => i.id).join(',')}`
      : `${dateKey}:blank`;
    if (loadedEntrySignatureRef.current === sig || isDirty) return;

    loadedEntrySignatureRef.current = sig;
    const healed = healToInFlowDocument(existingEntry?.contentJson, {
      extraImages: entryImgs,
    });
    setTitle(existingEntry?.title ?? '');
    setMood(existingEntry?.mood ?? null);
    setSelectedTagIds(existingEntry?.tagIds ?? []);
    setShowMarginLine(
      existingEntry?.showMarginLine ?? preferences.defaultMarginLine
    );
    setOpsState(healed.ops);
    setPlainText(healed.plainText);
    setSaveStateLabel(existingEntry ? 'Saved' : 'Blank page');

    if (quillRef.current) {
      suppressQuillChangeRef.current = true;
      quillRef.current.setContents(
        healed.ops as Parameters<QuillInstance['setContents']>[0],
        'silent'
      );
      quillRef.current.history?.clear();
      suppressQuillChangeRef.current = false;
    }

    if (
      existingEntry &&
      healed.changed &&
      !healedEntryIdsRef.current.has(existingEntry.id)
    ) {
      healedEntryIdsRef.current.add(existingEntry.id);
      void saveEntry({
        id: existingEntry.id,
        entryDate: currentDate,
        title: existingEntry.title,
        contentJson: healed.contentJson,
        plainText: existingEntry.plainText.trim() || healed.plainText,
        mood: existingEntry.mood,
        showMarginLine: existingEntry.showMarginLine,
        tagIds: existingEntry.tagIds,
        triggerSync: true,
      });
    }
  }, [
    currentDate,
    dateKey,
    existingEntry,
    images,
    isDirty,
    isReady,
    preferences.defaultMarginLine,
    saveEntry,
  ]);

  const performSave = useCallback(
    async (triggerSync = true, overrideOps?: QuillDeltaOp[]) => {
      const currentOps =
        overrideOps ??
        (quillRef.current
          ? ((quillRef.current.getContents().ops || []) as QuillDeltaOp[])
          : opsState);
      const rawEncoded = encodeNotebookDocument(currentOps, []);
      const healed = healToInFlowDocument(rawEncoded);

      setSaveStateLabel('Saving...');
      const saved = await saveEntry({
        id: existingEntry?.id,
        entryDate: currentDate,
        title,
        contentJson: healed.contentJson,
        plainText: healed.plainText,
        mood,
        showMarginLine,
        tagIds: selectedTagIds,
        triggerSync,
      });

      loadedEntrySignatureRef.current = `${dateKey}:${saved.id}:${saved.updatedAt}:${saved.syncStatus}:${images
        .filter((i) => !i.deletedAt && i.entryId === saved.id)
        .map((i) => i.id)
        .join(',')}`;
      setIsDirty(false);
      setSaveStateLabel('Saved');
      return saved;
    },
    [
      currentDate,
      dateKey,
      existingEntry?.id,
      images,
      mood,
      opsState,
      saveEntry,
      selectedTagIds,
      showMarginLine,
      title,
    ]
  );

  // Debounced auto-save matching 1.2s Flutter behavior
  useEffect(() => {
    if (!isDirty || !preferences.autoSaveEnabled) return;
    if (autoSaveTimerRef.current) clearTimeout(autoSaveTimerRef.current);
    autoSaveTimerRef.current = setTimeout(() => {
      void performSave(true);
    }, 1200);
    return () => {
      if (autoSaveTimerRef.current) clearTimeout(autoSaveTimerRef.current);
    };
  }, [isDirty, preferences.autoSaveEnabled, performSave]);

  const markDirty = () => {
    setIsDirty(true);
    setSaveStateLabel('Unsaved changes');
  };

  // Formatting actions
  const toggleFormat = (fmt: string, val?: unknown) => {
    const q = quillRef.current;
    if (!q) return;
    const current = q.getFormat();
    if (val === undefined) {
      q.format(fmt, !current[fmt], 'user');
    } else {
      q.format(fmt, current[fmt] === val ? false : val, 'user');
    }
    setActiveFormats(q.getFormat());
  };

  const insertDivider = () => {
    const q = quillRef.current;
    if (!q) return;
    const range = q.getSelection(true);
    const index = range ? range.index : q.getLength();
    q.insertText(index, '\n', 'user');
    q.insertEmbed(index + 1, 'candlebook_divider', true, 'user');
    q.insertText(index + 2, '\n', 'user');
    q.setSelection(index + 3, 0, 'user');
  };

  const insertOptionalSection = (preset: string) => {
    const q = quillRef.current;
    if (!q) return;
    const range = q.getSelection(true);
    const index = range ? range.index : Math.max(0, q.getLength() - 1);
    const prefix = index > 0 ? '\n' : '';
    const line = `${preset}\n`;
    q.insertText(index, `${prefix}${line}`, 'user');
    q.formatLine(index + prefix.length, 1, 'header', 2, 'user');
    q.formatText(index + prefix.length, preset.length, {
      bold: true,
      background: '#F6DF9F',
    }, 'user');
    q.setSelection(index + prefix.length + line.length, 0, 'user');
    setShowSectionsBar(false);
    markDirty();
  };

  const insertLockedImageEmbed = useCallback(
    (
      imageId: string,
      storagePath: string,
      preset: 'S' | 'M' | 'L' = 'M'
    ): QuillDeltaOp[] => {
      const q = quillRef.current;
      const width = widthForSizePreset(preset);
      const embedPayload = {
        imageId,
        storagePath,
        displayWidth: width,
        sizePreset: preset,
      };
      if (!q) return opsState;

      const range = q.getSelection(true);
      let insertAt = range ? range.index : Math.max(0, q.getLength() - 1);
      const beforeChar = insertAt > 0 ? q.getText(insertAt - 1, 1) : '\n';
      if (beforeChar !== '\n') {
        q.insertText(insertAt, '\n', 'user');
        insertAt += 1;
      }
      q.insertEmbed(insertAt, 'candlebook_image', embedPayload, 'user');
      q.insertText(insertAt + 1, '\n', 'user');
      q.setSelection(insertAt + 2, 0, 'user');
      return (q.getContents().ops || []) as QuillDeltaOp[];
    },
    [opsState]
  );

  const updateInlineImagePreset = useCallback(
    async (imageId: string, preset: 'S' | 'M' | 'L') => {
      const q = quillRef.current;
      if (!q) return;
      const ops = (q.getContents().ops || []) as QuillDeltaOp[];
      const nextWidth = widthForSizePreset(preset);
      let changed = false;
      const nextOps = ops.map((op) => {
        if (
          op.insert &&
          typeof op.insert === 'object' &&
          'candlebook_image' in op.insert
        ) {
          const norm = normalizeImageBlockPayload(op.insert.candlebook_image);
          if (norm && norm.imageId === imageId) {
            changed = true;
            return {
              insert: {
                candlebook_image: {
                  ...norm,
                  displayWidth: nextWidth,
                  sizePreset: preset,
                },
              },
            };
          }
        }
        return op;
      });
      if (!changed) return;

      suppressQuillChangeRef.current = true;
      q.setContents(
        nextOps as Parameters<QuillInstance['setContents']>[0],
        'silent'
      );
      suppressQuillChangeRef.current = false;
      setOpsState(nextOps);
      setPlainText(deltaToPlainText(nextOps));
      await performSave(true, nextOps);
    },
    [performSave]
  );

  const removeInlineImage = useCallback(
    async (imageId: string) => {
      const q = quillRef.current;
      if (q) {
        const ops = (q.getContents().ops || []) as QuillDeltaOp[];
        const nextOps = ops.filter((op) => {
          if (
            op.insert &&
            typeof op.insert === 'object' &&
            'candlebook_image' in op.insert
          ) {
            const norm = normalizeImageBlockPayload(op.insert.candlebook_image);
            return norm?.imageId !== imageId;
          }
          return true;
        });
        suppressQuillChangeRef.current = true;
        q.setContents(
          nextOps as Parameters<QuillInstance['setContents']>[0],
          'silent'
        );
        suppressQuillChangeRef.current = false;
        setOpsState(nextOps);
        setPlainText(deltaToPlainText(nextOps));
        await performSave(true, nextOps);
      }
      const imgRec = images.find((im) => im.id === imageId);
      if (imgRec) void deleteImage(imgRec);
    },
    [deleteImage, images, performSave]
  );

  // Attach image paste / drop handlers & in-flow block action listeners on the editor host
  useEffect(() => {
    const host = quillHostRef.current;
    if (!host) return;

    const handleDirectBlobInsert = async (blobOrFile: Blob, name: string) => {
      const ensuredEntry = existingEntry ?? (await performSave(false));
      const webp = await convertImageToWebp(blobOrFile);
      const added = await addImage({
        entryId: ensuredEntry.id,
        blobOrDataUrl: webp.blob,
        width: webp.width,
        height: webp.height,
        filename: name.replace(/\.[^.]+$/, '') + `.${webp.extension}`,
      });
      const updatedOps = insertLockedImageEmbed(
        added.id,
        added.storagePath,
        'M'
      );
      await performSave(true, updatedOps);
    };

    const onPaste = (e: ClipboardEvent) => {
      const items = Array.from(e.clipboardData?.items ?? []);
      const imgItem = items.find((it) => it.type.startsWith('image/'));
      if (imgItem) {
        const file = imgItem.getAsFile();
        if (file) {
          e.preventDefault();
          e.stopPropagation();
          void handleDirectBlobInsert(file, file.name || 'pasted-chart.webp');
          return;
        }
      }
      // Also guard against HTML clipboard with base64 <img> tags
      const html = e.clipboardData?.getData('text/html') || '';
      const dataMatch = html.match(/src=["'](data:image\/[^"']+)["']/i);
      if (dataMatch) {
        e.preventDefault();
        e.stopPropagation();
        void fetch(dataMatch[1])
          .then((r) => r.blob())
          .then((b) => handleDirectBlobInsert(b, 'pasted-chart.webp'));
      }
    };

    const onDrop = (e: DragEvent) => {
      const files = Array.from(e.dataTransfer?.files ?? []);
      const imgFiles = files.filter((f) => f.type.startsWith('image/'));
      if (imgFiles.length === 0) return;
      e.preventDefault();
      e.stopPropagation();
      for (const file of imgFiles) {
        void handleDirectBlobInsert(file, file.name || 'dropped-chart.webp');
      }
    };

    const onImageAction = (ev: Event) => {
      const custom = ev as CustomEvent<{
        action: 'resize' | 'crop' | 'replace' | 'remove' | 'zoom';
        imageId: string;
        preset?: 'S' | 'M' | 'L';
        src?: string;
      }>;
      const detail = custom.detail;
      if (!detail) return;
      if (detail.action === 'resize' && detail.preset) {
        void updateInlineImagePreset(detail.imageId, detail.preset);
      } else if (detail.action === 'remove') {
        void removeInlineImage(detail.imageId);
      } else if (detail.action === 'replace') {
        setReplaceTargetImageId(detail.imageId);
        fileInputRef.current?.click();
      } else if (detail.action === 'crop') {
        const url = imageDataUrls[detail.imageId];
        if (url) {
          setCropTask({
            source: url,
            filename: 'cropped-chart.webp',
            targetImageId: detail.imageId,
            targetPreset: detail.preset ?? 'M',
          });
        } else {
          void loadImageUrl(detail.imageId).then((loaded) => {
            if (loaded) {
              setCropTask({
                source: loaded,
                filename: 'cropped-chart.webp',
                targetImageId: detail.imageId,
                targetPreset: detail.preset ?? 'M',
              });
            }
          });
        }
      } else if (detail.action === 'zoom') {
        const url = imageDataUrls[detail.imageId] || detail.src;
        if (url) setZoomImageUrl(url);
      }
    };

    host.addEventListener('paste', onPaste, true);
    host.addEventListener('drop', onDrop, true);
    host.addEventListener('cb-image-action', onImageAction);
    return () => {
      host.removeEventListener('paste', onPaste, true);
      host.removeEventListener('drop', onDrop, true);
      host.removeEventListener('cb-image-action', onImageAction);
    };
  }, [
    addImage,
    existingEntry,
    imageDataUrls,
    insertLockedImageEmbed,
    loadImageUrl,
    performSave,
    removeInlineImage,
    updateInlineImagePreset,
  ]);

  const handleFilePicked = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setCropTask({
      source: file,
      filename: file.name,
      targetImageId: replaceTargetImageId ?? undefined,
    });
    setReplaceTargetImageId(null);
  };

  const handleCropConfirmed = async (result: CroppedImageResult) => {
    const task = cropTask;
    setCropTask(null);
    if (!task) return;

    const ensuredEntry = existingEntry ?? (await performSave(false));

    if (task.targetImageId) {
      const existingImgRec = images.find((im) => im.id === task.targetImageId);
      if (existingImgRec) {
        await replaceImageBytes(
          existingImgRec,
          result.blob,
          result.width,
          result.height
        );
      } else {
        await addImage({
          entryId: ensuredEntry.id,
          blobOrDataUrl: result.blob,
          width: result.width,
          height: result.height,
          filename: result.filename,
        });
      }
      loadedEntrySignatureRef.current = '';
      await loadImageUrl(task.targetImageId);
      await performSave(true);
      return;
    }

    const added = await addImage({
      entryId: ensuredEntry.id,
      blobOrDataUrl: result.blob,
      width: result.width,
      height: result.height,
      filename: result.filename,
    });

    const updatedOps = insertLockedImageEmbed(
      added.id,
      added.storagePath,
      'M'
    );
    await performSave(true, updatedOps);
  };

  const handleDeleteEntry = async () => {
    setShowMoreMenu(false);
    if (!existingEntry) return;
    if (!window.confirm('Delete this journal page?')) return;
    await deleteEntry(existingEntry);
    router.push('/calendar');
  };

  const handleResolveConflict = async (choice: ConflictChoice) => {
    if (!existingEntry) return;
    setShowConflictModal(false);
    const resolved = await resolveConflict(existingEntry, choice);
    loadedEntrySignatureRef.current = '';
    setIsDirty(false);
    const healed = healToInFlowDocument(resolved.contentJson);
    setTitle(resolved.title);
    setMood(resolved.mood);
    setSelectedTagIds(resolved.tagIds);
    setShowMarginLine(resolved.showMarginLine);
    setOpsState(healed.ops);
    setPlainText(healed.plainText);
    if (quillRef.current) {
      suppressQuillChangeRef.current = true;
      quillRef.current.setContents(
        healed.ops as Parameters<QuillInstance['setContents']>[0],
        'silent'
      );
      suppressQuillChangeRef.current = false;
    }
  };

  const remoteConflict = useMemo<ConflictRemoteVersion | null>(() => {
    if (!existingEntry?.conflictPayloadJson) return null;
    try {
      return JSON.parse(
        existingEntry.conflictPayloadJson
      ) as ConflictRemoteVersion;
    } catch {
      return null;
    }
  }, [existingEntry?.conflictPayloadJson]);

  const tagsById = useMemo(() => new Map(tags.map((t) => [t.id, t])), [tags]);

  const marginLeftOffset = showMarginLine
    ? APP_CONSTANTS.marginLineOffset
    : 20;

  return (
    <AppShell>
      <div className="mx-auto max-w-[920px] px-3 py-4 sm:px-6 sm:py-6">
        {/* Top bar */}
        <header className="mb-4 flex flex-wrap items-center justify-between gap-2.5">
          <div className="flex items-center gap-2">
            <Link
              href="/calendar"
              aria-label="Back to calendar"
              className="rounded-xl border border-[#D6BE9F] bg-[#FFF9F0] p-2 text-[#704628] transition hover:bg-[#F0E1CC]"
            >
              <ArrowLeft className="h-4 w-4" />
            </Link>
            <SyncStatusBadge onClick={() => void syncNow(true)} />
            <span className="hidden text-xs font-medium text-[#8C6B51] sm:inline">
              {saveStateLabel}
            </span>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => setShowSectionsBar((v) => !v)}
              className={`inline-flex items-center gap-1.5 rounded-xl border px-3 py-2 text-xs font-semibold transition ${
                showSectionsBar
                  ? 'border-[#704628] bg-[#E2CAAB] text-[#432815]'
                  : 'border-[#D6BE9F] bg-[#FFF9F0] text-[#68472E] hover:bg-[#F0E1CC]'
              }`}
            >
              <Sparkles className="h-3.5 w-3.5 text-[#704628]" />
              <span>Sections</span>
            </button>

            <button
              type="button"
              onClick={() => void performSave(true)}
              className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-4 py-2 text-xs font-semibold text-[#FFF9F0] shadow-sm transition hover:bg-[#5D3920]"
            >
              <Save className="h-3.5 w-3.5" />
              <span>Save Entry</span>
            </button>

            <div className="relative">
              <button
                type="button"
                onClick={() => setShowMoreMenu((v) => !v)}
                aria-label="More page options"
                className="rounded-xl border border-[#D6BE9F] bg-[#FFF9F0] p-2 text-[#68472E] hover:bg-[#F0E1CC]"
              >
                <MoreVertical className="h-4 w-4" />
              </button>

              {showMoreMenu && (
                <div className="absolute right-0 z-40 mt-1.5 w-52 rounded-xl border border-[#D6BE9F] bg-[#FFF9F0] p-1.5 shadow-lg">
                  <button
                    type="button"
                    onClick={() => {
                      setShowMarginLine((v) => !v);
                      markDirty();
                      setShowMoreMenu(false);
                    }}
                    className="flex w-full items-center justify-between rounded-lg px-3 py-2 text-left text-xs font-medium text-[#432815] hover:bg-[#F0E1CC]"
                  >
                    <span>Left margin rule</span>
                    {showMarginLine && (
                      <Check className="h-3.5 w-3.5 text-[#704628]" />
                    )}
                  </button>
                  {existingEntry && (
                    <button
                      type="button"
                      onClick={() => void handleDeleteEntry()}
                      className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-left text-xs font-medium text-[#A64B3A] hover:bg-[#A64B3A]/10"
                    >
                      <Trash2 className="h-3.5 w-3.5" />
                      <span>Delete page</span>
                    </button>
                  )}
                </div>
              )}
            </div>
          </div>
        </header>

        {/* Conflict alert strip */}
        {existingEntry?.syncStatus === 'conflict' && remoteConflict && (
          <div className="mb-4 flex flex-wrap items-center justify-between gap-2 rounded-xl border border-[#A64B3A]/40 bg-[#A64B3A]/10 px-4 py-3 text-sm text-[#A64B3A]">
            <div className="flex items-center gap-2 font-medium">
              <AlertTriangle className="h-4 w-4 shrink-0" />
              <span>
                Two versions exist for this date from different devices.
              </span>
            </div>
            <button
              type="button"
              onClick={() => setShowConflictModal(true)}
              className="rounded-lg bg-[#A64B3A] px-3 py-1.5 text-xs font-semibold text-white hover:opacity-90"
            >
              Review Versions
            </button>
          </div>
        )}

        {/* Formatting Toolbar */}
        <div
          style={{ backgroundColor: paperTheme.card }}
          className="mb-3 flex flex-wrap items-center gap-1 rounded-2xl border border-[#D6BE9F] px-3 py-2 shadow-sm"
        >
          <ToolbarBtn
            title="Undo"
            onClick={() => quillRef.current?.history?.undo()}
            icon={<Undo2 className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Redo"
            onClick={() => quillRef.current?.history?.redo()}
            icon={<Redo2 className="h-4 w-4" />}
          />
          <ToolbarDivider />

          <ToolbarBtn
            title="Bold"
            active={Boolean(activeFormats.bold)}
            onClick={() => toggleFormat('bold')}
            icon={<Bold className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Italic"
            active={Boolean(activeFormats.italic)}
            onClick={() => toggleFormat('italic')}
            icon={<Italic className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Underline"
            active={Boolean(activeFormats.underline)}
            onClick={() => toggleFormat('underline')}
            icon={<Underline className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Strikethrough"
            active={Boolean(activeFormats.strike)}
            onClick={() => toggleFormat('strike')}
            icon={<Strikethrough className="h-4 w-4" />}
          />
          <ToolbarDivider />

          {/* Heading selector */}
          <select
            aria-label="Heading level"
            value={
              activeFormats.header ? String(activeFormats.header) : 'body'
            }
            onChange={(e) => {
              const v = e.target.value;
              quillRef.current?.format(
                'header',
                v === 'body' ? false : Number(v),
                'user'
              );
            }}
            className="rounded-lg border border-[#E1CCB0] bg-[#F4E9D9]/70 px-2 py-1 text-xs font-semibold text-[#68472E] focus:outline-none"
          >
            <option value="body">Body</option>
            <option value="1">H1</option>
            <option value="2">H2</option>
            <option value="3">H3</option>
          </select>

          {/* Font size selector */}
          <select
            aria-label="Text size"
            value={activeFormats.size ? String(activeFormats.size) : 'normal'}
            onChange={(e) => {
              const v = e.target.value;
              quillRef.current?.format(
                'size',
                v === 'normal' ? false : v,
                'user'
              );
            }}
            className="rounded-lg border border-[#E1CCB0] bg-[#F4E9D9]/70 px-2 py-1 text-xs font-semibold text-[#68472E] focus:outline-none"
          >
            <option value="small">Small</option>
            <option value="normal">Normal</option>
            <option value="large">Large</option>
            <option value="huge">Editorial</option>
          </select>

          {/* Highlight swatches */}
          <div className="relative">
            <ToolbarBtn
              title="Highlight"
              active={Boolean(activeFormats.background)}
              onClick={() => setShowHighlightMenu((v) => !v)}
              icon={<Highlighter className="h-4 w-4" />}
            />
            {showHighlightMenu && (
              <div className="absolute top-9 left-0 z-40 flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] bg-[#FFF9F0] p-2 shadow-lg">
                <button
                  type="button"
                  onClick={() => {
                    quillRef.current?.format('background', false, 'user');
                    setShowHighlightMenu(false);
                  }}
                  className="rounded-md border border-[#D6BE9F] px-2 py-1 text-[11px] font-medium text-[#68472E] hover:bg-[#F0E1CC]"
                >
                  Clear
                </button>
                {APP_CONSTANTS.highlightSwatches.map((sw) => (
                  <button
                    key={sw.hex}
                    type="button"
                    title={sw.label}
                    style={{ backgroundColor: sw.hex }}
                    onClick={() => {
                      quillRef.current?.format('background', sw.hex, 'user');
                      setShowHighlightMenu(false);
                    }}
                    className="h-6 w-6 rounded-full border border-[#D6BE9F] transition hover:scale-110"
                  />
                ))}
              </div>
            )}
          </div>

          <ToolbarDivider />

          <ToolbarBtn
            title="Bullet List"
            active={activeFormats.list === 'bullet'}
            onClick={() => toggleFormat('list', 'bullet')}
            icon={<List className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Numbered List"
            active={activeFormats.list === 'ordered'}
            onClick={() => toggleFormat('list', 'ordered')}
            icon={<ListOrdered className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Checklist"
            active={
              activeFormats.list === 'checked' ||
              activeFormats.list === 'unchecked'
            }
            onClick={() => toggleFormat('list', 'unchecked')}
            icon={<CheckSquare className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Quote"
            active={Boolean(activeFormats.blockquote)}
            onClick={() => toggleFormat('blockquote')}
            icon={<Quote className="h-4 w-4" />}
          />
          <ToolbarBtn
            title="Ink Divider"
            onClick={insertDivider}
            icon={<Minus className="h-4 w-4" />}
          />

          <ToolbarDivider />

          <button
            type="button"
            onClick={() => {
              setReplaceTargetImageId(null);
              fileInputRef.current?.click();
            }}
            className="inline-flex items-center gap-1.5 rounded-xl border border-[#D6BE9F] bg-[#F4E9D9] px-2.5 py-1.5 text-xs font-semibold text-[#704628] transition hover:bg-[#E2CAAB]"
          >
            <ImagePlus className="h-3.5 w-3.5" />
            <span>Insert Screenshot</span>
          </button>

          <input
            ref={fileInputRef}
            type="file"
            accept="image/png,image/jpeg,image/webp"
            onChange={handleFilePicked}
            className="hidden"
          />
        </div>

        {/* Optional Highlighted Sections Strip */}
        {showSectionsBar && (
          <div className="mb-3 flex flex-wrap items-center gap-2 rounded-2xl border border-[#D6BE9F] bg-[#FFF9F0] px-4 py-2.5 shadow-sm">
            <span className="text-xs font-bold text-[#8C6B51]">
              Insert Section:
            </span>
            {APP_CONSTANTS.optionalSectionPresets.map((preset) => (
              <button
                key={preset}
                type="button"
                onClick={() => insertOptionalSection(preset)}
                className="rounded-full border border-[#D6BE9F] bg-[#F6DF9F]/60 px-3 py-1 text-xs font-semibold text-[#432815] transition hover:bg-[#F6DF9F]"
              >
                + {preset}
              </button>
            ))}
          </div>
        )}

        {/* Notebook Paper Sheet */}
        <article
          ref={paperSurfaceRef}
          style={{ backgroundColor: paperTheme.card }}
          className="cb-notebook-card relative overflow-hidden"
        >
          {/* Toggleable Double Red Margin Rule matching notebook paper */}
          {showMarginLine && (
            <div
              aria-hidden="true"
              style={{ left: `${APP_CONSTANTS.marginLineOffset - 10}px` }}
              className="pointer-events-none absolute inset-y-0 z-0 flex gap-[3px]"
            >
              <div className="h-full w-px bg-[#D99B93]/80" />
              <div className="h-full w-px bg-[#D99B93]/45" />
            </div>
          )}

          {/* Page Header (Handwritten Date + Page Switcher + Title + Metadata) */}
          <div
            style={{ paddingLeft: `${marginLeftOffset + 8}px` }}
            className="border-b border-[#E6D5BE] pt-6 pr-6 pb-4"
          >
            {/* Date switcher row */}
            <div className="flex items-center justify-between gap-2">
              <div className="flex items-center gap-1.5">
                <button
                  type="button"
                  aria-label="Previous day"
                  onClick={() =>
                    router.push(
                      `/editor/${toDateKey(addDays(currentDate, -1))}`
                    )
                  }
                  className="rounded-lg p-1 text-[#8C6B51] hover:bg-[#F0E1CC]"
                >
                  <ChevronLeft className="h-4 w-4" />
                </button>
                <span className="font-handwriting text-2xl font-bold text-[#704628]">
                  {formatReadableDate(currentDate)}
                </span>
                <button
                  type="button"
                  aria-label="Next day"
                  onClick={() =>
                    router.push(
                      `/editor/${toDateKey(addDays(currentDate, 1))}`
                    )
                  }
                  className="rounded-lg p-1 text-[#8C6B51] hover:bg-[#F0E1CC]"
                >
                  <ChevronRight className="h-4 w-4" />
                </button>
              </div>

              <span className="text-xs text-[#B3987E]">
                {plainText
                  ? `${plainText.trim().split(/\s+/).filter(Boolean).length} words`
                  : 'Empty page'}
              </span>
            </div>

            {/* Serif Title */}
            <input
              type="text"
              value={title}
              onChange={(e) => {
                setTitle(e.target.value);
                markDirty();
              }}
              placeholder={APP_CONSTANTS.journalPageTitle}
              className="font-serif-editorial mt-2 w-full bg-transparent text-2xl font-bold text-[#432815] placeholder:text-[#B3987E] focus:outline-none sm:text-[26px]"
            />

            {/* Mindset + Tags strip */}
            <div className="mt-3 flex flex-wrap items-center gap-2">
              <select
                aria-label="Reflection mood"
                value={mood || ''}
                onChange={(e) => {
                  setMood(e.target.value || null);
                  markDirty();
                }}
                className="rounded-full border border-[#D6BE9F] bg-[#F4E9D9]/80 px-3 py-1 text-xs font-semibold text-[#704628] focus:outline-none"
              >
                <option value="">Mindset...</option>
                {APP_CONSTANTS.reflectionMoods.map((m) => (
                  <option key={m} value={m}>
                    {m}
                  </option>
                ))}
              </select>

              <div className="relative">
                <button
                  type="button"
                  onClick={() => setShowTagPopover((v) => !v)}
                  className="inline-flex items-center gap-1 rounded-full border border-[#D6BE9F] bg-[#F4E9D9]/80 px-3 py-1 text-xs font-semibold text-[#68472E] hover:bg-[#E2CAAB]"
                >
                  <TagIcon className="h-3 w-3" />
                  <span>Tags</span>
                </button>

                {showTagPopover && (
                  <div className="absolute top-8 left-0 z-40 w-64 rounded-xl border border-[#D6BE9F] bg-[#FFF9F0] p-3 shadow-lg">
                    <p className="mb-2 text-xs font-bold text-[#432815]">
                      Assign Tags
                    </p>
                    <div className="max-h-40 space-y-1 overflow-y-auto">
                      {tags.map((tag) => {
                        const checked = selectedTagIds.includes(tag.id);
                        return (
                          <button
                            key={tag.id}
                            type="button"
                            onClick={() => {
                              setSelectedTagIds((prev) =>
                                checked
                                  ? prev.filter((id) => id !== tag.id)
                                  : [...prev, tag.id]
                              );
                              markDirty();
                            }}
                            className="flex w-full items-center justify-between rounded-lg px-2 py-1.5 text-left text-xs hover:bg-[#F0E1CC]"
                          >
                            <span className="flex items-center gap-2">
                              <span
                                style={{ backgroundColor: tag.color }}
                                className="h-2.5 w-2.5 rounded-full"
                              />
                              <span className="font-medium text-[#432815]">
                                {tag.name}
                              </span>
                            </span>
                            {checked && (
                              <Check className="h-3.5 w-3.5 text-[#704628]" />
                            )}
                          </button>
                        );
                      })}
                      {tags.length === 0 && (
                        <p className="text-[11px] text-[#8C6B51]">
                          No tags yet. Create one below.
                        </p>
                      )}
                    </div>

                    <form
                      onSubmit={async (e) => {
                        e.preventDefault();
                        if (!newTagName.trim()) return;
                        const created = await saveTag({
                          name: newTagName,
                          color: APP_CONSTANTS.tagColorHexes[0],
                        });
                        setSelectedTagIds((prev) => [...prev, created.id]);
                        setNewTagName('');
                        markDirty();
                      }}
                      className="mt-2.5 flex gap-1.5 border-t border-[#E1CCB0] pt-2"
                    >
                      <input
                        type="text"
                        value={newTagName}
                        onChange={(e) => setNewTagName(e.target.value)}
                        placeholder="New tag..."
                        className="min-w-0 flex-1 rounded-lg border border-[#D6BE9F] bg-[#F4E9D9]/60 px-2 py-1 text-xs focus:outline-none"
                      />
                      <button
                        type="submit"
                        className="rounded-lg bg-[#704628] px-2.5 py-1 text-xs font-semibold text-[#FFF9F0]"
                      >
                        Add
                      </button>
                    </form>
                  </div>
                )}
              </div>

              {selectedTagIds.map((id) => {
                const tag = tagsById.get(id);
                if (!tag) return null;
                return (
                  <span
                    key={tag.id}
                    style={{
                      borderColor: `${tag.color}55`,
                      backgroundColor: `${tag.color}16`,
                      color: tag.color,
                    }}
                    className="inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 text-xs font-semibold"
                  >
                    {tag.name}
                  </span>
                );
              })}
            </div>
          </div>

          {/* Synchronized 32px Ruled Writing Surface (Strictly In-Flow Images) */}
          <div
            style={
              {
                paddingLeft: `${marginLeftOffset + 8}px`,
                minHeight: '560px',
                '--cb-ruled-color': paperTheme.ruled,
                '--cb-editor-font-size': `${preferences.writingFontSize}px`,
                '--cb-editor-font-family':
                  preferences.writingFontFamily === 'serif'
                    ? '"Lora", Georgia, serif'
                    : '"PlusJakartaSans", system-ui, sans-serif',
              } as React.CSSProperties
            }
            className="cb-ruled-paper-surface relative"
          >
            <div ref={quillHostRef} className="cb-quill-host relative z-0" />
          </div>
        </article>
      </div>

      {zoomImageUrl && (
        <div
          onClick={() => setZoomImageUrl(null)}
          className="fixed inset-0 z-50 flex items-center justify-center bg-[#23140A]/90 p-4"
        >
          <button
            type="button"
            onClick={() => setZoomImageUrl(null)}
            className="fixed right-4 top-4 rounded-full bg-[#FFF9F0] p-2 text-[#432815] shadow-md hover:bg-[#F4E9D9]"
            aria-label="Close zoom preview"
          >
            <X className="h-5 w-5" />
          </button>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={zoomImageUrl}
            alt="Full chart preview"
            className="max-h-[90vh] max-w-[94vw] rounded-xl object-contain shadow-2xl"
          />
        </div>
      )}

      {cropTask && (
        <FreeformImageCropperModal
          fileOrDataUrl={cropTask.source}
          filename={cropTask.filename}
          onCancel={() => setCropTask(null)}
          onConfirm={(res) => void handleCropConfirmed(res)}
        />
      )}

      {showConflictModal && existingEntry && remoteConflict && (
        <ConflictResolutionModal
          localEntry={existingEntry}
          remoteVersion={remoteConflict}
          onResolve={(choice) => void handleResolveConflict(choice)}
          onClose={() => setShowConflictModal(false)}
        />
      )}
    </AppShell>
  );
}

function ToolbarBtn({
  title,
  icon,
  active = false,
  onClick,
}: {
  title: string;
  icon: React.ReactNode;
  active?: boolean;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      title={title}
      aria-label={title}
      onClick={onClick}
      className={`rounded-lg p-1.5 transition ${
        active
          ? 'bg-[#E2CAAB] text-[#704628]'
          : 'text-[#68472E] hover:bg-[#F0E1CC]'
      }`}
    >
      {icon}
    </button>
  );
}

function ToolbarDivider() {
  return <span className="mx-1 h-5 w-px bg-[#E1CCB0]" />;
}
