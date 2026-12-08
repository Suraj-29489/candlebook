import { APP_CONSTANTS } from '@/lib/constants';
import {
  AppPreferencesState,
  JournalEntry,
  JournalImageRecord,
  JournalTag,
  PaperTheme,
  UserProfile,
  WritingFontFamily,
} from '@/types/journal';

const DB_NAME = 'candlebook_journal_v1';
const DB_VERSION = 1;

const STORES = {
  entries: 'entries',
  tags: 'tags',
  images: 'images',
  imageBlobs: 'image_blobs',
  kv: 'kv',
} as const;

const PREF_KEY = 'app_preferences';
const PROFILE_KEY = 'active_profile';
const LS_PREFIX = 'candlebook_ls_v1:';

export function defaultPreferences(): AppPreferencesState {
  return {
    defaultMarginLine: true,
    themePaperTone: 'warmCream',
    writingFontSize: 15.5,
    writingFontFamily: 'sans',
    autoSaveEnabled: true,
    driveMetadata: {
      connectedEmail: null,
      connectedName: null,
      autoBackupEnabled: true,
      lastBackupAt: null,
      lastStatus: null,
      history: [],
    },
  };
}

export function guestProfile(): UserProfile {
  const now = new Date().toISOString();
  return {
    id: APP_CONSTANTS.guestUserId,
    displayName: 'Local Notebook',
    email: null,
    avatarUrl: null,
    createdAt: now,
    updatedAt: now,
    isGuest: true,
  };
}

