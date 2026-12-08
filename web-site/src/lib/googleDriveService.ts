import * as localStore from '@/lib/localStore';
import { toIstDateKey, toIstIsoString } from '@/lib/dateUtils';
import {
  parseDriveTxtEntry,
  serializeEntryToDriveTxt,
} from '@/lib/driveTxtCodec';
import {
  convertImageToWebp,
  isWebpBytes,
} from '@/lib/imageUtils';
import {
  decodeNotebookDocument,
  extractInlineImagesFromOps,
  healToInFlowDocument,
} from '@/lib/notebookCodec';
import { computeContentHash, evaluateSyncMerge } from '@/lib/syncConflict';
import {
  AppPreferencesState,
  JournalEntry,
  JournalImageRecord,
  JournalTag,
  UserProfile,
} from '@/types/journal';

const DRIVE_API = 'https://www.googleapis.com/drive/v3';
const DRIVE_UPLOAD_API = 'https://www.googleapis.com/upload/drive/v3';
export const DRIVE_FILE_SCOPE = 'https://www.googleapis.com/auth/drive.file';
const ROOT_FOLDER_NAME = 'Candlebook';
const ENTRIES_FOLDER_NAME = 'entries';
const IMAGES_FOLDER_NAME = 'images';
const ENTRY_TXT_FILENAME = 'entry.txt';
const INDEX_V2_FILENAME = 'candlebook-index.v2.json';
const MANIFEST_FILENAME = 'candlebook-manifest.v1.json';
const SETTINGS_FILENAME = 'candlebook-settings.v1.json';
const SESSION_TOKEN_KEY = 'candlebook_gdrive_session_v1';
const LOCAL_INDEX_KEY_PREFIX = 'candlebook_drive_index_v2_';

export type DriveRestoreConflictMode =
  | 'skipExisting'
  | 'preserveLocalMarkConflict';

export interface DriveBackupSummary {
  entriesBackedUp: number;
  imagesBackedUp: number;
  manifestFileId: string | null;
  completedAt: string;
}

export interface DriveRestoreSummary {
  restoredEntries: number;
  skippedEntries: number;
  conflictsCreated: number;
  restoredTags: number;
  restoredImages: number;
}

export interface DriveAuthToken {
  accessToken: string;
  email: string | null;
  name: string | null;
  avatarUrl: string | null;
  sub: string | null;
  hasDriveScope: boolean;
  expiresAt: number;
}

interface DriveFileItem {
  id: string;
  name: string;
  mimeType?: string;
  modifiedTime?: string;
}

export interface DriveIndexImageEntry {
  id: string;
  fileId: string;
  name: string;
  modifiedTime?: string;
}

export interface DriveIndexDateEntry {
  txtFileId?: string;
  modifiedTime?: string;
  contentHash?: string;
  migratedFromLegacy?: boolean;
  images?: Record<string, DriveIndexImageEntry>;
}

export interface DriveIndexV2Payload {
  formatVersion: number;
  app: string;
  lastSyncAtUtc: string;
  lastSyncAtIst: string;
  entries: Record<string, DriveIndexDateEntry>;
  tags?: JournalTag[];
  deletedEntryIds?: string[];
  deletedTagIds?: string[];
  deletedImageIds?: string[];
}

interface GisTokenResponse {
  access_token?: string;
  expires_in?: number;
  scope?: string;
  error?: string;
}

export interface DriveManifestPayload {
  schemaVersion: number;
  app: string;
  backedUpAt: string;
  entriesCount: number;
  tagsCount: number;
  imagesCount: number;
  tags?: JournalTag[];
  images?: JournalImageRecord[];
  deletedEntryIds?: string[];
  deletedTagIds?: string[];
  deletedImageIds?: string[];
}

declare global {
  interface Window {
    google?: {
      accounts?: {
        oauth2?: {
          initTokenClient: (cfg: {
            client_id: string;
            scope: string;
            prompt?: string;
            callback: (resp: GisTokenResponse) => void;
            error_callback?: (err: { type?: string; message?: string }) => void;
          }) => { requestAccessToken: (opts?: { prompt?: string }) => void };
          revoke?: (token: string, done?: () => void) => void;
        };
      };
    };
  }
}

let cachedDriveToken: DriveAuthToken | null = null;

export function getGoogleWebClientId(): string {
  return process.env.NEXT_PUBLIC_GOOGLE_WEB_CLIENT_ID?.trim() || '';
}

export function isGoogleAuthConfigured(): boolean {
  return Boolean(getGoogleWebClientId());
}

export function isDriveWebOAuthConfigured(): boolean {
  return isGoogleAuthConfigured();
}

export function getCachedDriveToken(): DriveAuthToken | null {
  if (!cachedDriveToken && typeof window !== 'undefined') {
    try {
      const raw = window.sessionStorage.getItem(SESSION_TOKEN_KEY);
      if (raw) {
        cachedDriveToken = JSON.parse(raw) as DriveAuthToken;
      }
    } catch {
      cachedDriveToken = null;
    }
  }
  if (!cachedDriveToken) return null;
  if (Date.now() > cachedDriveToken.expiresAt - 60_000) {
    clearCachedDriveToken();
    return null;
  }
  return cachedDriveToken;
}

export function hasActiveDriveAccess(): boolean {
  const token = getCachedDriveToken();
  return Boolean(token && token.hasDriveScope);
}

function setCachedDriveToken(token: DriveAuthToken | null): void {
  cachedDriveToken = token;
  if (typeof window === 'undefined') return;
  try {
    if (token) {
      window.sessionStorage.setItem(SESSION_TOKEN_KEY, JSON.stringify(token));
    } else {
      window.sessionStorage.removeItem(SESSION_TOKEN_KEY);
    }
  } catch {
    // ignore sessionStorage failure
  }
}

export function clearCachedDriveToken(): void {
  setCachedDriveToken(null);
}

export async function fetchServerGoogleSession(): Promise<{
  authenticated: boolean;
  configured: boolean;
  needsReauth: boolean;
  profile: UserProfile | null;
  token: DriveAuthToken | null;
}> {
  if (typeof window === 'undefined') {
    return {
      authenticated: false,
      configured: isGoogleAuthConfigured(),
      needsReauth: false,
      profile: null,
      token: null,
    };
  }
  try {
    const res = await fetch('/api/auth/session', { cache: 'no-store' });
    if (!res.ok) {
      return {
        authenticated: false,
        configured: isGoogleAuthConfigured(),
        needsReauth: false,
        profile: null,
        token: null,
      };
    }
    const data = (await res.json()) as {
      authenticated?: boolean;
      configured?: boolean;
      needsReauth?: boolean;
      profile?: {
        id: string;
        displayName: string | null;
        email: string | null;
        avatarUrl: string | null;
      };
      accessToken?: string | null;
      expiresAt?: number;
      hasDriveScope?: boolean;
    };

    if (!data.authenticated || !data.profile) {
      return {
        authenticated: false,
        configured: Boolean(data.configured),
        needsReauth: false,
        profile: null,
        token: null,
      };
    }

    const now = new Date().toISOString();
    const profile: UserProfile = {
      id: data.profile.id,
      displayName: data.profile.displayName,
      email: data.profile.email,
      avatarUrl: data.profile.avatarUrl,
      createdAt: now,
      updatedAt: now,
      isGuest: false,
    };

    let token: DriveAuthToken | null = null;
    if (data.accessToken && data.expiresAt) {
      token = {
        accessToken: data.accessToken,
        email: data.profile.email,
        name: data.profile.displayName,
        avatarUrl: data.profile.avatarUrl,
        sub: data.profile.id.replace(/^gdrive:/, ''),
        hasDriveScope: Boolean(data.hasDriveScope),
        expiresAt: data.expiresAt,
      };
      setCachedDriveToken(token);
    } else {
      setCachedDriveToken(null);
    }

    return {
      authenticated: true,
      configured: Boolean(data.configured),
      needsReauth: Boolean(data.needsReauth),
      profile,
      token,
    };
  } catch {
    return {
      authenticated: false,
      configured: isGoogleAuthConfigured(),
      needsReauth: false,
      profile: null,
      token: null,
    };
  }
}

