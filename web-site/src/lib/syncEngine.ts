import { v4 as uuidv4 } from 'uuid';
import { APP_CONSTANTS } from '@/lib/constants';
import { toDateKey } from '@/lib/dateUtils';
import * as drive from '@/lib/googleDriveService';
import * as localStore from '@/lib/localStore';
import {
  decodeNotebookDocument,
  encodeNotebookDocument,
  extractInlineImagesFromOps,
  mergeNotebookDocuments,
  parseImageDataUri,
} from '@/lib/notebookCodec';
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

/**
 * Ensures any inline document images (`{"insert":{"image":"data:image/..."}}`)
 * embedded inside an entry's Quill Delta are extracted into IndexedDB
 * (`images` + `image_blobs`) so they appear in Chart Gallery and sync as binary
 * files to Google Drive (`Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>/images/`).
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

    await localStore.saveImageBlob(inline.imageId, parsed.blob);
    const dims = await measureBlobDimensions(parsed.blob);
    const rec: JournalImageRecord = {
      id: inline.imageId,
      userId,
      entryId: entry.id,
      storagePath: `${userId}/${entry.id}/${inline.imageId}.${parsed.extension}`,
      originalFilename: `inline_chart.${parsed.extension}`,
      width: dims?.width ?? existingRec?.width ?? null,
      height: dims?.height ?? existingRec?.height ?? null,
      displayWidth: existingRec?.displayWidth ?? 420,
      createdAt: existingRec?.createdAt ?? entry.createdAt,
      deletedAt: null,
      syncStatus: offline ? 'synced' : 'pendingUpsert',
    };
    await localStore.upsertImageRecord(rec);
    hydrated.push(rec);
  }

  return hydrated;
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

  const now = new Date().toISOString();
  const offline = isOfflineAccount(opts.userId);

  const nextEntry: JournalEntry = {
    id: existing?.id ?? opts.id ?? uuidv4(),
    userId: opts.userId,
    entryDateKey: dateKey,
    title: opts.title,
    contentJson: opts.contentJson,
    plainText: opts.plainText,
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

  if (choice === 'keepLocal') {
    return localStore.upsertEntry({
      ...localEntry,
      updatedAt: now,
      baseUpdatedAt: remote.updatedAt,
      syncStatus: 'pendingUpsert',
      conflictPayloadJson: null,
    });
  }

  if (choice === 'keepRemote') {
    return localStore.upsertEntry({
      ...localEntry,
      title: remote.title,
      contentJson: remote.contentJson,
      plainText: remote.plainText,
      mood: remote.mood,
      showMarginLine: remote.showMarginLine,
      tagIds: remote.tagIds,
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
  const mergedTags = Array.from(
    new Set([...localEntry.tagIds, ...remote.tagIds])
  );
  return localStore.upsertEntry({
    ...localEntry,
    title: localEntry.title.trim() ? localEntry.title : remote.title,
    contentJson: merged.contentJson,
    plainText: merged.plainText,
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

  const tag: JournalTag = {
    id: opts.id ?? uuidv4(),
    userId: opts.userId,
    name: opts.name.trim(),
    color: opts.color,
    createdAt: now,
    updatedAt: now,
    syncStatus: offline ? 'synced' : 'pendingUpsert',
  };
  return localStore.upsertTag(tag);
}

export async function deleteTag(tag: JournalTag): Promise<void> {
  await localStore.deleteTagLocal(tag.id, isOfflineAccount(tag.userId));
}

function extFromBlobOrUrl(blobOrUrl: Blob | string): string {
  if (blobOrUrl instanceof Blob) {
    const t = blobOrUrl.type.toLowerCase();
    if (t.includes('webp')) return 'webp';
    if (t.includes('jpeg') || t.includes('jpg')) return 'jpg';
    return 'png';
  }
  if (blobOrUrl.startsWith('data:image/webp')) return 'webp';
  if (blobOrUrl.startsWith('data:image/jpeg')) return 'jpg';
  return 'png';
}

export async function addImageToEntry(opts: {
  userId: string;
  entryId: string;
  blobOrDataUrl: Blob | string;
  width: number;
  height: number;
  filename: string | null;
  displayWidth?: number;
}): Promise<JournalImageRecord> {
  const id = uuidv4();
  const now = new Date().toISOString();
  const offline = isOfflineAccount(opts.userId);
  const ext = extFromBlobOrUrl(opts.blobOrDataUrl);

  const record: JournalImageRecord = {
    id,
    userId: opts.userId,
    entryId: opts.entryId,
    storagePath: `${opts.userId}/${opts.entryId}/${id}.${ext}`,
    originalFilename: opts.filename,
    width: opts.width,
    height: opts.height,
    displayWidth: opts.displayWidth ?? 420,
    createdAt: now,
    deletedAt: null,
    syncStatus: offline ? 'synced' : 'pendingUpsert',
  };

  await localStore.saveImageBlob(id, opts.blobOrDataUrl);
  return localStore.upsertImageRecord(record);
}

export async function updateImageBytes(
  image: JournalImageRecord,
  blobOrDataUrl: Blob | string,
  width: number,
  height: number
): Promise<JournalImageRecord> {
  await localStore.saveImageBlob(image.id, blobOrDataUrl);
  const ext = extFromBlobOrUrl(blobOrDataUrl);
  return localStore.upsertImageRecord({
    ...image,
    storagePath: `${image.userId}/${image.entryId}/${image.id}.${ext}`,
    width,
    height,
    syncStatus: isOfflineAccount(image.userId) ? 'synced' : 'pendingUpsert',
  });
}

export async function removeImageFromEntry(
  image: JournalImageRecord
): Promise<void> {
  await localStore.deleteImageRecord(
    image.id,
    isOfflineAccount(image.userId)
  );
}

/**
 * Bi-directional synchronization engine backed by Google Drive (`Candlebook/` folder).
 */
