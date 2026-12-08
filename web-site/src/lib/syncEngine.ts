import { v4 as uuidv4 } from 'uuid';
import { APP_CONSTANTS } from '@/lib/constants';
import { toDateKey, toIstDateKey, toIstIsoString } from '@/lib/dateUtils';
import * as drive from '@/lib/googleDriveService';
import { convertImageToWebp, isWebpBytes } from '@/lib/imageUtils';
import * as localStore from '@/lib/localStore';
import {
  decodeNotebookDocument,
  extractInlineImagesFromOps,
  healToInFlowDocument,
  mergeNotebookDocuments,
  parseImageDataUri,
  QuillDeltaOp,
  sizePresetFromWidth,
} from '@/lib/notebookCodec';
import { evaluateSyncMerge } from '@/lib/syncConflict';
import {
  AppPreferencesState,
  ConflictChoice,
  ConflictRemoteVersion,
  JournalEntry,
  JournalImageRecord,
  JournalTag,
  SyncSummary,
} from '@/types/journal';

function isOfflineAccount(userId: string): boolean {
  return !userId || userId === APP_CONSTANTS.guestUserId;
}

async function measureBlobDimensions(
  blob: Blob
): Promise<{ width: number; height: number } | null> {
  if (typeof window === 'undefined' || typeof Image === 'undefined') {
    return null;
  }
  const url = URL.createObjectURL(blob);
  try {
    return await new Promise<{ width: number; height: number } | null>(
      (resolve) => {
        const img = new Image();
        img.onload = () =>
          resolve({
            width: img.naturalWidth || 0,
            height: img.naturalHeight || 0,
          });
        img.onerror = () => resolve(null);
        img.src = url;
      }
    );
  } finally {
    URL.revokeObjectURL(url);
  }
}

function extFromBlob(blob: Blob): 'webp' | 'png' | 'jpg' {
  const t = blob.type.toLowerCase();
  if (t.includes('webp')) return 'webp';
  if (t.includes('jpeg') || t.includes('jpg')) return 'jpg';
  return 'png';
}

/**
 * Ensures any inline document images (`{"insert":{"image":"data:image/..."}}`
 * or `candlebook_image`) embedded inside an entry's Quill Delta are stored in
 * IndexedDB as compressed `.webp` blobs so Gallery and Drive sync stay fast.
 */
export async function hydrateInlineImagesForEntry(
  userId: string,
  entry: JournalEntry
): Promise<JournalImageRecord[]> {
  const decoded = decodeNotebookDocument(entry.contentJson);
  const inlineImages = extractInlineImagesFromOps(decoded.ops);
  if (inlineImages.length === 0) return [];

  const offline = isOfflineAccount(userId);
  const hydrated: JournalImageRecord[] = [];

  for (const inline of inlineImages) {
    const existingRec = await localStore.getImageById(inline.imageId);
    const existingBlob = await localStore.getImageBlob(inline.imageId);
    if (existingRec && !existingRec.deletedAt && existingBlob) {
      if (existingRec.entryId !== entry.id || existingRec.userId !== userId) {
        const updated = await localStore.upsertImageRecord({
          ...existingRec,
          userId,
          entryId: entry.id,
        });
        hydrated.push(updated);
      } else {
        hydrated.push(existingRec);
      }
      continue;
    }

    if (!inline.isDataUri) continue;
    const parsed = parseImageDataUri(inline.src);
    if (!parsed) continue;

    let storeBlob: Blob = parsed.blob;
    let ext: 'webp' | 'png' | 'jpg' = parsed.extension;
    let width: number | null = existingRec?.width ?? null;
    let height: number | null = existingRec?.height ?? null;

    if (!isWebpBytes(parsed.bytes) || parsed.bytes.length > 280 * 1024) {
      try {
        const webp = await convertImageToWebp(parsed.blob);
        storeBlob = webp.blob;
        ext = webp.extension;
        width = webp.width;
        height = webp.height;
      } catch {
        const dims = await measureBlobDimensions(parsed.blob);
        width = dims?.width ?? width;
        height = dims?.height ?? height;
      }
    } else {
      const dims = await measureBlobDimensions(parsed.blob);
      width = dims?.width ?? width;
      height = dims?.height ?? height;
    }

    await localStore.saveImageBlob(inline.imageId, storeBlob);
    const rec: JournalImageRecord = {
      id: inline.imageId,
      userId,
      entryId: entry.id,
      storagePath: `${userId}/${entry.id}/${inline.imageId}.${ext}`,
      originalFilename: `inline_chart.${ext}`,
      width,
      height,
      displayWidth: existingRec?.displayWidth ?? inline.displayWidth ?? 360,
      createdAt: existingRec?.createdAt ?? entry.createdAt,
      deletedAt: null,
      syncStatus: offline ? 'synced' : 'pendingUpsert',
    };
    await localStore.upsertImageRecord(rec);
    hydrated.push(rec);
  }

  return hydrated;
}

/**
 * Self-heals all local entries:
 * 1. Converts any floating `canvasImages` / broken image attributes into locked
 *    in-flow `candlebook_image` nodes without deleting any photo.
 * 2. Re-anchors any orphaned image belonging to a date back to the end of its entry.
 * 3. Auto-resolves false conflicts where one side is blank/empty or hashes match.
 */