export async function signOutServerSession(): Promise<void> {
  clearCachedDriveToken();
  if (typeof window !== 'undefined') {
    await fetch('/api/auth/session', { method: 'DELETE' }).catch(
      () => undefined
    );
  }
}

/**
 * Primary Google Sign-In flow: navigates to Next.js server OAuth endpoint
 * (`GET /api/auth/google`), which requests `openid email profile` + `drive.file`
 * and exchanges the authorization code server-side using `GOOGLE_CLIENT_SECRET`.
 */
export async function signInWithGoogleForDrive(): Promise<{
  profile: UserProfile;
  token: DriveAuthToken;
}> {
  if (typeof window === 'undefined') {
    throw new Error('Google sign-in requires a browser.');
  }
  // Full-page navigation to the server OAuth API endpoint (not a React route)
  // eslint-disable-next-line @next/next/no-location-assign-relative-destination
  window.location.assign(`${window.location.origin}/api/auth/google`);
  return new Promise(() => undefined);
}

/**
 * Ensures an active Google Drive token with `drive.file` permission,
 * transparently refreshing via `/api/auth/session` before prompting OAuth.
 */
export async function authorizeGoogleDrive(
  interactive = true
): Promise<DriveAuthToken> {
  const existing = getCachedDriveToken();
  if (existing && existing.hasDriveScope) return existing;

  const session = await fetchServerGoogleSession();
  if (session.token && session.token.hasDriveScope) {
    return session.token;
  }

  if (interactive && typeof window !== 'undefined') {
    // Full-page navigation to the server OAuth API endpoint (not a React route)
    // eslint-disable-next-line @next/next/no-location-assign-relative-destination
    window.location.assign(
      `${window.location.origin}/api/auth/google?mode=drive`
    );
    return new Promise(() => undefined);
  }

  throw new Error('DRIVE_AUTH_REQUIRED');
}

// ---------------------------------------------------------------------------
// Drive REST v3 Folder & File Helpers
// ---------------------------------------------------------------------------

async function driveFetch(
  accessToken: string,
  url: string,
  init?: RequestInit
): Promise<Response> {
  const res = await fetch(url, {
    ...init,
    headers: {
      Authorization: `Bearer ${accessToken}`,
      ...(init?.headers || {}),
    },
  });
  if (res.status === 401) {
    clearCachedDriveToken();
    throw new Error('Google Drive session expired. Please reconnect Drive.');
  }
  if (!res.ok) {
    const text = await res.text().catch(() => '');
    throw new Error(`Google Drive API error (${res.status}): ${text}`);
  }
  return res;
}

function escapeQueryValue(val: string): string {
  return val.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
}

const cachedFolderIds = new Map<string, string>();
const cachedFilesByParent = new Map<string, DriveFileItem>();

export function clearDriveStructureCache(): void {
  cachedFolderIds.clear();
  cachedFilesByParent.clear();
}

export function loadLocalDriveIndex(userId: string): DriveIndexV2Payload {
  const empty: DriveIndexV2Payload = {
    formatVersion: 2,
    app: 'candlebook',
    lastSyncAtUtc: '',
    lastSyncAtIst: '',
    entries: {},
  };
  if (typeof window === 'undefined') return empty;
  try {
    const raw = window.localStorage.getItem(`${LOCAL_INDEX_KEY_PREFIX}${userId}`);
    if (!raw) return empty;
    const parsed = JSON.parse(raw) as Partial<DriveIndexV2Payload>;
    if (!parsed || typeof parsed !== 'object') return empty;
    return {
      formatVersion: 2,
      app: 'candlebook',
      lastSyncAtUtc: parsed.lastSyncAtUtc ?? '',
      lastSyncAtIst: parsed.lastSyncAtIst ?? '',
      entries: parsed.entries ?? {},
      tags: parsed.tags,
      deletedEntryIds: parsed.deletedEntryIds,
      deletedTagIds: parsed.deletedTagIds,
      deletedImageIds: parsed.deletedImageIds,
    };
  } catch {
    return empty;
  }
}

export function saveLocalDriveIndex(
  userId: string,
  index: DriveIndexV2Payload
): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(
      `${LOCAL_INDEX_KEY_PREFIX}${userId}`,
      JSON.stringify(index)
    );
  } catch {
    // ignore storage quota
  }
}

export async function runBounded<T, R>(
  items: T[],
  concurrency: number,
  task: (item: T) => Promise<R>
): Promise<R[]> {
  if (items.length === 0) return [];
  const results = new Array<R>(items.length);
  let idx = 0;

  const worker = async () => {
    while (true) {
      const i = idx++;
      if (i >= items.length) return;
      results[i] = await task(items[i]);
    }
  };

  const count = Math.min(Math.max(1, concurrency), items.length);
  await Promise.all(Array.from({ length: count }, () => worker()));
  return results;
}

async function findItemByName(
  accessToken: string,
  name: string,
  parentId?: string,
  mimeType?: string
): Promise<DriveFileItem | null> {
  const cacheKey = `${parentId ?? 'root'}/${name}`;
  const cached = cachedFilesByParent.get(cacheKey);
  if (cached) return cached;

  const clauses = [
    `name = '${escapeQueryValue(name)}'`,
    'trashed = false',
    parentId ? `'${parentId}' in parents` : `'root' in parents`,
  ];
  if (mimeType) clauses.push(`mimeType = '${mimeType}'`);

  const q = encodeURIComponent(clauses.join(' and '));
  const res = await driveFetch(
    accessToken,
    `${DRIVE_API}/files?q=${q}&fields=files(id,name,mimeType,modifiedTime)&spaces=drive&pageSize=1`
  );
  const data = (await res.json()) as { files?: DriveFileItem[] };
  const match = data.files && data.files.length > 0 ? data.files[0] : null;
  if (match) cachedFilesByParent.set(cacheKey, match);
  return match;
}

async function ensureFolder(
  accessToken: string,
  name: string,
  parentId?: string
): Promise<string> {
  const cacheKey = `${parentId ?? 'root'}/${name}`;
  const cachedId = cachedFolderIds.get(cacheKey);
  if (cachedId) return cachedId;

  const existing = await findItemByName(
    accessToken,
    name,
    parentId,
    'application/vnd.google-apps.folder'
  );
  if (existing) {
    cachedFolderIds.set(cacheKey, existing.id);
    return existing.id;
  }

  const res = await driveFetch(accessToken, `${DRIVE_API}/files?fields=id`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      name,
      mimeType: 'application/vnd.google-apps.folder',
      ...(parentId ? { parents: [parentId] } : {}),
    }),
  });
  const created = (await res.json()) as { id: string };
  cachedFolderIds.set(cacheKey, created.id);
  cachedFilesByParent.set(cacheKey, {
    id: created.id,
    name,
    mimeType: 'application/vnd.google-apps.folder',
  });
  return created.id;
}

async function listFolderChildren(
  accessToken: string,
  parentId: string,
  mimeFilter?: string
): Promise<DriveFileItem[]> {
  const clauses = [`'${parentId}' in parents`, 'trashed = false'];
  if (mimeFilter) clauses.push(mimeFilter);
  const q = encodeURIComponent(clauses.join(' and '));
  const items: DriveFileItem[] = [];
  let pageToken = '';

  do {
    const res = await driveFetch(
      accessToken,
      `${DRIVE_API}/files?q=${q}&fields=nextPageToken,files(id,name,mimeType,modifiedTime)&pageSize=200${pageToken ? `&pageToken=${pageToken}` : ''}`
    );
    const data = (await res.json()) as {
      nextPageToken?: string;
      files?: DriveFileItem[];
    };
    if (data.files) items.push(...data.files);
    pageToken = data.nextPageToken || '';
  } while (pageToken);

  return items;
}

async function deleteDriveFileById(
  accessToken: string,
  fileId: string
): Promise<void> {
  await driveFetch(accessToken, `${DRIVE_API}/files/${fileId}`, {
    method: 'DELETE',
  });
}