export async function syncAllWithGoogleDrive(
  userId: string,
  localPrefs: AppPreferencesState,
  opts: { interactive?: boolean } = {}
): Promise<{ summary: SyncSummary; preferences: AppPreferencesState }> {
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
    // 1. Fetch remote state from Google Drive
    const remoteState = await drive.fetchAllFromGoogleDrive(token, userId);
    const deletedEntryIds = new Set(remoteState.manifest?.deletedEntryIds ?? []);
    const deletedTagIds = new Set(remoteState.manifest?.deletedTagIds ?? []);
    const deletedImageIds = new Set(remoteState.manifest?.deletedImageIds ?? []);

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
    const preEntries = await localStore.getAllEntriesIncludingDeleted(userId);
    const entryByIdPre = new Map(preEntries.map((e) => [e.id, e]));

    // Auto-migrate any inline document images (e.g. pasted screenshots in 2026-12-04)
    // into IndexedDB & mark missing Drive binary uploads as pendingUpsert.
    const entriesNeedingImageMetadataPush = new Set<string>();
    for (const e of preEntries) {
      if (e.deletedAt) continue;
      const hydratedInline = await hydrateInlineImagesForEntry(userId, e);
      for (const im of hydratedInline) {
        if (deletedImageIds.has(im.id)) continue;
        const hasRemoteFile = Boolean(
          drive.resolveDriveImageFileId(remoteState.imageFilesByName, im.id)
        );
        if (!hasRemoteFile) {
          entriesNeedingImageMetadataPush.add(e.id);
          if (im.syncStatus !== 'pendingUpsert') {
            await localStore.upsertImageRecord({
              ...im,
              syncStatus: 'pendingUpsert',
            });
          }
        }
      }
    }

    // 3. Upload pending images to Drive date-wise folder & prune deleted images
    const entryDateByCanvasImageId = new Map<string, string>();
    for (const e of preEntries) {
      if (e.deletedAt) continue;
      const decoded = decodeNotebookDocument(e.contentJson);
      for (const ci of decoded.canvasImages) {
        entryDateByCanvasImageId.set(ci.imageId, e.entryDateKey);
      }
      for (const ii of extractInlineImagesFromOps(decoded.ops)) {
        entryDateByCanvasImageId.set(ii.imageId, e.entryDateKey);
      }
    }

    const localImages =
      await localStore.getAllImagesIncludingDeleted(userId);
    for (const img of localImages) {
      if (img.syncStatus === 'pendingDelete') {
        deletedImageIds.add(img.id);
        await localStore.deleteImageRecord(img.id, true);
      } else if (img.syncStatus === 'pendingUpsert') {
        const blob = await localStore.getImageBlob(img.id);
        if (blob) {
          const ownerDateKey =
            entryByIdPre.get(img.entryId)?.entryDateKey ??
            entryDateByCanvasImageId.get(img.id) ??
            img.createdAt.slice(0, 10);
          const fmt = await drive.pushImageToDrive(
            token,
            img.id,
            blob,
            ownerDateKey
          );
          await localStore.upsertImageRecord({
            ...img,
            storagePath: `${img.userId}/${img.entryId}/${img.id}.${fmt.extension}`,
            syncStatus: 'synced',
          });
          uploadedImages += 1;
        }
      }
    }

    // 4. Entries push + pull with non-destructive conflict preservation
    const localEntries =
      await localStore.getAllEntriesIncludingDeleted(userId);
    const remoteByDate = new Map(
      remoteState.entries.map((r) => [r.entryDateKey, r])
    );

    for (const localEntry of localEntries) {
      if (localEntry.syncStatus === 'pendingDelete') {
        deletedEntryIds.add(localEntry.id);
        await drive.deleteDriveEntryFile(
          token,
          localEntry.entryDateKey,
          remoteState.entryFileIdsByDateKey.get(localEntry.entryDateKey)
        );
        await localStore.softDeleteEntry(localEntry.id, true);
        continue;
      }

      if (
        localEntry.syncStatus === 'pendingUpsert' ||
        entriesNeedingImageMetadataPush.has(localEntry.id)
      ) {
        const remoteMatch = remoteByDate.get(localEntry.entryDateKey);
        if (
          localEntry.syncStatus === 'pendingUpsert' &&
          remoteMatch &&
          localEntry.baseUpdatedAt &&
          remoteMatch.updatedAt > localEntry.baseUpdatedAt &&
          remoteMatch.contentJson !== localEntry.contentJson
        ) {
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
        } else {
          const resolvedTags = localEntry.tagIds
            .map((id) => tagsByIdNow.get(id))
            .filter((t): t is JournalTag => Boolean(t));
          const byEntry = await localStore.getImagesForEntry(localEntry.id);
          const seenImgIds = new Set(byEntry.map((im) => im.id));
          const imagesForEntry = [...byEntry];
          const decodedLocal = decodeNotebookDocument(localEntry.contentJson);
          for (const ci of decodedLocal.canvasImages) {
            if (!seenImgIds.has(ci.imageId)) {
              const found = await localStore.getImageById(ci.imageId);
              if (found && !found.deletedAt) {
                imagesForEntry.push(found);
                seenImgIds.add(found.id);
              }
            }
          }
          for (const ii of extractInlineImagesFromOps(decodedLocal.ops)) {
            if (!seenImgIds.has(ii.imageId)) {
              const found = await localStore.getImageById(ii.imageId);
              if (found && !found.deletedAt) {
                imagesForEntry.push(found);
                seenImgIds.add(found.id);
              }
            }
          }
          await drive.pushEntryToDrive(
            token,
            localEntry,
            resolvedTags,
            imagesForEntry
          );
          await localStore.upsertEntry({
            ...localEntry,
            baseUpdatedAt: localEntry.updatedAt,
            syncStatus: 'synced',
            conflictPayloadJson: null,
          });
          pushedEntries += 1;
        }
      }
    }

    const updatedLocalEntries =
      await localStore.getAllEntriesIncludingDeleted(userId);
    const localByDate = new Map(
      updatedLocalEntries.map((l) => [l.entryDateKey, l])
    );

    for (const remoteEntry of remoteState.entries) {
      if (deletedEntryIds.has(remoteEntry.id)) continue;
      const localMatch = localByDate.get(remoteEntry.entryDateKey);
      if (!localMatch) {
        await localStore.upsertEntry(remoteEntry);
        await hydrateInlineImagesForEntry(userId, remoteEntry);
        pulledEntries += 1;
      } else if (localMatch.syncStatus === 'synced') {
        const localDecoded = decodeNotebookDocument(localMatch.contentJson);
        const remoteDecoded = decodeNotebookDocument(remoteEntry.contentJson);
        const localImgSet = new Set(
          localDecoded.canvasImages.map((c) => c.imageId)
        );
        const remoteHasExtraImages = remoteDecoded.canvasImages.some(
          (c) => !localImgSet.has(c.imageId) && !deletedImageIds.has(c.imageId)
        );

        if (remoteEntry.updatedAt > localMatch.updatedAt) {
          // Preserve any local non-deleted images that remote didn't know about
          const remoteImgSet = new Set(
            remoteDecoded.canvasImages.map((c) => c.imageId)
          );
          const mergedCanvas = [
            ...remoteDecoded.canvasImages,
            ...localDecoded.canvasImages.filter(
              (c) => !remoteImgSet.has(c.imageId) && !deletedImageIds.has(c.imageId)
            ),
          ];
          await localStore.upsertEntry({
            ...remoteEntry,
            id: localMatch.id,
            contentJson:
              mergedCanvas.length !== remoteDecoded.canvasImages.length
                ? encodeNotebookDocument(remoteDecoded.ops, mergedCanvas)
                : remoteEntry.contentJson,
          });
          await hydrateInlineImagesForEntry(userId, {
            ...remoteEntry,
            id: localMatch.id,
          });
          pulledEntries += 1;
        } else if (remoteHasExtraImages) {
          const mergedCanvas = [
            ...localDecoded.canvasImages,
            ...remoteDecoded.canvasImages.filter(
              (c) => !localImgSet.has(c.imageId) && !deletedImageIds.has(c.imageId)
            ),
          ];
          await localStore.upsertEntry({
            ...localMatch,
            contentJson: encodeNotebookDocument(localDecoded.ops, mergedCanvas),
          });
          pulledEntries += 1;
        }
      }
    }

    // Download missing remote images (from manifest, entry metadata, AND date folders)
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
          displayWidth: 340,
          createdAt: ownerEntry?.createdAt ?? `${dateKey}T00:00:00.000Z`,
          deletedAt: null,
          syncStatus: 'synced',
        });
      }
    }

    for (const ri of remoteImagesMap.values()) {
      if (ri.deletedAt || deletedImageIds.has(ri.id)) continue;
      const remoteOwner = remoteById.get(ri.entryId);
      const localOwner =
        localAfterById.get(ri.entryId) ??
        (remoteOwner
          ? localAfterByDate.get(remoteOwner.entryDateKey)
          : undefined) ??
        localAfterByDate.get(ri.createdAt.slice(0, 10));
      const resolvedEntryId = localOwner?.id ?? ri.entryId;

      let ext = ri.storagePath?.toLowerCase().endsWith('.png') ? 'png' : 'webp';
      const existingBlob = await localStore.getImageBlob(ri.id);
      if (!existingBlob) {
        const driveId = drive.resolveDriveImageFileId(
          remoteState.imageFilesByName,
          ri.id
        );
        if (driveId) {
          const downloaded = await drive.downloadDriveImageBlob(token, driveId);
          if (downloaded) {
            ext = extFromBlobOrUrl(downloaded);
            await localStore.saveImageBlob(ri.id, downloaded);
          }
        }
      } else {
        ext = extFromBlobOrUrl(existingBlob);
      }

      await localStore.upsertImageRecord({
        ...ri,
        userId,
        entryId: resolvedEntryId,
        storagePath: `${userId}/${resolvedEntryId}/${ri.id}.${ext}`,
        syncStatus: 'synced',
      });

      // Heal missing canvasImages attachment only if NOT already inline in delta
      if (localOwner) {
        const decodedOwner = decodeNotebookDocument(localOwner.contentJson);
        const inlineIds = new Set(
          extractInlineImagesFromOps(decodedOwner.ops).map((ii) => ii.imageId)
        );
        if (
          !inlineIds.has(ri.id) &&
          !decodedOwner.canvasImages.some((c) => c.imageId === ri.id)
        ) {
          const ratio =
            ri.width && ri.height && ri.height > 0
              ? ri.width / ri.height
              : 1.5;
          const nextW = ri.displayWidth ?? 320;
          const nextH = Math.round(nextW / Math.max(0.2, ratio));
          const maxY = decodedOwner.canvasImages.reduce(
            (acc, c) => Math.max(acc, c.y + c.height + 16),
            24
          );
          const maxZ = decodedOwner.canvasImages.reduce(
            (acc, c) => Math.max(acc, c.zIndex),
            0
          );
          const repaired = encodeNotebookDocument(decodedOwner.ops, [
            ...decodedOwner.canvasImages,
            {
              id: ri.id,
              imageId: ri.id,
              storagePath: `${userId}/${resolvedEntryId}/${ri.id}.${ext}`,
              x: localOwner.showMarginLine ? 64 : 24,
              y: maxY,
              width: nextW,
              height: nextH,
              lockAspectRatio: true,
              aspectRatio: ratio,
              zIndex: maxZ + 1,
            },
          ]);
          localOwner.contentJson = repaired;
          await localStore.upsertEntry(localOwner);
        }
      }
    }

    // 5. Mark all synced tags & upload final manifest + preferences to Google Drive
    const finalEntries = await localStore.getAllEntries(userId);
    const finalTags = await localStore.getAllTags(userId);
    for (const t of finalTags) {
      if (t.syncStatus !== 'synced') {
        await localStore.upsertTag({ ...t, syncStatus: 'synced' });
      }
    }
    const finalImages = await localStore.getAllImages(userId);

    await drive.pushManifestToDrive(token, {
      entriesCount: finalEntries.length,
      tags: finalTags,
      images: finalImages,
      deletedEntryIds: Array.from(deletedEntryIds),
      deletedTagIds: Array.from(deletedTagIds),
      deletedImageIds: Array.from(deletedImageIds),
    });

    const syncedPrefs = await drive.syncPreferencesWithGoogleDrive(
      token,
      localPrefs
    );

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
}