export async function autoHealAllEntriesAndConflicts(
  userId: string
): Promise<number> {
  const entries = await localStore.getAllEntries(userId);
  const allImages = await localStore.getAllImages(userId);

  const imagesByEntry = new Map<string, JournalImageRecord[]>();
  const imagesByDateKey = new Map<string, JournalImageRecord[]>();
  for (const img of allImages) {
    if (img.deletedAt) continue;
    const byEntry = imagesByEntry.get(img.entryId) ?? [];
    byEntry.push(img);
    imagesByEntry.set(img.entryId, byEntry);

    const dk = toIstDateKey(img.createdAt);
    const byDate = imagesByDateKey.get(dk) ?? [];
    byDate.push(img);
    imagesByDateKey.set(dk, byDate);
  }

  let healedCount = 0;
  for (const entry of entries) {
    const candidateImgs = [
      ...(imagesByEntry.get(entry.id) ?? []),
      ...(imagesByDateKey.get(entry.entryDateKey) ?? []),
    ];
    const healed = healToInFlowDocument(entry.contentJson, {
      extraImages: candidateImgs,
    });

    let updated = { ...entry };
    let dirty = healed.changed;
    if (healed.changed) {
      updated.contentJson = healed.contentJson;
      if (!updated.plainText.trim()) updated.plainText = healed.plainText;
    }

    if (updated.syncStatus === 'conflict') {
      let remote: ConflictRemoteVersion | null = null;
      if (updated.conflictPayloadJson) {
        try {
          remote = JSON.parse(
            updated.conflictPayloadJson
          ) as ConflictRemoteVersion;
        } catch {
          remote = null;
        }
      }

      if (!remote) {
        updated.syncStatus = 'synced';
        updated.conflictPayloadJson = null;
        dirty = true;
      } else {
        const remoteHealed = healToInFlowDocument(remote.contentJson, {
          extraImages: candidateImgs,
        });
        const outcome = evaluateSyncMerge({
          entryDateKey: updated.entryDateKey,
          localTitle: updated.title,
          localContentJson: updated.contentJson,
          localPlainText: updated.plainText,
          localMood: updated.mood,
          localMargin: updated.showMarginLine,
          localUpdatedAt: updated.updatedAt,
          localBaseUpdatedAt: updated.baseUpdatedAt,
          localHasPendingEdits: true,
          remoteTitle: remote.title,
          remoteContentJson: remoteHealed.contentJson,
          remotePlainText: remote.plainText || remoteHealed.plainText,
          remoteMood: remote.mood,
          remoteMargin: remote.showMarginLine,
          remoteUpdatedAt: remote.updatedAt,
          flagDivergentWhenBothNonEmpty: true,
        });

        if (outcome === 'adoptRemote') {
          updated = {
            ...updated,
            title: remote.title,
            contentJson: remoteHealed.contentJson,
            plainText: remote.plainText.trim() || remoteHealed.plainText,
            mood: remote.mood,
            showMarginLine: remote.showMarginLine,
            tagIds:
              remote.tagIds?.length > 0 ? remote.tagIds : updated.tagIds,
            updatedAt: remote.updatedAt,
            baseUpdatedAt: remote.updatedAt,
            syncStatus: 'synced',
            conflictPayloadJson: null,
          };
          dirty = true;
        } else if (outcome === 'keepLocal') {
          updated = {
            ...updated,
            baseUpdatedAt: remote.updatedAt,
            syncStatus: 'pendingUpsert',
            conflictPayloadJson: null,
          };
          dirty = true;
        } else if (outcome === 'identical') {
          updated = {
            ...updated,
            baseUpdatedAt: remote.updatedAt,
            syncStatus: 'synced',
            conflictPayloadJson: null,
          };
          dirty = true;
        }
      }
    }

    if (dirty) {
      await localStore.upsertEntry(updated);
      healedCount++;
    }
  }
  return healedCount;
}

export async function saveJournalEntry(opts: {
  id?: string;
  userId: string;
  entryDate: Date;
  title: string;
  contentJson: string;
  plainText: string;
  mood: string | null;
  showMarginLine: boolean;
  tagIds: string[];
}): Promise<JournalEntry> {
  const dateKey = toDateKey(opts.entryDate);
  const existing = opts.id
    ? await localStore.getEntryById(opts.id)
    : await localStore.getEntryByDateKey(opts.userId, dateKey);

  const healed = healToInFlowDocument(opts.contentJson);
  const effectivePlain = opts.plainText.trim() || healed.plainText;

  const now = new Date().toISOString();
  const offline = isOfflineAccount(opts.userId);

  const nextEntry: JournalEntry = {
    id: existing?.id ?? opts.id ?? uuidv4(),
    userId: opts.userId,
    entryDateKey: dateKey,
    title: opts.title,
    contentJson: healed.contentJson,
    plainText: effectivePlain,
    mood: opts.mood,
    showMarginLine: opts.showMarginLine,
    tagIds: [...opts.tagIds],
    createdAt: existing?.createdAt ?? now,
    updatedAt: now,
    baseUpdatedAt: existing?.baseUpdatedAt ?? null,
    syncStatus:
      existing?.syncStatus === 'conflict'
        ? 'conflict'
        : offline
          ? 'synced'
          : 'pendingUpsert',
    conflictPayloadJson: existing?.conflictPayloadJson ?? null,
    deletedAt: null,
  };

  const saved = await localStore.upsertEntry(nextEntry);
  await hydrateInlineImagesForEntry(opts.userId, saved);
  return saved;
}