async function upsertMultipartFile(
  accessToken: string,
  opts: {
    name: string;
    parentId: string;
    mimeType: string;
    body: Blob | string;
    knownFileId?: string;
  }
): Promise<DriveFileItem> {
  const cacheKey = `${opts.parentId}/${opts.name}`;
  const existingId =
    opts.knownFileId ??
    (await findItemByName(accessToken, opts.name, opts.parentId))?.id;

  const upload = async (patchId?: string): Promise<DriveFileItem> => {
    const boundary = `candlebook_${Math.random().toString(36).slice(2)}`;
    const metadata = patchId
      ? { name: opts.name, mimeType: opts.mimeType }
      : { name: opts.name, mimeType: opts.mimeType, parents: [opts.parentId] };

    const contentBlob =
      typeof opts.body === 'string'
        ? new Blob([opts.body], { type: opts.mimeType })
        : opts.body;

    const payload = new Blob([
      `--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n`,
      JSON.stringify(metadata),
      `\r\n--${boundary}\r\nContent-Type: ${opts.mimeType}\r\n\r\n`,
      contentBlob,
      `\r\n--${boundary}--`,
    ]);

    const url = patchId
      ? `${DRIVE_UPLOAD_API}/files/${patchId}?uploadType=multipart&fields=id,name,mimeType,modifiedTime`
      : `${DRIVE_UPLOAD_API}/files?uploadType=multipart&fields=id,name,mimeType,modifiedTime`;

    const res = await driveFetch(accessToken, url, {
      method: patchId ? 'PATCH' : 'POST',
      headers: {
        'Content-Type': `multipart/related; boundary=${boundary}`,
      },
      body: payload,
    });
    const saved = (await res.json()) as DriveFileItem;
    cachedFilesByParent.set(cacheKey, saved);
    return saved;
  };

  try {
    return await upload(existingId);
  } catch (err) {
    if (
      existingId &&
      err instanceof Error &&
      err.message.includes('Google Drive API error (404)')
    ) {
      cachedFilesByParent.delete(cacheKey);
      return upload(undefined);
    }
    throw err;
  }
}

async function blobToDataUrl(blob: Blob): Promise<string> {
  return new Promise((resolve) => {
    const reader = new FileReader();
    reader.onloadend = () => resolve(String(reader.result || ''));
    reader.onerror = () => resolve('');
    reader.readAsDataURL(blob);
  });
}

// ---------------------------------------------------------------------------
// Cloud Settings Sync on Google Drive (`candlebook-settings.v1.json`)
// ---------------------------------------------------------------------------

export async function syncPreferencesWithGoogleDrive(
  token: DriveAuthToken,
  localPrefs: AppPreferencesState
): Promise<AppPreferencesState> {
  if (!token.hasDriveScope) return localPrefs;
  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const settingsFile = await findItemByName(
    token.accessToken,
    SETTINGS_FILENAME,
    rootId
  );

  let nextPrefs = localPrefs;
  if (settingsFile) {
    const res = await driveFetch(
      token.accessToken,
      `${DRIVE_API}/files/${settingsFile.id}?alt=media`
    );
    const data = (await res.json()) as { settings?: Record<string, unknown> };
    if (data.settings) {
      nextPrefs = localStore.mergePreferencesFromRemote(
        localPrefs,
        data.settings
      );
      await localStore.savePreferences(nextPrefs);
    }
  }

  await upsertPreferencesToDrive(token, nextPrefs);
  return nextPrefs;
}

export async function upsertPreferencesToDrive(
  token: DriveAuthToken,
  prefs: AppPreferencesState
): Promise<void> {
  if (!token.hasDriveScope) return;
  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  await upsertMultipartFile(token.accessToken, {
    name: SETTINGS_FILENAME,
    parentId: rootId,
    mimeType: 'application/json',
    body: JSON.stringify(
      {
        schemaVersion: 1,
        settings: localStore.serializePreferencesForSync(prefs),
      },
      null,
      2
    ),
  });
}

// ---------------------------------------------------------------------------
// Read All Cloud Entries / Manifest from Google Drive
// ---------------------------------------------------------------------------

export interface ParsedDriveEntryRecord {
  entry: JournalEntry;
  tags: JournalTag[];
  images: JournalImageRecord[];
}

function detectImageFormatFromBlob(blob: Blob): {
  mimeType: string;
  extension: string;
} {
  const t = blob.type.toLowerCase();
  if (t.includes('webp')) return { mimeType: 'image/webp', extension: 'webp' };
  if (t.includes('jpeg') || t.includes('jpg')) {
    return { mimeType: 'image/jpeg', extension: 'jpg' };
  }
  return { mimeType: 'image/png', extension: 'png' };
}

function extensionFromStoragePath(storagePath?: string | null): string {
  if (!storagePath) return 'webp';
  const lower = storagePath.toLowerCase();
  if (lower.endsWith('.webp')) return 'webp';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'jpg';
  if (lower.endsWith('.png')) return 'png';
  return 'webp';
}

export function resolveDriveImageFileId(
  imageFilesByName: Map<string, string>,
  imageId: string
): string | undefined {
  const exact =
    imageFilesByName.get(`${imageId}.webp`) ??
    imageFilesByName.get(`${imageId}.png`) ??
    imageFilesByName.get(`${imageId}.jpg`) ??
    imageFilesByName.get(`${imageId}.jpeg`);
  if (exact) return exact;
  const prefix = `${imageId}.`;
  for (const [name, id] of imageFilesByName.entries()) {
    if (name.startsWith(prefix)) return id;
  }
  return undefined;
}

function parseRemoteEntryPayload(
  raw: Record<string, unknown>,
  targetUserId: string
): ParsedDriveEntryRecord | null {
  const entryObj = (raw.entry ?? null) as Record<string, unknown> | null;
  if (!entryObj) return null;

  const entryDateKey = String(
    entryObj.entryDateKey ?? raw.dateKey ?? ''
  ).trim();
  if (entryDateKey.length !== 10) return null;

  const now = new Date().toISOString();
  const entryId = String(entryObj.id || `${targetUserId}:${entryDateKey}`);

  let contentJson = '';
  if (typeof entryObj.contentJson === 'string' && entryObj.contentJson.trim()) {
    contentJson = entryObj.contentJson;
  } else if (entryObj.contentDocument != null) {
    contentJson = JSON.stringify(entryObj.contentDocument);
  } else {
    contentJson = JSON.stringify([
      { insert: `${String(entryObj.plainText ?? '')}\n` },
    ]);
  }

  const rawTags = Array.isArray(raw.tags) ? raw.tags : [];
  const parsedTags: JournalTag[] = [];
  const tagIdsFromTop: string[] = [];
  for (const rt of rawTags) {
    if (rt && typeof rt === 'object') {
      const t = rt as Record<string, unknown>;
      const tName = String(t.name ?? '').trim();
      if (!tName) continue;
      const tid = String(t.id ?? tName.toLowerCase());
      tagIdsFromTop.push(tid);
      parsedTags.push({
        id: tid,
        userId: targetUserId,
        name: tName,
        color: String(t.colorHex ?? t.color ?? '#704628'),
        createdAt: now,
        updatedAt: now,
        syncStatus: 'synced',
      });
    }
  }

  const existingTagIds = Array.isArray(entryObj.tagIds)
    ? entryObj.tagIds.map((x) => String(x))
    : [];
  const mergedTagIds = Array.from(
    new Set([...existingTagIds, ...tagIdsFromTop])
  );

  const rawImages = Array.isArray(raw.images) ? raw.images : [];
  const parsedImages: JournalImageRecord[] = [];
  for (const ri of rawImages) {
    if (ri && typeof ri === 'object') {
      const im = ri as Record<string, unknown>;
      const imgId = String(im.id ?? '').trim();
      if (!imgId) continue;
      parsedImages.push({
        id: imgId,
        userId: targetUserId,
        entryId,
        storagePath: `${targetUserId}/${entryId}/${imgId}.png`,
        originalFilename:
          typeof im.originalFilename === 'string'
            ? im.originalFilename
            : 'chart_crop.png',
        width: typeof im.width === 'number' ? im.width : null,
        height: typeof im.height === 'number' ? im.height : null,
        displayWidth:
          typeof im.displayWidth === 'number' ? im.displayWidth : 420,
        createdAt: String(entryObj.createdAt ?? now),
        deletedAt: null,
        syncStatus: 'synced',
      });
    }
  }

  // Fallback: discover any canvasImages OR inline document images referenced inside contentJson
  const seenImgIds = new Set(parsedImages.map((im) => im.id));
  const decodedDoc = decodeNotebookDocument(contentJson);
  for (const ci of decodedDoc.canvasImages) {
    if (!seenImgIds.has(ci.imageId)) {
      seenImgIds.add(ci.imageId);
      parsedImages.push({
        id: ci.imageId,
        userId: targetUserId,
        entryId,
        storagePath: `${targetUserId}/${entryId}/${ci.imageId}.png`,
        originalFilename: 'chart_crop.png',
        width: Math.round(ci.width),
        height: Math.round(ci.height),
        displayWidth: ci.width,
        createdAt: String(entryObj.createdAt ?? now),
        deletedAt: null,
        syncStatus: 'synced',
      });
    }
  }
  for (const ii of extractInlineImagesFromOps(decodedDoc.ops)) {
    if (!seenImgIds.has(ii.imageId)) {
      seenImgIds.add(ii.imageId);
      parsedImages.push({
        id: ii.imageId,
        userId: targetUserId,
        entryId,
        storagePath: `${targetUserId}/${entryId}/${ii.imageId}.${ii.extension}`,
        originalFilename: `inline_chart.${ii.extension}`,
        width: null,
        height: null,
        displayWidth: 420,
        createdAt: String(entryObj.createdAt ?? now),
        deletedAt: null,
        syncStatus: 'synced',
      });
    }
  }

  const updatedAt = String(entryObj.updatedAt ?? now);
  return {
    entry: {
      id: entryId,
      userId: targetUserId,
      entryDateKey,
      title: String(entryObj.title ?? ''),
      contentJson,
      plainText: String(entryObj.plainText ?? ''),
      mood: typeof entryObj.mood === 'string' ? entryObj.mood : null,
      showMarginLine: entryObj.showMarginLine !== false,
      tagIds: mergedTagIds,
      createdAt: String(entryObj.createdAt ?? updatedAt),
      updatedAt,
      baseUpdatedAt: updatedAt,
      syncStatus: 'synced',
      conflictPayloadJson: null,
      deletedAt: null,
    },
    tags: parsedTags,
    images: parsedImages,
  };
}

