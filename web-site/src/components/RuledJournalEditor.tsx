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
} from 'lucide-react';
import 'quill/dist/quill.core.css';
import { AppShell } from '@/components/AppShell';
import { CanvasImageLayer } from '@/components/CanvasImageLayer';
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
} from '@/lib/dateUtils';
import {
  decodeNotebookDocument,
  deltaToPlainText,
  encodeNotebookDocument,
} from '@/lib/notebookCodec';
import {
  CanvasImageItem,
  ConflictChoice,
  ConflictRemoteVersion,
  JournalEntry,
  QuillDeltaOp,
} from '@/types/journal';

type QuillInstance = import('quill').default;

let quillDividerRegistered = false;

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
  const [canvasImages, setCanvasImages] = useState<CanvasImageItem[]>([]);
  const [selectedCanvasId, setSelectedCanvasId] = useState<string | null>(null);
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

  // Cropper & Conflict modals
  const [cropTask, setCropTask] = useState<{
    source: File | string;
    filename: string | null;
    targetItem?: CanvasImageItem;
  } | null>(null);
  const [replaceTargetItem, setReplaceTargetItem] =
    useState<CanvasImageItem | null>(null);
  const [showConflictModal, setShowConflictModal] = useState(false);

  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const paperSurfaceRef = useRef<HTMLDivElement | null>(null);
  const quillHostRef = useRef<HTMLDivElement | null>(null);
  const quillRef = useRef<QuillInstance | null>(null);
  const [paperWidth, setPaperWidth] = useState(740);
  const loadedEntrySignatureRef = useRef<string>('');
  const suppressQuillChangeRef = useRef(false);
  const autoSaveTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const paperTheme = PAPER_THEME_CONFIG[preferences.themePaperTone];

  // Observe surface width for responsive canvas image clamping
  useEffect(() => {
    const el = paperSurfaceRef.current;
    if (!el || typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver((list) => {
      for (const entry of list) {
        setPaperWidth(entry.contentRect.width);
      }
    });
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  useEffect(() => {
    const host = quillHostRef.current;
    if (!host) return;
    const imgs = host.querySelectorAll<HTMLImageElement>('img[src^="candlebook://image/"]');
    imgs.forEach((imgEl) => {
      const rawSrc = imgEl.getAttribute('src') || '';
      const imgId = rawSrc.replace('candlebook://image/', '').trim();
      if (!imgId) return;
      const resolved = imageDataUrls[imgId];
      if (resolved) {
        imgEl.setAttribute('src', resolved);
      } else {
        void loadImageUrl(imgId).then((url) => {
          if (url && imgEl.isConnected) {
            imgEl.setAttribute('src', url);
          }
        });
      }
    });
  }, [opsState, imageDataUrls, loadImageUrl]);

  // Initialize Quill browser editor once
  useEffect(() => {
    let active = true;
    const mountEl = quillHostRef.current;
    if (!mountEl || quillRef.current) return;

    const setupQuill = async () => {
      const QuillModule = (await import('quill')).default;
      if (!active || !quillHostRef.current || quillRef.current) return;

      if (!quillDividerRegistered) {
        // eslint-disable-next-line @typescript-eslint/no-explicit-any
        const Embed = QuillModule.import('blots/block/embed') as any;
        class CandlebookDividerBlot extends Embed {
          static blotName = 'candlebook_divider';
          static tagName = 'div';
          static className = 'cb-divider-blot';
        }
        try {
          // eslint-disable-next-line @typescript-eslint/no-explicit-any
          QuillModule.register(CandlebookDividerBlot as any, true);
          quillDividerRegistered = true;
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

      // Apply loaded content immediately once Quill is ready
      suppressQuillChangeRef.current = true;
      const decoded = decodeNotebookDocument(existingEntry?.contentJson);
      q.setContents(decoded.ops as Parameters<QuillInstance['setContents']>[0], 'silent');
      suppressQuillChangeRef.current = false;
    };

    void setupQuill();

    return () => {
      active = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Load entry state when dateKey or incoming synced entry changes (if not dirty)
  useEffect(() => {
    if (!isReady) return;
    const sig = existingEntry
      ? `${dateKey}:${existingEntry.id}:${existingEntry.updatedAt}:${existingEntry.syncStatus}`
      : `${dateKey}:blank`;
    if (loadedEntrySignatureRef.current === sig || isDirty) return;

    loadedEntrySignatureRef.current = sig;
    const decoded = decodeNotebookDocument(existingEntry?.contentJson);
    setTitle(existingEntry?.title ?? '');
    setMood(existingEntry?.mood ?? null);
    setSelectedTagIds(existingEntry?.tagIds ?? []);
    setShowMarginLine(
      existingEntry?.showMarginLine ?? preferences.defaultMarginLine
    );
    setCanvasImages(decoded.canvasImages);
    setOpsState(decoded.ops);
    setPlainText(deltaToPlainText(decoded.ops));
    setSaveStateLabel(existingEntry ? 'Saved' : 'Blank page');

    if (quillRef.current) {
      suppressQuillChangeRef.current = true;
      quillRef.current.setContents(
        decoded.ops as Parameters<QuillInstance['setContents']>[0],
        'silent'
      );
      quillRef.current.history?.clear();
      suppressQuillChangeRef.current = false;
    }
  }, [dateKey, existingEntry, isDirty, isReady, preferences.defaultMarginLine]);

  const performSave = useCallback(
    async (triggerSync = true, overrideCanvasImages?: CanvasImageItem[]) => {
      const currentOps = quillRef.current
        ? ((quillRef.current.getContents().ops || []) as QuillDeltaOp[])
        : opsState;
      const encoded = encodeNotebookDocument(
        currentOps,
        overrideCanvasImages ?? canvasImages
      );
      const plain = deltaToPlainText(currentOps);

      setSaveStateLabel('Saving...');
      const saved = await saveEntry({
        id: existingEntry?.id,
        entryDate: currentDate,
        title,
        contentJson: encoded,
        plainText: plain,
        mood,
        showMarginLine,
        tagIds: selectedTagIds,
        triggerSync,
      });

      loadedEntrySignatureRef.current = `${dateKey}:${saved.id}:${saved.updatedAt}:${saved.syncStatus}`;
      setIsDirty(false);
      setSaveStateLabel('Saved');
      return saved;
    },
    [
      canvasImages,
      currentDate,
      dateKey,
      existingEntry?.id,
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

  const handleFilePicked = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setCropTask({
      source: file,
      filename: file.name,
      targetItem: replaceTargetItem ?? undefined,
    });
    setReplaceTargetItem(null);
  };

  const handleCropConfirmed = async (result: CroppedImageResult) => {
    const task = cropTask;
    setCropTask(null);
    if (!task) return;

    const ensuredEntry =
      existingEntry ?? (await performSave(false));

    if (task.targetItem) {
      const existingImgRec = images.find(
        (im) => im.id === task.targetItem?.imageId
      );
      if (existingImgRec) {
        await replaceImageBytes(
          existingImgRec,
          result.blob,
          result.width,
          result.height
        );
      }
      const nextRatio = result.width / Math.max(1, result.height);
      const nextItems = canvasImages.map((it) =>
        it.id === task.targetItem!.id
          ? {
              ...it,
              aspectRatio: nextRatio,
              height: Math.round(it.width / Math.max(0.2, nextRatio)),
            }
          : it
      );
      setCanvasImages(nextItems);
      await performSave(true, nextItems);
      return;
    }

    const added = await addImage({
      entryId: ensuredEntry.id,
      blobOrDataUrl: result.blob,
      width: result.width,
      height: result.height,
      filename: result.filename,
    });

    const ratio = result.width / Math.max(1, result.height);
    const defaultW = Math.min(340, Math.max(200, Math.round(paperWidth * 0.45)));
    const defaultH = Math.round(defaultW / Math.max(0.2, ratio));
    const maxY = canvasImages.reduce(
      (acc, i) => Math.max(acc, i.y + i.height + 16),
      24
    );
    const maxZ = canvasImages.reduce((acc, i) => Math.max(acc, i.zIndex), 0);

    const newCanvasItem: CanvasImageItem = {
      id: added.id,
      imageId: added.id,
      storagePath: added.storagePath,
      x: showMarginLine ? 64 : 24,
      y: maxY,
      width: defaultW,
      height: defaultH,
      lockAspectRatio: true,
      aspectRatio: ratio,
      zIndex: maxZ + 1,
    };

    const nextItems = [...canvasImages, newCanvasItem];
    setCanvasImages(nextItems);
    setSelectedCanvasId(newCanvasItem.id);
    await performSave(true, nextItems);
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
    const decoded = decodeNotebookDocument(resolved.contentJson);
    setTitle(resolved.title);
    setMood(resolved.mood);
    setSelectedTagIds(resolved.tagIds);
    setShowMarginLine(resolved.showMarginLine);
    setCanvasImages(decoded.canvasImages);
    if (quillRef.current) {
      suppressQuillChangeRef.current = true;
      quillRef.current.setContents(
        decoded.ops as Parameters<QuillInstance['setContents']>[0],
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
              setReplaceTargetItem(null);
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

          {/* Synchronized 32px Ruled Writing Surface + Canvas Overlay */}
          <div
            onClick={() => setSelectedCanvasId(null)}
            style={
              {
                paddingLeft: `${marginLeftOffset + 8}px`,
                minHeight: `${Math.max(
                  560,
                  ...canvasImages.map((i) => Math.round(i.y + i.height + 72))
                )}px`,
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

            <CanvasImageLayer
              items={canvasImages}
              selectedItemId={selectedCanvasId}
              containerWidth={paperWidth}
              onSelectItem={setSelectedCanvasId}
              onChangeItems={(next) => {
                setCanvasImages(next);
                markDirty();
              }}
              onCropItem={(item) => {
                const url = imageDataUrls[item.imageId];
                if (!url) return;
                setCropTask({
                  source: url,
                  filename: 'cropped-chart.png',
                  targetItem: item,
                });
              }}
              onReplaceItem={(item) => {
                setReplaceTargetItem(item);
                fileInputRef.current?.click();
              }}
              onDeleteItem={(item) => {
                setCanvasImages((prev) =>
                  prev.filter((it) => it.id !== item.id)
                );
                const imgRec = images.find((im) => im.id === item.imageId);
                if (imgRec) void deleteImage(imgRec);
                markDirty();
              }}
            />
          </div>
        </article>
      </div>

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