export async function deleteJournalEntry(entry: JournalEntry): Promise<void> {
  await localStore.softDeleteEntry(
    entry.id,
    isOfflineAccount(entry.userId)
  );
}

export async function resolveEntryConflict(
  localEntry: JournalEntry,
  choice: ConflictChoice
): Promise<JournalEntry> {
  const remote: ConflictRemoteVersion | null = localEntry.conflictPayloadJson
    ? (JSON.parse(localEntry.conflictPayloadJson) as ConflictRemoteVersion)
    : null;

  if (!remote) {
    return localStore.upsertEntry({
      ...localEntry,
      syncStatus: 'pendingUpsert',
      conflictPayloadJson: null,
    });
  }

  const now = new Date().toISOString();
  const entryImgs = await localStore.getImagesForEntry(localEntry.id);

  if (choice === 'keepLocal') {
    const healed = healToInFlowDocument(localEntry.contentJson, {
      extraImages: entryImgs,
    });
    return localStore.upsertEntry({
      ...localEntry,
      contentJson: healed.contentJson,
      plainText: localEntry.plainText.trim() || healed.plainText,
      updatedAt: now,
      baseUpdatedAt: remote.updatedAt,
      syncStatus: 'pendingUpsert',
      conflictPayloadJson: null,
    });
  }

  if (choice === 'keepRemote') {
    const healed = healToInFlowDocument(remote.contentJson, {
      extraImages: entryImgs,
    });
    return localStore.upsertEntry({
      ...localEntry,
      title: remote.title,
      contentJson: healed.contentJson,
      plainText: remote.plainText.trim() || healed.plainText,
      mood: remote.mood,
      showMarginLine: remote.showMarginLine,
      tagIds: remote.tagIds?.length ? remote.tagIds : localEntry.tagIds,
      updatedAt: remote.updatedAt,
      baseUpdatedAt: remote.updatedAt,
      syncStatus: 'synced',
      conflictPayloadJson: null,
    });
  }

  const merged = mergeNotebookDocuments(
    localEntry.contentJson,
    remote.contentJson
  );
  const healedMerged = healToInFlowDocument(merged.contentJson, {
    extraImages: entryImgs,
  });
  const mergedTags = Array.from(
    new Set([...localEntry.tagIds, ...(remote.tagIds ?? [])])
  );
  return localStore.upsertEntry({
    ...localEntry,
    title: localEntry.title.trim() ? localEntry.title : remote.title,
    contentJson: healedMerged.contentJson,
    plainText: healedMerged.plainText,
    mood: localEntry.mood || remote.mood,
    tagIds: mergedTags,
    updatedAt: now,
    baseUpdatedAt: remote.updatedAt,
    syncStatus: 'pendingUpsert',
    conflictPayloadJson: null,
  });
}

export async function saveTag(opts: {
  id?: string;
  userId: string;
  name: string;
  color: string;
}): Promise<JournalTag> {
  const now = new Date().toISOString();
  const offline = isOfflineAccount(opts.userId);
  const existing = opts.id ? await localStore.getTagById(opts.id) : undefined;
  const tag: JournalTag = {
    id: opts.id ?? uuidv4(),
    userId: opts.userId,
    name: opts.name.trim(),
    color: opts.color,
    createdAt: existing?.createdAt ?? now,
    updatedAt: now,
    syncStatus: offline ? 'synced' : 'pendingUpsert',
  };
  await localStore.upsertTag(tag);
  return tag;
}

export async function deleteTag(tag: JournalTag): Promise<void> {
  await localStore.softDeleteTag(tag.id, isOfflineAccount(tag.userId));
  const all = await localStore.getAllEntries(tag.userId);
  for (const e of all) {
    if (e.tagIds.includes(tag.id)) {
      await localStore.upsertEntry({
        ...e,
        tagIds: e.tagIds.filter((id) => id !== tag.id),
        updatedAt: new Date().toISOString(),
        syncStatus: isOfflineAccount(tag.userId) ? 'synced' : 'pendingUpsert',
      });
    }
  }
}

export async function addImageToEntry(opts: {
  id?: string;
  userId: string;
  entryId: string;
  blobOrDataUrl: Blob | string;
  filename?: string | null;
  width: number;
  height: number;
  displayWidth?: number;
}): Promise<JournalImageRecord> {
  const id = opts.id ?? uuidv4();
  const rawBlob =
    typeof opts.blobOrDataUrl === 'string'
      ? await (await fetch(opts.blobOrDataUrl)).blob()
      : opts.blobOrDataUrl;

  let finalBlob: Blob = rawBlob;
  let width = opts.width;
  let height = opts.height;
  let ext: 'webp' | 'png' | 'jpg' = extFromBlob(rawBlob);

  try {
    const webp = await convertImageToWebp(rawBlob);
    finalBlob = webp.blob;
    width = webp.width || width;
    height = webp.height || height;
    ext = webp.extension;
  } catch {
    // Keep original blob if conversion unavailable
  }

  await localStore.saveImageBlob(id, finalBlob);

  const rec: JournalImageRecord = {
    id,
    userId: opts.userId,
    entryId: opts.entryId,
    storagePath: `${opts.userId}/${opts.entryId}/${id}.${ext}`,
    originalFilename: opts.filename || `${id}.${ext}`,
    width,
    height,
    displayWidth: opts.displayWidth ?? 360,
    createdAt: new Date().toISOString(),
    deletedAt: null,
    syncStatus: isOfflineAccount(opts.userId) ? 'synced' : 'pendingUpsert',
  };
  await localStore.upsertImageRecord(rec);
  return rec;
}