export interface RemoteDateImageRef {
  fileId: string;
  name: string;
  imageId: string;
}

export async function fetchAllFromGoogleDrive(
  token: DriveAuthToken,
  targetUserId: string,
  opts?: {
    knownIndex?: DriveIndexV2Payload;
    isLocalEntrySynced?: (dateKey: string) => boolean;
    hasLocalImage?: (imageId: string) => boolean;
  }
): Promise<{
  entries: JournalEntry[];
  entryTags: JournalTag[];
  entryImages: JournalImageRecord[];
  manifest: DriveManifestPayload | null;
  indexV2: DriveIndexV2Payload | null;
  imageFilesByName: Map<string, string>;
  dateImageFilesByDateKey: Map<string, RemoteDateImageRef[]>;
  entryFileIdsByDateKey: Map<string, string>;
  legacyDatesNeedingMigration: Set<string>;
  skippedUnchangedDates: Set<string>;
}> {
  const rootFolder = await findItemByName(
    token.accessToken,
    ROOT_FOLDER_NAME,
    undefined,
    'application/vnd.google-apps.folder'
  );
  if (!rootFolder) {
    return {
      entries: [],
      entryTags: [],
      entryImages: [],
      manifest: null,
      indexV2: null,
      imageFilesByName: new Map(),
      dateImageFilesByDateKey: new Map(),
      entryFileIdsByDateKey: new Map(),
      legacyDatesNeedingMigration: new Set(),
      skippedUnchangedDates: new Set(),
    };
  }
  cachedFolderIds.set(`root/${ROOT_FOLDER_NAME}`, rootFolder.id);

  const topChildren = await listFolderChildren(token.accessToken, rootFolder.id);
  let manifestFile: DriveFileItem | undefined;
  let indexFile: DriveFileItem | undefined;
  let entriesFolder: DriveFileItem | undefined;
  let legacyImagesFolder: DriveFileItem | undefined;
  const legacyYearFolders: DriveFileItem[] = [];

  for (const ch of topChildren) {
    cachedFilesByParent.set(`${rootFolder.id}/${ch.name}`, ch);
    if (ch.mimeType === 'application/vnd.google-apps.folder') {
      cachedFolderIds.set(`${rootFolder.id}/${ch.name}`, ch.id);
      if (ch.name === ENTRIES_FOLDER_NAME) entriesFolder = ch;
      else if (ch.name === IMAGES_FOLDER_NAME) legacyImagesFolder = ch;
      else if (/^\d{4}$/.test(ch.name)) legacyYearFolders.push(ch);
    } else if (ch.name === INDEX_V2_FILENAME) {
      indexFile = ch;
    } else if (ch.name === MANIFEST_FILENAME) {
      manifestFile = ch;
    }
  }

  const [indexV2, manifest] = await Promise.all([
    indexFile
      ? driveFetch(
          token.accessToken,
          `${DRIVE_API}/files/${indexFile.id}?alt=media`
        )
          .then((r) => r.json() as Promise<DriveIndexV2Payload>)
          .catch(() => null)
      : Promise.resolve<DriveIndexV2Payload | null>(null),
    manifestFile
      ? driveFetch(
          token.accessToken,
          `${DRIVE_API}/files/${manifestFile.id}?alt=media`
        )
          .then((r) => r.json() as Promise<DriveManifestPayload>)
          .catch(() => null)
      : Promise.resolve<DriveManifestPayload | null>(null),
  ]);

  const deletedImageIds = new Set<string>([
    ...(manifest?.deletedImageIds ?? []),
    ...(indexV2?.deletedImageIds ?? []),
  ]);

  const imageFilesByName = new Map<string, string>();
  const dateImageFilesByDateKey = new Map<string, RemoteDateImageRef[]>();
  const addDateImage = (dateKey: string, f: DriveFileItem) => {
    const m = f.name.match(/^(.+)\.(webp|png|jpe?g)$/i);
    if (!m) return;
    const imageId = m[1];
    const list = dateImageFilesByDateKey.get(dateKey) ?? [];
    if (!list.some((x) => x.imageId === imageId)) {
      list.push({ fileId: f.id, name: f.name, imageId });
      dateImageFilesByDateKey.set(dateKey, list);
    }
  };

  if (legacyImagesFolder) {
    const files = await listFolderChildren(
      token.accessToken,
      legacyImagesFolder.id
    );
    for (const f of files) {
      imageFilesByName.set(f.name, f.id);
    }
  }

  const entriesByDate = new Map<string, ParsedDriveEntryRecord>();
  const entryFileIdsByDateKey = new Map<string, string>();
  const v2DatesPresent = new Set<string>();
  const legacyDatesNeedingMigration = new Set<string>();
  const skippedUnchangedDates = new Set<string>();

  const effectiveIndex: Record<string, DriveIndexDateEntry> = {
    ...(opts?.knownIndex?.entries ?? {}),
    ...(indexV2?.entries ?? {}),
  };

  // 1. Fast V2 scan: Candlebook/entries/YYYY-MM-DD/entry.txt + images/*.webp
  if (entriesFolder) {
    const entriesParentId = entriesFolder.id;
    const dateFolders = await listFolderChildren(
      token.accessToken,
      entriesParentId,
      `mimeType = 'application/vnd.google-apps.folder'`
    );
    const validDateFolders = dateFolders.filter((d) =>
      /^\d{4}-\d{2}-\d{2}$/.test(d.name)
    );
    for (const df of validDateFolders) {
      cachedFolderIds.set(`${entriesParentId}/${df.name}`, df.id);
    }

    await runBounded(validDateFolders, 5, async (df) => {
      const dateKey = df.name;
      const children = await listFolderChildren(token.accessToken, df.id);
      let txtFile: DriveFileItem | undefined;
      let imgsDir: DriveFileItem | undefined;

      for (const dc of children) {
        cachedFilesByParent.set(`${df.id}/${dc.name}`, dc);
        if (
          dc.mimeType === 'application/vnd.google-apps.folder' &&
          dc.name === IMAGES_FOLDER_NAME
        ) {
          imgsDir = dc;
          cachedFolderIds.set(`${df.id}/${IMAGES_FOLDER_NAME}`, dc.id);
        } else if (dc.name === ENTRY_TXT_FILENAME) {
          txtFile = dc;
        } else if (/\.(webp|png|jpe?g)$/i.test(dc.name)) {
          imageFilesByName.set(dc.name, dc.id);
          addDateImage(dateKey, dc);
        }
      }

      if (imgsDir) {
        const imgs = await listFolderChildren(token.accessToken, imgsDir.id);
        for (const f of imgs) {
          cachedFilesByParent.set(`${imgsDir.id}/${f.name}`, f);
          imageFilesByName.set(f.name, f.id);
          addDateImage(dateKey, f);
          if (!/\.webp$/i.test(f.name)) {
            legacyDatesNeedingMigration.add(dateKey);
          }
        }
      }

      if (txtFile) {
        v2DatesPresent.add(dateKey);
        entryFileIdsByDateKey.set(dateKey, txtFile.id);
        const cachedIdx = opts?.knownIndex?.entries?.[dateKey];
        const dateImgs = dateImageFilesByDateKey.get(dateKey) ?? [];
        const hasMissingLocalImg =
          opts?.hasLocalImage != null &&
          dateImgs.some(
            (rf) =>
              !deletedImageIds.has(rf.imageId) &&
              !opts.hasLocalImage!(rf.imageId)
          );

        if (
          cachedIdx?.modifiedTime &&
          txtFile.modifiedTime &&
          cachedIdx.modifiedTime === txtFile.modifiedTime &&
          opts?.isLocalEntrySynced?.(dateKey) &&
          !hasMissingLocalImg
        ) {
          skippedUnchangedDates.add(dateKey);
          return;
        }

        const txtRes = await driveFetch(
          token.accessToken,
          `${DRIVE_API}/files/${txtFile.id}?alt=media`
        );
        const rawTxt = await txtRes.text();
        const parsedTxt = parseDriveTxtEntry(rawTxt, {
          fallbackDateKey: dateKey,
          fallbackModifiedUtc: txtFile.modifiedTime,
        });
        if (parsedTxt) {
          const entryId = parsedTxt.entryId;
          const healed = healToInFlowDocument(parsedTxt.contentJson);
          const idxEntry = effectiveIndex[dateKey] ?? {};
          idxEntry.txtFileId = txtFile.id;
          idxEntry.modifiedTime = txtFile.modifiedTime;
          idxEntry.contentHash = parsedTxt.contentHash;
          effectiveIndex[dateKey] = idxEntry;

          entriesByDate.set(dateKey, {
            entry: {
              id: entryId,
              userId: targetUserId,
              entryDateKey: parsedTxt.entryDateKey,
              title: parsedTxt.title,
              contentJson: healed.contentJson,
              plainText: parsedTxt.plainText || healed.plainText,
              mood: parsedTxt.mood,
              showMarginLine: parsedTxt.showMarginLine,
              tagIds: parsedTxt.tagIds,
              createdAt: parsedTxt.createdAtUtc,
              updatedAt: parsedTxt.updatedAtUtc,
              baseUpdatedAt: parsedTxt.updatedAtUtc,
              syncStatus: 'synced',
              conflictPayloadJson: null,
              deletedAt: null,
            },
            tags: [],
            images: parsedTxt.images.map((im) => ({
              id: im.id,
              userId: targetUserId,
              entryId,
              storagePath: `${targetUserId}/${entryId}/${im.id}.webp`,
              originalFilename: `${im.id}.webp`,
              width: null,
              height: null,
              displayWidth: im.width,
              createdAt: parsedTxt.createdAtUtc,
              deletedAt: null,
              syncStatus: 'synced',
            })),
          });
        }
      }
    });
  }

  // 2. Non-destructive legacy reader: Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>/
  if (legacyYearFolders.length > 0) {
    const monthFolders: DriveFileItem[] = [];
    await runBounded(legacyYearFolders, 4, async (yf) => {
      const months = await listFolderChildren(
        token.accessToken,
        yf.id,
        `mimeType = 'application/vnd.google-apps.folder'`
      );
      monthFolders.push(...months);
    });

    await runBounded(monthFolders, 5, async (mf) => {
      const monthChildren = await listFolderChildren(token.accessToken, mf.id);
      for (const item of monthChildren) {
        if (item.mimeType === 'application/vnd.google-apps.folder') {
          if (item.name === IMAGES_FOLDER_NAME) {
            const imgs = await listFolderChildren(token.accessToken, item.id);
            for (const f of imgs) {
              if (!imageFilesByName.has(f.name)) {
                imageFilesByName.set(f.name, f.id);
              }
            }
            continue;
          }
          if (/^\d{4}-\d{2}-\d{2}$/.test(item.name)) {
            const dateKey = item.name;
            if (
              v2DatesPresent.has(dateKey) &&
              effectiveIndex[dateKey]?.migratedFromLegacy
            ) {
              continue;
            }
            const dateChildren = await listFolderChildren(
              token.accessToken,
              item.id
            );
            for (const dc of dateChildren) {
              if (
                dc.mimeType === 'application/vnd.google-apps.folder' &&
                dc.name === IMAGES_FOLDER_NAME
              ) {
                const imgs = await listFolderChildren(token.accessToken, dc.id);
                for (const f of imgs) {
                  if (!imageFilesByName.has(f.name)) {
                    imageFilesByName.set(f.name, f.id);
                  }
                  addDateImage(dateKey, f);
                }
              } else if (/\.(webp|png|jpe?g)$/i.test(dc.name)) {
                if (!imageFilesByName.has(dc.name)) {
                  imageFilesByName.set(dc.name, dc.id);
                }
                addDateImage(dateKey, dc);
              } else if (dc.name.endsWith('.candlebook.v1.json')) {
                const entryRes = await driveFetch(
                  token.accessToken,
                  `${DRIVE_API}/files/${dc.id}?alt=media`
                );
                const parsed = parseRemoteEntryPayload(
                  (await entryRes.json()) as Record<string, unknown>,
                  targetUserId
                );
                if (parsed) {
                  const existing = entriesByDate.get(parsed.entry.entryDateKey);
                  const existingEmpty = existing
                    ? !existing.entry.plainText.trim() && !existing.entry.title.trim()
                    : true;
                  const parsedEmpty =
                    !parsed.entry.plainText.trim() && !parsed.entry.title.trim();
                  const shouldUseParsed =
                    !existing ||
                    (existingEmpty && !parsedEmpty) ||
                    (!(parsedEmpty && !existingEmpty) &&
                      parsed.entry.updatedAt > existing.entry.updatedAt);
                  if (shouldUseParsed) {
                    const mergedImages = existing
                      ? Array.from(
                          new Map(
                            [...existing.images, ...parsed.images].map((im) => [im.id, im])
                          ).values()
                        )
                      : parsed.images;
                    entriesByDate.set(parsed.entry.entryDateKey, {
                      ...parsed,
                      images: mergedImages,
                    });
                    entryFileIdsByDateKey.set(parsed.entry.entryDateKey, dc.id);
                  }
                  if (!v2DatesPresent.has(parsed.entry.entryDateKey)) {
                    legacyDatesNeedingMigration.add(parsed.entry.entryDateKey);
                  }
                }
              }
            }
          }
        } else if (item.name.endsWith('.candlebook.v1.json')) {
          const guess = item.name.slice(0, 10);
          if (
            v2DatesPresent.has(guess) &&
            effectiveIndex[guess]?.migratedFromLegacy
          ) {
            continue;
          }
          const entryRes = await driveFetch(
            token.accessToken,
            `${DRIVE_API}/files/${item.id}?alt=media`
          );
          const parsed = parseRemoteEntryPayload(
            (await entryRes.json()) as Record<string, unknown>,
            targetUserId
          );
          if (parsed) {
            const existing = entriesByDate.get(parsed.entry.entryDateKey);
            const existingEmpty = existing
              ? !existing.entry.plainText.trim() && !existing.entry.title.trim()
              : true;
            const parsedEmpty =
              !parsed.entry.plainText.trim() && !parsed.entry.title.trim();
            const shouldUseParsed =
              !existing ||
              (existingEmpty && !parsedEmpty) ||
              (!(parsedEmpty && !existingEmpty) &&
                parsed.entry.updatedAt > existing.entry.updatedAt);
            if (shouldUseParsed) {
              const mergedImages = existing
                ? Array.from(
                    new Map(
                      [...existing.images, ...parsed.images].map((im) => [im.id, im])
                    ).values()
                  )
                : parsed.images;
              entriesByDate.set(parsed.entry.entryDateKey, {
                ...parsed,
                images: mergedImages,
              });
              entryFileIdsByDateKey.set(parsed.entry.entryDateKey, item.id);
            }
            if (!v2DatesPresent.has(parsed.entry.entryDateKey)) {
              legacyDatesNeedingMigration.add(parsed.entry.entryDateKey);
            }
          }
        }
      }
    });
  }

  const entries: JournalEntry[] = [];
  const entryTags: JournalTag[] = [];
  const entryImages: JournalImageRecord[] = [];
  for (const rec of entriesByDate.values()) {
    entries.push(rec.entry);
    entryTags.push(...rec.tags);
    entryImages.push(...rec.images);
  }

  return {
    entries,
    entryTags,
    entryImages,
    manifest,
    indexV2,
    imageFilesByName,
    dateImageFilesByDateKey,
    entryFileIdsByDateKey,
    legacyDatesNeedingMigration,
    skippedUnchangedDates,
  };
}