function openDb(): Promise<IDBDatabase | null> {
  if (typeof window === 'undefined' || !('indexedDB' in window)) {
    return Promise.resolve(null);
  }
  return new Promise((resolve) => {
    try {
      const req = window.indexedDB.open(DB_NAME, DB_VERSION);
      req.onupgradeneeded = () => {
        const db = req.result;
        if (!db.objectStoreNames.contains(STORES.entries)) {
          db.createObjectStore(STORES.entries, { keyPath: 'id' });
        }
        if (!db.objectStoreNames.contains(STORES.tags)) {
          db.createObjectStore(STORES.tags, { keyPath: 'id' });
        }
        if (!db.objectStoreNames.contains(STORES.images)) {
          db.createObjectStore(STORES.images, { keyPath: 'id' });
        }
        if (!db.objectStoreNames.contains(STORES.imageBlobs)) {
          db.createObjectStore(STORES.imageBlobs, { keyPath: 'id' });
        }
        if (!db.objectStoreNames.contains(STORES.kv)) {
          db.createObjectStore(STORES.kv, { keyPath: 'key' });
        }
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => resolve(null);
    } catch {
      resolve(null);
    }
  });
}

async function idbGetAll<T>(storeName: string): Promise<T[]> {
  const db = await openDb();
  if (!db) {
    try {
      const raw = window.localStorage.getItem(`${LS_PREFIX}${storeName}`);
      return raw ? (JSON.parse(raw) as T[]) : [];
    } catch {
      return [];
    }
  }
  return new Promise((resolve) => {
    const tx = db.transaction(storeName, 'readonly');
    const req = tx.objectStore(storeName).getAll();
    req.onsuccess = () => resolve((req.result as T[]) || []);
    req.onerror = () => resolve([]);
  });
}

async function idbGet<T>(storeName: string, key: string): Promise<T | null> {
  const db = await openDb();
  if (!db) {
    try {
      const raw = window.localStorage.getItem(`${LS_PREFIX}${storeName}:${key}`);
      return raw ? (JSON.parse(raw) as T) : null;
    } catch {
      return null;
    }
  }
  return new Promise((resolve) => {
    const tx = db.transaction(storeName, 'readonly');
    const req = tx.objectStore(storeName).get(key);
    req.onsuccess = () => resolve((req.result as T) ?? null);
    req.onerror = () => resolve(null);
  });
}

async function idbPut<T>(storeName: string, value: T, fallbackKey?: string): Promise<void> {
  const db = await openDb();
  if (!db) {
    try {
      if (fallbackKey) {
        window.localStorage.setItem(
          `${LS_PREFIX}${storeName}:${fallbackKey}`,
          JSON.stringify(value)
        );
      }
    } catch {
      // ignore quota errors
    }
    return;
  }
  return new Promise((resolve) => {
    const tx = db.transaction(storeName, 'readwrite');
    tx.objectStore(storeName).put(value);
    tx.oncomplete = () => resolve();
    tx.onerror = () => resolve();
  });
}

async function idbDelete(storeName: string, key: string): Promise<void> {
  const db = await openDb();
  if (!db) {
    try {
      window.localStorage.removeItem(`${LS_PREFIX}${storeName}:${key}`);
    } catch {
      // ignore
    }
    return;
  }
  return new Promise((resolve) => {
    const tx = db.transaction(storeName, 'readwrite');
    tx.objectStore(storeName).delete(key);
    tx.oncomplete = () => resolve();
    tx.onerror = () => resolve();
  });
}

// ---------------------------------------------------------------------------
// Entries
// ---------------------------------------------------------------------------

export async function getAllEntries(userId: string): Promise<JournalEntry[]> {
  const all = await idbGetAll<JournalEntry>(STORES.entries);
  return all
    .filter((e) => e.userId === userId && !e.deletedAt)
    .sort((a, b) => b.entryDateKey.localeCompare(a.entryDateKey));
}

export async function getAllEntriesIncludingDeleted(userId: string): Promise<JournalEntry[]> {
  const all = await idbGetAll<JournalEntry>(STORES.entries);
  return all.filter((e) => e.userId === userId);
}

export async function getEntryByDateKey(
  userId: string,
  dateKey: string
): Promise<JournalEntry | null> {
  const all = await getAllEntries(userId);
  return all.find((e) => e.entryDateKey === dateKey) ?? null;
}

export async function getEntryById(entryId: string): Promise<JournalEntry | null> {
  return idbGet<JournalEntry>(STORES.entries, entryId);
}

export async function upsertEntry(entry: JournalEntry): Promise<JournalEntry> {
  await idbPut(STORES.entries, entry, entry.id);
  return entry;
}

export async function softDeleteEntry(
  entryId: string,
  isOfflineOnly: boolean
): Promise<void> {
  if (isOfflineOnly) {
    await idbDelete(STORES.entries, entryId);
    return;
  }
  const existing = await getEntryById(entryId);
  if (!existing) return;
  const now = new Date().toISOString();
  await upsertEntry({
    ...existing,
    deletedAt: now,
    updatedAt: now,
    syncStatus: 'pendingDelete',
  });
}

// ---------------------------------------------------------------------------
// Tags
// ---------------------------------------------------------------------------

export async function getAllTags(userId: string): Promise<JournalTag[]> {
  const all = await idbGetAll<JournalTag>(STORES.tags);
  return all
    .filter((t) => t.userId === userId && t.syncStatus !== 'pendingDelete')
    .sort((a, b) => a.name.localeCompare(b.name));
}

export async function getAllTagsIncludingPendingDelete(userId: string): Promise<JournalTag[]> {
  const all = await idbGetAll<JournalTag>(STORES.tags);
  return all.filter((t) => t.userId === userId);
}

export async function getTagById(tagId: string): Promise<JournalTag | null> {
  return (await idbGet<JournalTag>(STORES.tags, tagId)) ?? null;
}

export async function upsertTag(tag: JournalTag): Promise<JournalTag> {
  await idbPut(STORES.tags, tag, tag.id);
  return tag;
}

export async function deleteTagLocal(tagId: string, isOfflineOnly: boolean): Promise<void> {
  if (isOfflineOnly) {
    await idbDelete(STORES.tags, tagId);
    return;
  }
  const existing = await idbGet<JournalTag>(STORES.tags, tagId);
  if (!existing) return;
  await upsertTag({
    ...existing,
    syncStatus: 'pendingDelete',
    updatedAt: new Date().toISOString(),
  });
}

export async function softDeleteTag(tagId: string, isOfflineOnly: boolean): Promise<void> {
  await deleteTagLocal(tagId, isOfflineOnly);
}

export async function hardDeleteTagLocal(tagId: string): Promise<void> {
  await idbDelete(STORES.tags, tagId);
}

// ---------------------------------------------------------------------------
// Images + Binary Blobs
// ---------------------------------------------------------------------------

export async function getAllImages(userId: string): Promise<JournalImageRecord[]> {
  const all = await idbGetAll<JournalImageRecord>(STORES.images);
  return all
    .filter((img) => img.userId === userId && !img.deletedAt)
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
}

export async function getAllImagesIncludingDeleted(
  userId: string
): Promise<JournalImageRecord[]> {
  const all = await idbGetAll<JournalImageRecord>(STORES.images);
  return all.filter((img) => img.userId === userId);
}

export async function getImagesForEntry(entryId: string): Promise<JournalImageRecord[]> {
  const all = await idbGetAll<JournalImageRecord>(STORES.images);
  return all
    .filter((img) => img.entryId === entryId && !img.deletedAt)
    .sort((a, b) => a.createdAt.localeCompare(b.createdAt));
}

export async function getImageById(imageId: string): Promise<JournalImageRecord | null> {
  return idbGet<JournalImageRecord>(STORES.images, imageId);
}

export async function upsertImageRecord(
  record: JournalImageRecord
): Promise<JournalImageRecord> {
  await idbPut(STORES.images, record, record.id);
  return record;
}

async function dataUrlToBlob(dataUrl: string): Promise<Blob> {
  const res = await fetch(dataUrl);
  return res.blob();
}

async function blobToDataUrl(blob: Blob): Promise<string> {
  return new Promise((resolve) => {
    const reader = new FileReader();
    reader.onloadend = () => resolve(String(reader.result || ''));
    reader.onerror = () => resolve('');
    reader.readAsDataURL(blob);
  });
}

export async function saveImageBlob(
  imageId: string,
  blobOrDataUrl: Blob | string
): Promise<void> {
  const db = await openDb();
  if (!db) {
    const dataUrl =
      typeof blobOrDataUrl === 'string'
        ? blobOrDataUrl
        : await blobToDataUrl(blobOrDataUrl);
    await idbPut(
      STORES.imageBlobs,
      { id: imageId, dataUrl },
      imageId
    );
    return;
  }
  const blob =
    typeof blobOrDataUrl === 'string'
      ? await dataUrlToBlob(blobOrDataUrl)
      : blobOrDataUrl;
  await idbPut(
    STORES.imageBlobs,
    { id: imageId, blob },
    imageId
  );
}

export async function saveImageBytes(
  imageId: string,
  blobOrDataUrl: Blob | string
): Promise<void> {
  return saveImageBlob(imageId, blobOrDataUrl);
}

export async function getImageBlob(imageId: string): Promise<Blob | null> {
  const rec = await idbGet<{ id: string; blob?: Blob; dataUrl?: string }>(
    STORES.imageBlobs,
    imageId
  );
  if (!rec) return null;
  if (rec.blob instanceof Blob) return rec.blob;
  if (rec.dataUrl) {
    return dataUrlToBlob(rec.dataUrl);
  }
  return null;
}

export async function getImageDataUrl(imageId: string): Promise<string | null> {
  const rec = await idbGet<{ id: string; blob?: Blob; dataUrl?: string }>(
    STORES.imageBlobs,
    imageId
  );
  if (!rec) return null;
  if (rec.dataUrl) return rec.dataUrl;
  if (rec.blob instanceof Blob) {
    return blobToDataUrl(rec.blob);
  }
  return null;
}

export async function deleteImageRecord(
  imageId: string,
  isOfflineOnly: boolean
): Promise<void> {
  if (isOfflineOnly) {
    await idbDelete(STORES.images, imageId);
    await idbDelete(STORES.imageBlobs, imageId);
    return;
  }
  const existing = await getImageById(imageId);
  if (!existing) return;
  await upsertImageRecord({
    ...existing,
    deletedAt: new Date().toISOString(),
    syncStatus: 'pendingDelete',
  });
}

// ---------------------------------------------------------------------------
// Guest -> Signed-in User Migration
// ---------------------------------------------------------------------------

export async function migrateGuestDataToUser(targetUserId: string): Promise<void> {
  if (!targetUserId || targetUserId === APP_CONSTANTS.guestUserId) return;

  const allTags = await idbGetAll<JournalTag>(STORES.tags);
  const existingTargetTags = allTags.filter((t) => t.userId === targetUserId);
  const guestTags = allTags.filter((t) => t.userId === APP_CONSTANTS.guestUserId);
  const tagIdMap = new Map<string, string>();

  for (const gt of guestTags) {
    const match = existingTargetTags.find(
      (t) => t.name.toLowerCase() === gt.name.toLowerCase()
    );
    if (match) {
      tagIdMap.set(gt.id, match.id);
      await idbDelete(STORES.tags, gt.id);
    } else {
      tagIdMap.set(gt.id, gt.id);
      await upsertTag({
        ...gt,
        userId: targetUserId,
        syncStatus: 'pendingUpsert',
      });
    }
  }

  const allEntries = await idbGetAll<JournalEntry>(STORES.entries);
  const guestEntries = allEntries.filter(
    (e) => e.userId === APP_CONSTANTS.guestUserId && !e.deletedAt
  );
  const existingTargetEntries = allEntries.filter(
    (e) => e.userId === targetUserId && !e.deletedAt
  );

  for (const ge of guestEntries) {
    const mappedTagIds = ge.tagIds.map((id) => tagIdMap.get(id) ?? id);
    const conflict = existingTargetEntries.find(
      (e) => e.entryDateKey === ge.entryDateKey
    );
    if (!conflict) {
      await upsertEntry({
        ...ge,
        userId: targetUserId,
        tagIds: mappedTagIds,
        syncStatus: 'pendingUpsert',
      });
    } else {
      // Preserve guest work silently if date already exists on target user
      await idbDelete(STORES.entries, ge.id);
    }
  }

  const allImages = await idbGetAll<JournalImageRecord>(STORES.images);
  for (const img of allImages) {
    if (img.userId === APP_CONSTANTS.guestUserId && !img.deletedAt) {
      const nextPath = `${targetUserId}/${img.entryId}/${img.id}.png`;
      await upsertImageRecord({
        ...img,
        userId: targetUserId,
        storagePath: nextPath,
        syncStatus: 'pendingUpsert',
      });
    }
  }
}

// ---------------------------------------------------------------------------
// Preferences & User Profile
// ---------------------------------------------------------------------------

export async function loadPreferences(): Promise<AppPreferencesState> {
  const row = await idbGet<{ key: string; value: AppPreferencesState }>(
    STORES.kv,
    PREF_KEY
  );
  if (row?.value) {
    return {
      ...defaultPreferences(),
      ...row.value,
      driveMetadata: {
        ...defaultPreferences().driveMetadata,
        ...(row.value.driveMetadata ?? {}),
      },
    };
  }
  return defaultPreferences();
}

export async function savePreferences(prefs: AppPreferencesState): Promise<void> {
  await idbPut(STORES.kv, { key: PREF_KEY, value: prefs }, PREF_KEY);
}

export function serializePreferencesForSync(
  prefs: AppPreferencesState
): Record<string, unknown> {
  return {
    default_margin_line: prefs.defaultMarginLine,
    theme_paper_tone: prefs.themePaperTone,
    writing_font_size: prefs.writingFontSize,
    writing_font_family: prefs.writingFontFamily,
    auto_save_enabled: prefs.autoSaveEnabled,
    gdrive_connected_email: prefs.driveMetadata.connectedEmail,
    gdrive_connected_name: prefs.driveMetadata.connectedName,
    gdrive_auto_backup: prefs.driveMetadata.autoBackupEnabled,
    gdrive_last_backup_at: prefs.driveMetadata.lastBackupAt,
    gdrive_last_status: prefs.driveMetadata.lastStatus,
    gdrive_backup_history: prefs.driveMetadata.history,
    settings_updated_at: new Date().toISOString(),
  };
}

export function mergePreferencesFromRemote(
  current: AppPreferencesState,
  remote: Record<string, unknown>
): AppPreferencesState {
  const next = { ...current, driveMetadata: { ...current.driveMetadata } };
  if (typeof remote.default_margin_line === 'boolean') {
    next.defaultMarginLine = remote.default_margin_line;
  }
  if (
    remote.theme_paper_tone === 'warmCream' ||
    remote.theme_paper_tone === 'crispIvory' ||
    remote.theme_paper_tone === 'agedParchment'
  ) {
    next.themePaperTone = remote.theme_paper_tone as PaperTheme;
  }
  if (typeof remote.writing_font_size === 'number') {
    next.writingFontSize = Math.min(18, Math.max(14, remote.writing_font_size));
  }
  if (
    remote.writing_font_family === 'sans' ||
    remote.writing_font_family === 'serif'
  ) {
    next.writingFontFamily = remote.writing_font_family as WritingFontFamily;
  }
  if (typeof remote.auto_save_enabled === 'boolean') {
    next.autoSaveEnabled = remote.auto_save_enabled;
  }
  if (typeof remote.gdrive_connected_email === 'string' || remote.gdrive_connected_email === null) {
    next.driveMetadata.connectedEmail = remote.gdrive_connected_email as string | null;
  }
  if (typeof remote.gdrive_connected_name === 'string' || remote.gdrive_connected_name === null) {
    next.driveMetadata.connectedName = remote.gdrive_connected_name as string | null;
  }
  if (typeof remote.gdrive_auto_backup === 'boolean') {
    next.driveMetadata.autoBackupEnabled = remote.gdrive_auto_backup;
  }
  if (typeof remote.gdrive_last_backup_at === 'string' || remote.gdrive_last_backup_at === null) {
    next.driveMetadata.lastBackupAt = remote.gdrive_last_backup_at as string | null;
  }
  if (typeof remote.gdrive_last_status === 'string' || remote.gdrive_last_status === null) {
    next.driveMetadata.lastStatus = remote.gdrive_last_status as string | null;
  }
  if (Array.isArray(remote.gdrive_backup_history)) {
    next.driveMetadata.history = remote.gdrive_backup_history.slice(0, 10);
  }
  return next;
}

export async function loadCachedProfile(): Promise<UserProfile | null> {
  const row = await idbGet<{ key: string; value: UserProfile }>(
    STORES.kv,
    PROFILE_KEY
  );
  return row?.value ?? null;
}

export async function saveCachedProfile(profile: UserProfile | null): Promise<void> {
  if (!profile) {
    await idbDelete(STORES.kv, PROFILE_KEY);
    return;
  }
  await idbPut(STORES.kv, { key: PROFILE_KEY, value: profile }, PROFILE_KEY);
}