export async function updateImageBytes(
  image: JournalImageRecord | string,
  blobOrDataUrl: Blob | string,
  width: number,
  height: number
): Promise<JournalImageRecord> {
  const imageId = typeof image === 'string' ? image : image.id;
  const rawBlob =
    typeof blobOrDataUrl === 'string'
      ? await (await fetch(blobOrDataUrl)).blob()
      : blobOrDataUrl;

  let finalBlob: Blob = rawBlob;
  let nextW = width;
  let nextH = height;
  let ext: 'webp' | 'png' | 'jpg' = extFromBlob(rawBlob);

  try {
    const webp = await convertImageToWebp(rawBlob);
    finalBlob = webp.blob;
    nextW = webp.width || width;
    nextH = webp.height || height;
    ext = webp.extension;
  } catch {
    // fallback
  }

  await localStore.saveImageBlob(imageId, finalBlob);
  const existing =
    (await localStore.getImageById(imageId)) ??
    (typeof image === 'string' ? undefined : image);

  const updated: JournalImageRecord = {
    id: imageId,
    userId: existing?.userId ?? APP_CONSTANTS.guestUserId,
    entryId: existing?.entryId ?? imageId,
    storagePath: `${existing?.userId ?? APP_CONSTANTS.guestUserId}/${existing?.entryId ?? imageId}/${imageId}.${ext}`,
    originalFilename: existing?.originalFilename ?? `${imageId}.${ext}`,
    width: nextW,
    height: nextH,
    displayWidth: existing?.displayWidth ?? 360,
    createdAt: existing?.createdAt ?? new Date().toISOString(),
    deletedAt: null,
    syncStatus: isOfflineAccount(existing?.userId ?? APP_CONSTANTS.guestUserId)
      ? 'synced'
      : 'pendingUpsert',
  };
  await localStore.upsertImageRecord(updated);
  return updated;
}

export async function removeImageFromEntry(
  image: JournalImageRecord | string
): Promise<void> {
  const imageId = typeof image === 'string' ? image : image.id;
  const existing =
    (await localStore.getImageById(imageId)) ??
    (typeof image === 'string' ? undefined : image);
  if (!existing) return;
  await localStore.deleteImageRecord(
    imageId,
    isOfflineAccount(existing.userId)
  );
}

// Single-flight lock + coalescing queue for web Drive sync
let activeSyncPromise: Promise<{
  summary: SyncSummary;
  preferences: AppPreferencesState;
}> | null = null;

/**
 * Fast incremental bi-directional synchronization backed by Google Drive
 * (`Candlebook/entries/YYYY-MM-DD/entry.txt` + `images/<id>.webp` + legacy reader).
 */