export async function findAndDownloadImageBlobById(
  token: DriveAuthToken,
  imageId: string
): Promise<Blob | null> {
  const escaped = escapeQueryValue(`${imageId}.`);
  const q = encodeURIComponent(
    `name contains '${escaped}' and trashed = false`
  );
  const res = await driveFetch(
    token.accessToken,
    `${DRIVE_API}/files?q=${q}&fields=files(id,name,mimeType)&spaces=drive&pageSize=5`
  );
  const data = (await res.json()) as { files?: DriveFileItem[] };
  const match = data.files?.find(
    (f) =>
      f.name.startsWith(`${imageId}.`) &&
      /\.(webp|png|jpe?g)$/i.test(f.name)
  );
  if (!match) return null;
  return downloadDriveImageBlob(token, match.id);
}

export async function downloadDriveImageBlob(
  token: DriveAuthToken,
  fileId: string
): Promise<Blob | null> {
  const res = await driveFetch(
    token.accessToken,
    `${DRIVE_API}/files/${fileId}?alt=media`
  );
  const blob = await res.blob();
  return blob.size > 0 ? blob : null;
}

export async function downloadDriveImageDataUrl(
  token: DriveAuthToken,
  fileId: string
): Promise<string | null> {
  const blob = await downloadDriveImageBlob(token, fileId);
  if (!blob) return null;
  const dataUrl = await blobToDataUrl(blob);
  return dataUrl || null;
}

