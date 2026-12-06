import { v4 as uuidv4 } from 'uuid';
import { APP_CONSTANTS } from '@/lib/constants';
import { toDateKey } from '@/lib/dateUtils';
import * as drive from '@/lib/googleDriveService';
import * as localStore from '@/lib/localStore';
import { mergeNotebookDocuments } from '@/lib/notebookCodec';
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

  return localStore.upsertEntry(nextEntry);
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

export async function addImageToEntry(opts: {
  userId: string;
  entryId: string;
  dataUrl: string;
  width: number;
  height: number;
  filename: string | null;
  displayWidth?: number;
}): Promise<JournalImageRecord> {
  const id = uuidv4();
  const now = new Date().toISOString();
  const offline = isOfflineAccount(opts.userId);

  const record: JournalImageRecord = {
    id,
    userId: opts.userId,
    entryId: opts.entryId,
    storagePath: `${opts.userId}/${opts.entryId}/${id}.png`,
    originalFilename: opts.filename,
    width: opts.width,
    height: opts.height,
    displayWidth: opts.displayWidth ?? 420,
    createdAt: now,
    deletedAt: null,
    syncStatus: offline ? 'synced' : 'pendingUpsert',
  };

  await localStore.saveImageBytes(id, opts.dataUrl);
  return localStore.upsertImageRecord(record);
}

export async function updateImageBytes(
  image: JournalImageRecord,
  dataUrl: string,
  width: number,
  height: number
): Promise<JournalImageRecord> {
  await localStore.saveImageBytes(image.id, dataUrl);
  return localStore.upsertImageRecord({
    ...image,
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

    const remoteTags = remoteState.manifest?.tags ?? [];
    for (const rt of remoteTags) {
      if (deletedTagIds.has(rt.id)) continue;
      const localMatch = localTags.find((t) => t.id === rt.id);
      if (!localMatch || localMatch.syncStatus === 'synced') {
        await localStore.upsertTag({ ...rt, userId, syncStatus: 'synced' });
      }
    }

    // 3. Upload pending images to Drive/images/<id>.png & prune deleted images
    const localImages =
      await localStore.getAllImagesIncludingDeleted(userId);
    for (const img of localImages) {
      if (img.syncStatus === 'pendingDelete') {
        deletedImageIds.add(img.id);
        await localStore.deleteImageRecord(img.id, true);
      } else if (img.syncStatus === 'pendingUpsert') {
        const dataUrl = await localStore.getImageDataUrl(img.id);
        if (dataUrl) {
          await drive.pushImageToDrive(token, img.id, dataUrl);
          await localStore.upsertImageRecord({ ...img, syncStatus: 'synced' });
          uploadedImages += 1;
        }
      }
    }

    // Download missing remote images from Drive
    const remoteImages = remoteState.manifest?.images ?? [];
    for (const ri of remoteImages) {
      if (ri.deletedAt || deletedImageIds.has(ri.id)) continue;
      await localStore.upsertImageRecord({
        ...ri,
        userId,
        storagePath: `${userId}/${ri.entryId}/${ri.id}.png`,
        syncStatus: 'synced',
      });
      const existingData = await localStore.getImageDataUrl(ri.id);
      if (!existingData) {
        const driveId = remoteState.imageFilesByName.get(`${ri.id}.png`);
        if (driveId) {
          const dataUrl = await drive.downloadDriveImageDataUrl(
            token,
            driveId
          );
          if (dataUrl) {
            await localStore.saveImageBytes(ri.id, dataUrl);
          }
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

      if (localEntry.syncStatus === 'pendingUpsert') {
        const remoteMatch = remoteByDate.get(localEntry.entryDateKey);
        if (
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
          await drive.pushEntryToDrive(token, localEntry);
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
        pulledEntries += 1;
      } else if (
        localMatch.syncStatus === 'synced' &&
        remoteEntry.updatedAt > localMatch.updatedAt
      ) {
        await localStore.upsertEntry(remoteEntry);
        pulledEntries += 1;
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