export async function syncAllWithGoogleDrive(
  userId: string,
  localPrefs: AppPreferencesState,
  opts: { interactive?: boolean; forceUploadDates?: string[] } = {}
): Promise<{ summary: SyncSummary; preferences: AppPreferencesState }> {
  if (activeSyncPromise) {
    return activeSyncPromise;
  }

  const runner = (async () => {
    if (isOfflineAccount(userId)) {
      return {
        summary: {
          pushedEntries: 0,
          pulledEntries: 0,
          uploadedImages: 0,
          conflictsFound: 0,
          errorMessage: null,
        },
        preferences: localPrefs,
      };
    }

    let token = drive.getCachedDriveToken();
    if (!token || !token.hasDriveScope) {
      try {
        token = await drive.authorizeGoogleDrive(Boolean(opts.interactive));
      } catch {
        return {
          summary: {
            pushedEntries: 0,
            pulledEntries: 0,
            uploadedImages: 0,
            conflictsFound: 0,
            errorMessage: 'DRIVE_AUTH_REQUIRED',
          },
          preferences: localPrefs,
        };
      }
    }

    let pushedEntries = 0;
    let pulledEntries = 0;
    let uploadedImages = 0;
    let conflictsFound = 0;

    try {
      await autoHealAllEntriesAndConflicts(userId);

      const preEntries = await localStore.getAllEntriesIncludingDeleted(userId);
      const localByDatePre = new Map(preEntries.map((e) => [e.entryDateKey, e]));
      const preImages = await localStore.getAllImagesIncludingDeleted(userId);
      const preImageById = new Map(preImages.map((im) => [im.id, im]));
      const knownIndex = drive.loadLocalDriveIndex(userId);

      // Build quick check map of local blobs for incremental skip
      const localBlobAvailable = new Set<string>();
      await Promise.all(
        preImages.map(async (im) => {
          if (!im.deletedAt) {
            const b = await localStore.getImageBlob(im.id);
            if (b) localBlobAvailable.add(im.id);
          }
        })
      );

      // 1. Fetch remote changes incrementally
      const remoteState = await drive.fetchAllFromGoogleDrive(token, userId, {
        knownIndex,
        isLocalEntrySynced: (dk) => {
          const loc = localByDatePre.get(dk);
          return Boolean(
            loc && !loc.deletedAt && loc.syncStatus === 'synced'
          );
        },
        hasLocalImage: (imgId) => localBlobAvailable.has(imgId),
      });

      const deletedEntryIds = new Set<string>([
        ...(remoteState.manifest?.deletedEntryIds ?? []),
        ...(remoteState.indexV2?.deletedEntryIds ?? []),
        ...(knownIndex.deletedEntryIds ?? []),
      ]);
      const deletedTagIds = new Set<string>([
        ...(remoteState.manifest?.deletedTagIds ?? []),
        ...(remoteState.indexV2?.deletedTagIds ?? []),
        ...(knownIndex.deletedTagIds ?? []),
      ]);
      const deletedImageIds = new Set<string>([
        ...(remoteState.manifest?.deletedImageIds ?? []),
        ...(remoteState.indexV2?.deletedImageIds ?? []),
        ...(knownIndex.deletedImageIds ?? []),
      ]);

      // 2. Sync Tags
      const localTags = await localStore.getAllTagsIncludingPendingDelete(userId);
      for (const tag of localTags) {
        if (tag.syncStatus === 'pendingDelete') {
          deletedTagIds.add(tag.id);
          await localStore.hardDeleteTagLocal(tag.id);
        }
      }

      const remoteTagsMap = new Map<string, JournalTag>();
      for (const rt of remoteState.manifest?.tags ?? []) {
        remoteTagsMap.set(rt.id, rt);
      }
      for (const rt of remoteState.indexV2?.tags ?? []) {
        remoteTagsMap.set(rt.id, rt);
      }
      for (const rt of remoteState.entryTags) {
        remoteTagsMap.set(rt.id, rt);
      }
      for (const rt of remoteTagsMap.values()) {
        if (deletedTagIds.has(rt.id)) continue;
        const localMatch = localTags.find((t) => t.id === rt.id);
        if (!localMatch || localMatch.syncStatus === 'synced') {
          await localStore.upsertTag({ ...rt, userId, syncStatus: 'synced' });
        }
      }

      const allTagsNow = await localStore.getAllTags(userId);
      const tagsByIdNow = new Map(allTagsNow.map((t) => [t.id, t]));
      const entryByIdPre = new Map(preEntries.map((e) => [e.id, e]));

      // Hydrate inline data:image ops & schedule missing remote images for upload
      const entriesNeedingPush = new Set<string>(
        opts.forceUploadDates ?? []
      );
      const entryDateByImageId = new Map<string, string>();
      for (const e of preEntries) {
        if (e.deletedAt) continue;
        const hydratedInline = await hydrateInlineImagesForEntry(userId, e);
        const decoded = decodeNotebookDocument(e.contentJson);
        for (const ci of decoded.canvasImages) {
          entryDateByImageId.set(ci.imageId, e.entryDateKey);
        }
        for (const ii of extractInlineImagesFromOps(decoded.ops)) {
          entryDateByImageId.set(ii.imageId, e.entryDateKey);
        }
        for (const im of hydratedInline) {
          if (deletedImageIds.has(im.id)) continue;
          const hasRemoteFile = Boolean(
            drive.resolveDriveImageFileId(remoteState.imageFilesByName, im.id)
          );
          if (!hasRemoteFile) {
            entriesNeedingPush.add(e.entryDateKey);
            if (im.syncStatus !== 'pendingUpsert') {
              await localStore.upsertImageRecord({
                ...im,
                syncStatus: 'pendingUpsert',
              });
            }
          }
        }
      }

      // 3. Upload pending images as WebP in bounded parallel
      const localImages =
        await localStore.getAllImagesIncludingDeleted(userId);
      const pendingUploadImages: JournalImageRecord[] = [];
      for (const img of localImages) {
        if (img.syncStatus === 'pendingDelete') {
          deletedImageIds.add(img.id);
          await localStore.deleteImageRecord(img.id, true);
        } else if (img.syncStatus === 'pendingUpsert') {
          pendingUploadImages.push(img);
        }
      }

      await drive.runBounded(pendingUploadImages, 4, async (img) => {
        const blob = await localStore.getImageBlob(img.id);
        if (!blob) return;
        const ownerDateKey =
          entryByIdPre.get(img.entryId)?.entryDateKey ??
          entryDateByImageId.get(img.id) ??
          toIstDateKey(img.createdAt);
        const idxEntry = knownIndex.entries[ownerDateKey] ?? { images: {} };
        const pushed = await drive.pushImageToDrive(
          token,
          img.id,
          blob,
          ownerDateKey,
          idxEntry.images?.[img.id]?.fileId
        );
        await localStore.saveImageBlob(img.id, pushed.convertedBlob);
        await localStore.upsertImageRecord({
          ...img,
          storagePath: `${img.userId}/${img.entryId}/${img.id}.${pushed.extension}`,
          width: pushed.width ?? img.width,
          height: pushed.height ?? img.height,
          syncStatus: 'synced',
        });
        if (!idxEntry.images) idxEntry.images = {};
        idxEntry.images[img.id] = {
          id: img.id,
          fileId: pushed.fileId,
          name: `${img.id}.${pushed.extension}`,
          modifiedTime: pushed.modifiedTime,
        };
        knownIndex.entries[ownerDateKey] = idxEntry;
        entriesNeedingPush.add(ownerDateKey);
        uploadedImages += 1;
      });

      // 4. Reconcile entries push & pull with smart empty-vs-content resolution
      const localEntries =
        await localStore.getAllEntriesIncludingDeleted(userId);
      const remoteByDate = new Map(
        remoteState.entries.map((r) => [r.entryDateKey, r])
      );

      for (const localEntry of localEntries) {
        if (localEntry.syncStatus === 'pendingDelete') {
          deletedEntryIds.add(localEntry.id);
          deletedEntryIds.add(localEntry.entryDateKey);
          await drive.deleteDriveEntryFile(
            token,
            localEntry.entryDateKey,
            remoteState.entryFileIdsByDateKey.get(localEntry.entryDateKey)
          );
          await localStore.softDeleteEntry(localEntry.id, true);
          continue;
        }

        const remoteMatch = remoteByDate.get(localEntry.entryDateKey);
        const needsPush =
          localEntry.syncStatus === 'pendingUpsert' ||
          entriesNeedingPush.has(localEntry.entryDateKey) ||
          remoteState.legacyDatesNeedingMigration.has(localEntry.entryDateKey);

        if (!needsPush) continue;

        if (localEntry.syncStatus === 'pendingUpsert' && remoteMatch) {
          const outcome = evaluateSyncMerge({
            entryDateKey: localEntry.entryDateKey,
            localTitle: localEntry.title,
            localContentJson: localEntry.contentJson,
            localPlainText: localEntry.plainText,
            localMood: localEntry.mood,
            localMargin: localEntry.showMarginLine,
            localUpdatedAt: localEntry.updatedAt,
            localBaseUpdatedAt: localEntry.baseUpdatedAt,
            localHasPendingEdits: true,
            remoteTitle: remoteMatch.title,
            remoteContentJson: remoteMatch.contentJson,
            remotePlainText: remoteMatch.plainText,
            remoteMood: remoteMatch.mood,
            remoteMargin: remoteMatch.showMarginLine,
            remoteUpdatedAt: remoteMatch.updatedAt,
          });

          if (outcome === 'adoptRemote' || outcome === 'identical') {
            const healedRemote = healToInFlowDocument(remoteMatch.contentJson, {
              deletedImageIds,
            });
            await localStore.upsertEntry({
              ...remoteMatch,
              id: localEntry.id,
              contentJson: healedRemote.contentJson,
              plainText:
                remoteMatch.plainText.trim() || healedRemote.plainText,
              baseUpdatedAt: remoteMatch.updatedAt,
              syncStatus: 'synced',
              conflictPayloadJson: null,
            });
            pulledEntries += 1;
            continue;
          }

          if (outcome === 'conflict') {
            const conflictPayload = JSON.stringify({
              title: remoteMatch.title,
              contentJson: remoteMatch.contentJson,
              plainText: remoteMatch.plainText,
              mood: remoteMatch.mood,
              showMarginLine: remoteMatch.showMarginLine,
              tagIds: remoteMatch.tagIds,
              updatedAt: remoteMatch.updatedAt,
            });
            await localStore.upsertEntry({
              ...localEntry,
              syncStatus: 'conflict',
              conflictPayloadJson: conflictPayload,
            });
            conflictsFound += 1;
            continue;
          }
        }

        const resolvedTags = localEntry.tagIds
          .map((id) => tagsByIdNow.get(id))
          .filter((t): t is JournalTag => Boolean(t));
        const byEntry = await localStore.getImagesForEntry(localEntry.id);
        const healedLocal = healToInFlowDocument(localEntry.contentJson, {
          extraImages: byEntry,
          deletedImageIds,
        });
        const cleanLocal: JournalEntry = {
          ...localEntry,
          contentJson: healedLocal.contentJson,
          plainText: localEntry.plainText.trim() || healedLocal.plainText,
        };

        const idxEntry = knownIndex.entries[cleanLocal.entryDateKey] ?? {};
        const pushed = await drive.pushEntryToDrive(
          token,
          cleanLocal,
          resolvedTags,
          byEntry,
          idxEntry.txtFileId
        );
        idxEntry.txtFileId = pushed.fileId;
        idxEntry.modifiedTime = pushed.modifiedTime;
        idxEntry.contentHash = pushed.contentHash;
        if (remoteState.legacyDatesNeedingMigration.has(cleanLocal.entryDateKey)) {
          idxEntry.migratedFromLegacy = true;
        }
        knownIndex.entries[cleanLocal.entryDateKey] = idxEntry;

        await localStore.upsertEntry({
          ...cleanLocal,
          baseUpdatedAt: cleanLocal.updatedAt,
          syncStatus: 'synced',
          conflictPayloadJson: null,
        });
        pushedEntries += 1;
      }

      // 5. Pull remote entries missing locally or newer remotely
      const updatedLocalEntries =
        await localStore.getAllEntriesIncludingDeleted(userId);
      const localByDate = new Map(
        updatedLocalEntries.map((l) => [l.entryDateKey, l])
      );
      const entriesMigratedFromRemote: JournalEntry[] = [];

      for (const remoteEntry of remoteState.entries) {
        if (
          deletedEntryIds.has(remoteEntry.id) ||
          deletedEntryIds.has(remoteEntry.entryDateKey)
        ) {
          continue;
        }
        const localMatch = localByDate.get(remoteEntry.entryDateKey);
        if (!localMatch) {
          const healed = healToInFlowDocument(remoteEntry.contentJson, {
            deletedImageIds,
          });
          const saved = await localStore.upsertEntry({
            ...remoteEntry,
            contentJson: healed.contentJson,
            plainText: remoteEntry.plainText.trim() || healed.plainText,
          });
          await hydrateInlineImagesForEntry(userId, saved);
          if (remoteState.legacyDatesNeedingMigration.has(saved.entryDateKey)) {
            entriesMigratedFromRemote.push(saved);
          }
          pulledEntries += 1;
        } else if (localMatch.syncStatus === 'synced') {
          const outcome = evaluateSyncMerge({
            entryDateKey: localMatch.entryDateKey,
            localTitle: localMatch.title,
            localContentJson: localMatch.contentJson,
            localPlainText: localMatch.plainText,
            localMood: localMatch.mood,
            localMargin: localMatch.showMarginLine,
            localUpdatedAt: localMatch.updatedAt,
            localBaseUpdatedAt: localMatch.baseUpdatedAt,
            localHasPendingEdits: false,
            remoteTitle: remoteEntry.title,
            remoteContentJson: remoteEntry.contentJson,
            remotePlainText: remoteEntry.plainText,
            remoteMood: remoteEntry.mood,
            remoteMargin: remoteEntry.showMarginLine,
            remoteUpdatedAt: remoteEntry.updatedAt,
          });
          if (outcome === 'adoptRemote') {
            const healed = healToInFlowDocument(remoteEntry.contentJson, {
              extraImages: await localStore.getImagesForEntry(localMatch.id),
              deletedImageIds,
            });
            const saved = await localStore.upsertEntry({
              ...remoteEntry,
              id: localMatch.id,
              contentJson: healed.contentJson,
              plainText: remoteEntry.plainText.trim() || healed.plainText,
              baseUpdatedAt: remoteEntry.updatedAt,
              syncStatus: 'synced',
              conflictPayloadJson: null,
            });
            await hydrateInlineImagesForEntry(userId, saved);
            if (remoteState.legacyDatesNeedingMigration.has(saved.entryDateKey)) {
              entriesMigratedFromRemote.push(saved);
            }
            pulledEntries += 1;
          }
        }
      }

      // 6. Download missing remote images & heal orphaned date images cleanly IN-FLOW
      const afterPullEntries = await localStore.getAllEntries(userId);
      const localAfterById = new Map(afterPullEntries.map((e) => [e.id, e]));
      const localAfterByDate = new Map(
        afterPullEntries.map((e) => [e.entryDateKey, e])
      );
      const remoteById = new Map(remoteState.entries.map((e) => [e.id, e]));

      const remoteImagesMap = new Map<string, JournalImageRecord>();
      for (const ri of remoteState.manifest?.images ?? []) {
        remoteImagesMap.set(ri.id, ri);
      }
      for (const ri of remoteState.entryImages) {
        remoteImagesMap.set(ri.id, ri);
      }
      for (const [dateKey, refs] of remoteState.dateImageFilesByDateKey.entries()) {
        const ownerEntry = localAfterByDate.get(dateKey);
        for (const ref of refs) {
          if (deletedImageIds.has(ref.imageId) || remoteImagesMap.has(ref.imageId)) {
            continue;
          }
          remoteImagesMap.set(ref.imageId, {
            id: ref.imageId,
            userId,
            entryId: ownerEntry?.id ?? `${userId}:${dateKey}`,
            storagePath: `${userId}/${ownerEntry?.id ?? dateKey}/${ref.name}`,
            originalFilename: ref.name,
            width: null,
            height: null,
            displayWidth: 360,
            createdAt: ownerEntry?.createdAt ?? `${dateKey}T00:00:00.000Z`,
            deletedAt: null,
            syncStatus: 'synced',
          });
        }
      }

      const imgsNeedingAnchorByEntryId = new Map<
        string,
        JournalImageRecord[]
      >();
      await drive.runBounded(
        Array.from(remoteImagesMap.values()).filter(
          (ri) => !ri.deletedAt && !deletedImageIds.has(ri.id)
        ),
        4,
        async (ri) => {
          const remoteOwner = remoteById.get(ri.entryId);
          const localOwner =
            localAfterById.get(ri.entryId) ??
            (remoteOwner
              ? localAfterByDate.get(remoteOwner.entryDateKey)
              : undefined) ??
            localAfterByDate.get(toIstDateKey(ri.createdAt));
          const resolvedEntryId = localOwner?.id ?? ri.entryId;

          let ext: 'webp' | 'png' | 'jpg' = ri.storagePath
            ?.toLowerCase()
            .endsWith('.png')
            ? 'png'
            : 'webp';
          const existingBlob =
            preImageById.get(ri.id) != null
              ? await localStore.getImageBlob(ri.id)
              : await localStore.getImageBlob(ri.id);
          if (!existingBlob) {
            const driveId = drive.resolveDriveImageFileId(
              remoteState.imageFilesByName,
              ri.id
            );
            if (driveId) {
              const downloaded = await drive.downloadDriveImageBlob(
                token,
                driveId
              );
              if (downloaded) {
                ext = extFromBlob(downloaded);
                await localStore.saveImageBlob(ri.id, downloaded);
              }
            }
          } else {
            ext = extFromBlob(existingBlob);
          }

          const savedImg: JournalImageRecord = {
            ...ri,
            userId,
            entryId: resolvedEntryId,
            storagePath: `${userId}/${resolvedEntryId}/${ri.id}.${ext}`,
            syncStatus: 'synced',
          };
          await localStore.upsertImageRecord(savedImg);

          if (localOwner) {
            const list = imgsNeedingAnchorByEntryId.get(localOwner.id) ?? [];
            list.push(savedImg);
            imgsNeedingAnchorByEntryId.set(localOwner.id, list);
          }
        }
      );

      // Anchor any orphaned/missing date images cleanly IN-FLOW (never floating!)
      for (const [entryId, imgs] of imgsNeedingAnchorByEntryId.entries()) {
        const owner = localAfterById.get(entryId);
        if (!owner) continue;
        const healed = healToInFlowDocument(owner.contentJson, {
          extraImages: imgs,
          deletedImageIds,
        });
        if (healed.changed) {
          await localStore.upsertEntry({
            ...owner,
            contentJson: healed.contentJson,
            plainText: owner.plainText.trim() || healed.plainText,
          });
        }
      }

      // 7. Non-destructive background migration of any legacy-only dates into V2 `.txt` + `.webp`
      if (entriesMigratedFromRemote.length > 0) {
        await drive.runBounded(entriesMigratedFromRemote, 3, async (mEntry) => {
          try {
            const freshEntry =
              (await localStore.getEntryById(mEntry.id)) ?? mEntry;
            const entryImgs = await localStore.getImagesForEntry(freshEntry.id);
            await drive.runBounded(entryImgs, 3, async (im) => {
              const blob = await localStore.getImageBlob(im.id);
              if (!blob) return;
              const pushedImg = await drive.pushImageToDrive(
                token,
                im.id,
                blob,
                freshEntry.entryDateKey
              );
              await localStore.saveImageBlob(im.id, pushedImg.convertedBlob);
              const idxE = knownIndex.entries[freshEntry.entryDateKey] ?? {};
              if (!idxE.images) idxE.images = {};
              idxE.images[im.id] = {
                id: im.id,
                fileId: pushedImg.fileId,
                name: `${im.id}.${pushedImg.extension}`,
                modifiedTime: pushedImg.modifiedTime,
              };
              knownIndex.entries[freshEntry.entryDateKey] = idxE;
            });

            const pushedTxt = await drive.pushEntryToDrive(
              token,
              freshEntry,
              [],
              entryImgs
            );
            const idxE = knownIndex.entries[freshEntry.entryDateKey] ?? {};
            idxE.txtFileId = pushedTxt.fileId;
            idxE.modifiedTime = pushedTxt.modifiedTime;
            idxE.contentHash = pushedTxt.contentHash;
            idxE.migratedFromLegacy = true;
            knownIndex.entries[freshEntry.entryDateKey] = idxE;
          } catch {
            // Legacy files remain safe on Drive; migration retries cleanly later.
          }
        });
      }

      // 8. Finalize index + tags + preferences
      const finalEntries = await localStore.getAllEntries(userId);
      const finalTags = await localStore.getAllTags(userId);
      for (const t of finalTags) {
        if (t.syncStatus !== 'synced') {
          await localStore.upsertTag({ ...t, syncStatus: 'synced' });
        }
      }
      const finalImages = await localStore.getAllImages(userId);

      // Merge remote index info + our updates cleanly into cached index
      if (remoteState.indexV2?.entries) {
        for (const [dk, rIdx] of Object.entries(remoteState.indexV2.entries)) {
          knownIndex.entries[dk] = {
            ...rIdx,
            ...(knownIndex.entries[dk] ?? {}),
          };
        }
      }
      const nowUtc = new Date().toISOString();
      knownIndex.lastSyncAtUtc = nowUtc;
      knownIndex.lastSyncAtIst = toIstIsoString(nowUtc);
      knownIndex.tags = finalTags;
      knownIndex.deletedEntryIds = Array.from(deletedEntryIds);
      knownIndex.deletedTagIds = Array.from(deletedTagIds);
      knownIndex.deletedImageIds = Array.from(deletedImageIds);
      drive.saveLocalDriveIndex(userId, knownIndex);

      await Promise.all([
        drive.pushIndexV2ToDrive(token, knownIndex),
        drive.pushManifestToDrive(token, {
          entriesCount: finalEntries.length,
          tags: finalTags,
          images: finalImages,
          deletedEntryIds: Array.from(deletedEntryIds),
          deletedTagIds: Array.from(deletedTagIds),
          deletedImageIds: Array.from(deletedImageIds),
        }),
      ]);

      const syncedPrefs = await drive.syncPreferencesWithGoogleDrive(
        token,
        localPrefs
      );

      // Update sizePreset helper usage clean
      void sizePresetFromWidth;
      void (null as unknown as QuillDeltaOp);

      return {
        summary: {
          pushedEntries,
          pulledEntries,
          uploadedImages,
          conflictsFound,
          errorMessage: null,
        },
        preferences: syncedPrefs,
      };
    } catch (err) {
      return {
        summary: {
          pushedEntries,
          pulledEntries,
          uploadedImages,
          conflictsFound,
          errorMessage: err instanceof Error ? err.message : String(err),
        },
        preferences: localPrefs,
      };
    }
  })();

  activeSyncPromise = runner;
  try {
    return await runner;
  } finally {
    if (activeSyncPromise === runner) {
      activeSyncPromise = null;
    }
  }
}