async function ensureDateFolderId(
  accessToken: string,
  dateKey: string
): Promise<string> {
  const rootId = await ensureFolder(accessToken, ROOT_FOLDER_NAME);
  const entriesId = await ensureFolder(accessToken, ENTRIES_FOLDER_NAME, rootId);
  return ensureFolder(accessToken, dateKey, entriesId);
}

export async function pushEntryToDrive(
  token: DriveAuthToken,
  entry: JournalEntry,
  resolvedTags: JournalTag[] = [],
  entryImages: JournalImageRecord[] = [],
  knownFileId?: string
): Promise<{ fileId: string; modifiedTime?: string; contentHash: string }> {
  void resolvedTags;
  const dateFolderId = await ensureDateFolderId(
    token.accessToken,
    entry.entryDateKey
  );
  const healed = healToInFlowDocument(entry.contentJson);
  const healedEntry: JournalEntry = healed.changed
    ? {
        ...entry,
        contentJson: healed.contentJson,
        plainText: entry.plainText.trim() || healed.plainText,
      }
    : entry;

  const extraRefs = entryImages.map((im) => ({
    id: im.id,
    path: `images/${im.id}.webp`,
    preset:
      (im.displayWidth ?? 360) <= 270
        ? ('S' as const)
        : (im.displayWidth ?? 360) <= 460
          ? ('M' as const)
          : ('L' as const),
    width: im.displayWidth ?? 360,
  }));

  const txtBody = serializeEntryToDriveTxt(healedEntry, extraRefs);
  const uploaded = await upsertMultipartFile(token.accessToken, {
    name: ENTRY_TXT_FILENAME,
    parentId: dateFolderId,
    mimeType: 'text/plain; charset=utf-8',
    body: txtBody,
    knownFileId,
  });

  const contentHash = computeContentHash({
    entryDateKey: healedEntry.entryDateKey,
    title: healedEntry.title,
    contentJson: healedEntry.contentJson,
    plainText: healedEntry.plainText,
    mood: healedEntry.mood,
    showMarginLine: healedEntry.showMarginLine,
  });

  return {
    fileId: uploaded.id,
    modifiedTime: uploaded.modifiedTime,
    contentHash,
  };
}

export async function deleteDriveEntryFile(
  token: DriveAuthToken,
  dateKey: string,
  fileId?: string
): Promise<void> {
  if (fileId) {
    await deleteDriveFileById(token.accessToken, fileId);
    return;
  }
  const root = await findItemByName(
    token.accessToken,
    ROOT_FOLDER_NAME,
    undefined,
    'application/vnd.google-apps.folder'
  );
  if (!root) return;

  const entriesFolder = await findItemByName(
    token.accessToken,
    ENTRIES_FOLDER_NAME,
    root.id,
    'application/vnd.google-apps.folder'
  );
  if (entriesFolder) {
    const v2Date = await findItemByName(
      token.accessToken,
      dateKey,
      entriesFolder.id,
      'application/vnd.google-apps.folder'
    );
    if (v2Date) {
      const txtFile = await findItemByName(
        token.accessToken,
        ENTRY_TXT_FILENAME,
        v2Date.id
      );
      if (txtFile) await deleteDriveFileById(token.accessToken, txtFile.id);
    }
  }

  const yearFolder = await findItemByName(
    token.accessToken,
    dateKey.slice(0, 4),
    root.id,
    'application/vnd.google-apps.folder'
  );
  if (!yearFolder) return;
  const monthFolder = await findItemByName(
    token.accessToken,
    dateKey.slice(0, 7),
    yearFolder.id,
    'application/vnd.google-apps.folder'
  );
  if (!monthFolder) return;

  const dateFolder = await findItemByName(
    token.accessToken,
    dateKey,
    monthFolder.id,
    'application/vnd.google-apps.folder'
  );
  if (dateFolder) {
    const insideDate = await findItemByName(
      token.accessToken,
      `${dateKey}.candlebook.v1.json`,
      dateFolder.id
    );
    if (insideDate) await deleteDriveFileById(token.accessToken, insideDate.id);
  }
  const flatTarget = await findItemByName(
    token.accessToken,
    `${dateKey}.candlebook.v1.json`,
    monthFolder.id
  );
  if (flatTarget) await deleteDriveFileById(token.accessToken, flatTarget.id);
}

export async function pushImageToDrive(
  token: DriveAuthToken,
  imageId: string,
  blobOrDataUrl: Blob | string,
  dateKey?: string,
  knownFileId?: string
): Promise<{
  extension: string;
  mimeType: string;
  fileId: string;
  modifiedTime?: string;
  convertedBlob: Blob;
  width?: number;
  height?: number;
}> {
  const parentBaseId = dateKey
    ? await ensureDateFolderId(token.accessToken, dateKey)
    : await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const imagesFolderId = await ensureFolder(
    token.accessToken,
    IMAGES_FOLDER_NAME,
    parentBaseId
  );

  let uploadBlob: Blob;
  let extension = 'webp';
  let mimeType = 'image/webp';
  let width: number | undefined;
  let height: number | undefined;

  const rawBlob =
    typeof blobOrDataUrl === 'string'
      ? await (await fetch(blobOrDataUrl)).blob()
      : blobOrDataUrl;
  const rawBytes = new Uint8Array(await rawBlob.arrayBuffer());

  if (isWebpBytes(rawBytes) && rawBytes.length <= 280 * 1024) {
    uploadBlob = rawBlob;
  } else {
    try {
      const converted = await convertImageToWebp(rawBlob);
      uploadBlob = converted.blob;
      extension = converted.extension;
      mimeType = converted.mimeType;
      width = converted.width;
      height = converted.height;
    } catch {
      const fmt = detectImageFormatFromBlob(rawBlob);
      uploadBlob = rawBlob;
      extension = fmt.extension;
      mimeType = fmt.mimeType;
    }
  }

  const fileName = `${imageId}.${extension}`;
  const uploaded = await upsertMultipartFile(token.accessToken, {
    name: fileName,
    parentId: imagesFolderId,
    mimeType,
    body: uploadBlob,
    knownFileId,
  });

  return {
    extension,
    mimeType,
    fileId: uploaded.id,
    modifiedTime: uploaded.modifiedTime,
    convertedBlob: uploadBlob,
    width,
    height,
  };
}

export async function pushIndexV2ToDrive(
  token: DriveAuthToken,
  index: DriveIndexV2Payload
): Promise<string> {
  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const saved = await upsertMultipartFile(token.accessToken, {
    name: INDEX_V2_FILENAME,
    parentId: rootId,
    mimeType: 'application/json',
    body: JSON.stringify(index),
  });
  return saved.id;
}

export async function pushManifestToDrive(
  token: DriveAuthToken,
  opts: {
    entriesCount: number;
    tags: JournalTag[];
    images: JournalImageRecord[];
    deletedEntryIds: string[];
    deletedTagIds: string[];
    deletedImageIds: string[];
  }
): Promise<string> {
  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const manifest: DriveManifestPayload = {
    schemaVersion: 1,
    app: 'Candlebook',
    backedUpAt: new Date().toISOString(),
    entriesCount: opts.entriesCount,
    tagsCount: opts.tags.length,
    imagesCount: opts.images.length,
    tags: opts.tags.map((t) => ({ ...t, syncStatus: 'synced' })),
    images: opts.images.map((im) => ({ ...im, syncStatus: 'synced' })),
    deletedEntryIds: opts.deletedEntryIds,
    deletedTagIds: opts.deletedTagIds,
    deletedImageIds: opts.deletedImageIds,
  };
  const saved = await upsertMultipartFile(token.accessToken, {
    name: MANIFEST_FILENAME,
    parentId: rootId,
    mimeType: 'application/json',
    body: JSON.stringify(manifest, null, 2),
  });
  return saved.id;
}

// ---------------------------------------------------------------------------
// Full Snapshot Backup & Restore Operations
// ---------------------------------------------------------------------------

export async function backupAllToGoogleDrive(
  userId: string
): Promise<DriveBackupSummary> {
  const token = await authorizeGoogleDrive(true);
  const entries = await localStore.getAllEntries(userId);
  const tags = await localStore.getAllTags(userId);
  const images = await localStore.getAllImages(userId);
  const tagById = new Map(tags.map((t) => [t.id, t]));
  const localIndex = loadLocalDriveIndex(userId);

  let imagesBackedUp = 0;

  await runBounded(entries, 4, async (entry) => {
    const entryImages = images.filter((im) => im.entryId === entry.id);
    const syncedImgs: JournalImageRecord[] = [];
    const idxEntry = localIndex.entries[entry.entryDateKey] ?? { images: {} };
    if (!idxEntry.images) idxEntry.images = {};

    await runBounded(entryImages, 3, async (img) => {
      const blob = await localStore.getImageBlob(img.id);
      if (!blob) {
        syncedImgs.push(img);
        return;
      }
      const existingRemoteImg = idxEntry.images?.[img.id];
      const pushedImg = await pushImageToDrive(
        token,
        img.id,
        blob,
        entry.entryDateKey,
        existingRemoteImg?.fileId
      );
      await localStore.saveImageBlob(img.id, pushedImg.convertedBlob);
      const nextImg: JournalImageRecord = {
        ...img,
        storagePath: `${userId}/${entry.id}/${img.id}.${pushedImg.extension}`,
        width: pushedImg.width ?? img.width,
        height: pushedImg.height ?? img.height,
        syncStatus: 'synced',
      };
      await localStore.upsertImageRecord(nextImg);
      idxEntry.images![img.id] = {
        id: img.id,
        fileId: pushedImg.fileId,
        name: `${img.id}.${pushedImg.extension}`,
        modifiedTime: pushedImg.modifiedTime,
      };
      syncedImgs.push(nextImg);
      imagesBackedUp += 1;
    });

    const healedDoc = healToInFlowDocument(entry.contentJson, {
      extraImages: syncedImgs,
    });
    const healedEntry: JournalEntry = {
      ...entry,
      contentJson: healedDoc.contentJson,
      plainText: entry.plainText.trim() || healedDoc.plainText,
      baseUpdatedAt: entry.updatedAt,
      syncStatus: 'synced',
      conflictPayloadJson: null,
    };
    await localStore.upsertEntry(healedEntry);

    const resolvedTags = healedEntry.tagIds
      .map((id) => tagById.get(id))
      .filter((t): t is JournalTag => Boolean(t));

    const pushed = await pushEntryToDrive(
      token,
      healedEntry,
      resolvedTags,
      syncedImgs,
      idxEntry.txtFileId
    );
    idxEntry.txtFileId = pushed.fileId;
    idxEntry.modifiedTime = pushed.modifiedTime;
    idxEntry.contentHash = pushed.contentHash;
    localIndex.entries[entry.entryDateKey] = idxEntry;
  });

  const completedAt = new Date().toISOString();
  localIndex.lastSyncAtUtc = completedAt;
  localIndex.lastSyncAtIst = toIstIsoString(completedAt);
  localIndex.tags = tags.map((t) => ({ ...t, syncStatus: 'synced' }));
  saveLocalDriveIndex(userId, localIndex);

  const [indexFileId, manifestId] = await Promise.all([
    pushIndexV2ToDrive(token, localIndex),
    pushManifestToDrive(token, {
      entriesCount: entries.length,
      tags,
      images,
      deletedEntryIds: localIndex.deletedEntryIds ?? [],
      deletedTagIds: localIndex.deletedTagIds ?? [],
      deletedImageIds: localIndex.deletedImageIds ?? [],
    }),
  ]);

  return {
    entriesBackedUp: entries.length,
    imagesBackedUp,
    manifestFileId: indexFileId || manifestId,
    completedAt,
  };
}

export async function restoreFromGoogleDrive(
  userId: string,
  conflictMode: DriveRestoreConflictMode
): Promise<DriveRestoreSummary> {
  const token = await authorizeGoogleDrive(true);
  const {
    entries: remoteEntries,
    entryTags,
    entryImages,
    manifest,
    indexV2,
    imageFilesByName,
    dateImageFilesByDateKey,
  } = await fetchAllFromGoogleDrive(token, userId);

  if (!manifest && !indexV2 && remoteEntries.length === 0) {
    throw new Error('No Candlebook backup folder found on Google Drive.');
  }

  let restoredTags = 0;
  let restoredImages = 0;
  let restoredEntries = 0;
  let skippedEntries = 0;
  let conflictsCreated = 0;

  const allTagsMap = new Map<string, JournalTag>();
  for (const t of manifest?.tags ?? []) allTagsMap.set(t.id, t);
  for (const t of indexV2?.tags ?? []) allTagsMap.set(t.id, t);
  for (const t of entryTags) allTagsMap.set(t.id, t);

  for (const t of allTagsMap.values()) {
    await localStore.upsertTag({ ...t, userId, syncStatus: 'synced' });
    restoredTags += 1;
  }

  const deletedImageIds = new Set([
    ...(manifest?.deletedImageIds ?? []),
    ...(indexV2?.deletedImageIds ?? []),
  ]);
  const allImagesMap = new Map<string, JournalImageRecord>();
  for (const im of manifest?.images ?? []) allImagesMap.set(im.id, im);
  for (const im of entryImages) allImagesMap.set(im.id, im);
  for (const [dateKey, refs] of dateImageFilesByDateKey.entries()) {
    for (const ref of refs) {
      if (deletedImageIds.has(ref.imageId) || allImagesMap.has(ref.imageId)) {
        continue;
      }
      allImagesMap.set(ref.imageId, {
        id: ref.imageId,
        userId,
        entryId: `${userId}:${dateKey}`,
        storagePath: `${userId}/${dateKey}/${ref.name}`,
        originalFilename: ref.name,
        width: null,
        height: null,
        displayWidth: 360,
        createdAt: `${dateKey}T00:00:00.000Z`,
        deletedAt: null,
        syncStatus: 'synced',
      });
    }
  }

  const imagesByDate = new Map<string, JournalImageRecord[]>();
  const remoteEntryById = new Map(remoteEntries.map((e) => [e.id, e]));
  await runBounded(
    Array.from(allImagesMap.values()).filter(
      (im) => !im.deletedAt && !deletedImageIds.has(im.id)
    ),
    4,
    async (imgMeta) => {
      const ownerRemote = remoteEntryById.get(imgMeta.entryId);
      const dateKey =
        ownerRemote?.entryDateKey ?? toIstDateKey(imgMeta.createdAt);
      const existingLocal = await localStore.getEntryByDateKey(userId, dateKey);
      const targetEntryId = existingLocal?.id ?? imgMeta.entryId;

      let ext = extensionFromStoragePath(imgMeta.storagePath);
      const existingBlob = await localStore.getImageBlob(imgMeta.id);
      if (existingBlob) {
        ext = detectImageFormatFromBlob(existingBlob).extension;
      } else {
        const driveId = resolveDriveImageFileId(imageFilesByName, imgMeta.id);
        if (driveId) {
          const downloaded = await downloadDriveImageBlob(token, driveId);
          if (downloaded) {
            ext = detectImageFormatFromBlob(downloaded).extension;
            await localStore.saveImageBlob(imgMeta.id, downloaded);
          }
        }
      }

      const savedImg: JournalImageRecord = {
        ...imgMeta,
        userId,
        entryId: targetEntryId,
        storagePath: `${userId}/${targetEntryId}/${imgMeta.id}.${ext}`,
        syncStatus: 'synced',
      };
      await localStore.upsertImageRecord(savedImg);
      const list = imagesByDate.get(dateKey) ?? [];
      list.push(savedImg);
      imagesByDate.set(dateKey, list);
      restoredImages += 1;
    }
  );

  for (const remoteEntry of remoteEntries) {
    const extraDateImgs = imagesByDate.get(remoteEntry.entryDateKey) ?? [];
    const healedRemote = healToInFlowDocument(remoteEntry.contentJson, {
      extraImages: extraDateImgs,
      deletedImageIds,
    });
    const cleanRemote: JournalEntry = {
      ...remoteEntry,
      contentJson: healedRemote.contentJson,
      plainText: remoteEntry.plainText.trim() || healedRemote.plainText,
    };

    const existing = await localStore.getEntryByDateKey(
      userId,
      cleanRemote.entryDateKey
    );

    if (!existing) {
      await localStore.upsertEntry(cleanRemote);
      restoredEntries += 1;
      continue;
    }

    const healedLocal = healToInFlowDocument(existing.contentJson, {
      extraImages: extraDateImgs,
      deletedImageIds,
    });
    const outcome = evaluateSyncMerge({
      entryDateKey: existing.entryDateKey,
      localTitle: existing.title,
      localContentJson: healedLocal.contentJson,
      localPlainText: existing.plainText.trim() || healedLocal.plainText,
      localMood: existing.mood,
      localMargin: existing.showMarginLine,
      localUpdatedAt: existing.updatedAt,
      localBaseUpdatedAt: existing.baseUpdatedAt,
      localHasPendingEdits:
        existing.syncStatus === 'pendingUpsert' ||
        existing.syncStatus === 'conflict',
      remoteTitle: cleanRemote.title,
      remoteContentJson: cleanRemote.contentJson,
      remotePlainText: cleanRemote.plainText,
      remoteMood: cleanRemote.mood,
      remoteMargin: cleanRemote.showMarginLine,
      remoteUpdatedAt: cleanRemote.updatedAt,
      flagDivergentWhenBothNonEmpty:
        conflictMode === 'preserveLocalMarkConflict' &&
        existing.syncStatus !== 'synced',
    });

    if (outcome === 'identical') {
      if (healedLocal.changed || existing.syncStatus === 'conflict') {
        await localStore.upsertEntry({
          ...existing,
          contentJson: healedLocal.contentJson,
          plainText: existing.plainText.trim() || healedLocal.plainText,
          syncStatus: 'synced',
          conflictPayloadJson: null,
        });
      }
      skippedEntries += 1;
    } else if (outcome === 'adoptRemote') {
      await localStore.upsertEntry({
        ...cleanRemote,
        id: existing.id,
        syncStatus: 'synced',
        conflictPayloadJson: null,
      });
      restoredEntries += 1;
    } else if (outcome === 'keepLocal' || conflictMode === 'skipExisting') {
      skippedEntries += 1;
    } else {
      const conflictPayload = JSON.stringify({
        title: cleanRemote.title,
        contentJson: cleanRemote.contentJson,
        plainText: cleanRemote.plainText,
        mood: cleanRemote.mood,
        showMarginLine: cleanRemote.showMarginLine,
        tagIds: cleanRemote.tagIds,
        updatedAt: cleanRemote.updatedAt,
      });
      await localStore.upsertEntry({
        ...existing,
        contentJson: healedLocal.contentJson,
        syncStatus: 'conflict',
        conflictPayloadJson: conflictPayload,
      });
      conflictsCreated += 1;
    }
  }

  return {
    restoredEntries,
    skippedEntries,
    conflictsCreated,
    restoredTags,
    restoredImages,
  };
}

// ---------------------------------------------------------------------------
// Self-contained JSON Archive Export / Import (.candlebook.archive.v1)
// ---------------------------------------------------------------------------

export async function exportLocalArchiveJson(userId: string): Promise<string> {
  const entries = await localStore.getAllEntries(userId);
  const tags = await localStore.getAllTags(userId);
  const images = await localStore.getAllImages(userId);

  const imageBlobs: Record<string, string> = {};
  for (const img of images) {
    const dataUrl = await localStore.getImageDataUrl(img.id);
    if (dataUrl) imageBlobs[img.id] = dataUrl;
  }

  return JSON.stringify(
    {
      format: 'candlebook.archive.v1',
      exportedAt: new Date().toISOString(),
      entries,
      tags,
      images,
      imageBlobs,
    },
    null,
    2
  );
}

export async function importLocalArchiveJson(
  userId: string,
  jsonText: string
): Promise<{
  entriesImported: number;
  tagsImported: number;
  imagesImported: number;
}> {
  const parsed = JSON.parse(jsonText) as {
    format?: string;
    entries?: JournalEntry[];
    tags?: JournalTag[];
    images?: JournalImageRecord[];
    imageBlobs?: Record<string, string>;
  };

  if (parsed.format !== 'candlebook.archive.v1') {
    throw new Error(
      'Unrecognized backup file format. Expected candlebook.archive.v1.'
    );
  }

  let tagsImported = 0;
  let imagesImported = 0;
  let entriesImported = 0;

  if (Array.isArray(parsed.tags)) {
    for (const tag of parsed.tags) {
      await localStore.upsertTag({
        ...tag,
        userId,
        syncStatus: 'pendingUpsert',
      });
      tagsImported += 1;
    }
  }

  if (Array.isArray(parsed.images)) {
    for (const img of parsed.images) {
      const blobUrl = parsed.imageBlobs?.[img.id];
      if (blobUrl) {
        await localStore.saveImageBytes(img.id, blobUrl);
      }
      await localStore.upsertImageRecord({
        ...img,
        userId,
        storagePath: `${userId}/${img.entryId}/${img.id}.png`,
        syncStatus: 'pendingUpsert',
      });
      imagesImported += 1;
    }
  }

  if (Array.isArray(parsed.entries)) {
    for (const entry of parsed.entries) {
      const existing = await localStore.getEntryByDateKey(
        userId,
        entry.entryDateKey
      );
      if (!existing) {
        await localStore.upsertEntry({
          ...entry,
          userId,
          plainText: entry.plainText || '',
          syncStatus: 'pendingUpsert',
        });
        entriesImported += 1;
      }
    }
  }

  return { entriesImported, tagsImported, imagesImported };
}
