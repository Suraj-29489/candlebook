import * as localStore from '@/lib/localStore';
import {
  decodeNotebookDocument,
  encodeNotebookDocument,
  extractInlineImagesFromOps,
} from '@/lib/notebookCodec';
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
const IMAGES_FOLDER_NAME = 'images';
const MANIFEST_FILENAME = 'candlebook-manifest.v1.json';
const SETTINGS_FILENAME = 'candlebook-settings.v1.json';
const SESSION_TOKEN_KEY = 'candlebook_gdrive_session_v1';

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

async function findItemByName(
  accessToken: string,
  name: string,
  parentId?: string,
  mimeType?: string
): Promise<DriveFileItem | null> {
  const clauses = [
    `name = '${escapeQueryValue(name)}'`,
    'trashed = false',
    parentId ? `'${parentId}' in parents` : `'root' in parents`,
  ];
  if (mimeType) clauses.push(`mimeType = '${mimeType}'`);

  const q = encodeURIComponent(clauses.join(' and '));
  const res = await driveFetch(
    accessToken,
    `${DRIVE_API}/files?q=${q}&fields=files(id,name,mimeType)&spaces=drive`
  );
  const data = (await res.json()) as { files?: DriveFileItem[] };
  return data.files && data.files.length > 0 ? data.files[0] : null;
}

async function ensureFolder(
  accessToken: string,
  name: string,
  parentId?: string
): Promise<string> {
  const existing = await findItemByName(
    accessToken,
    name,
    parentId,
    'application/vnd.google-apps.folder'
  );
  if (existing) return existing.id;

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
      `${DRIVE_API}/files?q=${q}&fields=nextPageToken,files(id,name,mimeType)&pageSize=200${pageToken ? `&pageToken=${pageToken}` : ''}`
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
  }
): Promise<string> {
  const existing = await findItemByName(accessToken, opts.name, opts.parentId);
  const boundary = `candlebook_${Math.random().toString(36).slice(2)}`;

  const metadata = existing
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

  const url = existing
    ? `${DRIVE_UPLOAD_API}/files/${existing.id}?uploadType=multipart&fields=id`
    : `${DRIVE_UPLOAD_API}/files?uploadType=multipart&fields=id`;

  const res = await driveFetch(accessToken, url, {
    method: existing ? 'PATCH' : 'POST',
    headers: {
      'Content-Type': `multipart/related; boundary=${boundary}`,
    },
    body: payload,
  });
  const created = (await res.json()) as { id: string };
  return created.id;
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

function encodeCanonicalEntryPayload(
  entry: JournalEntry,
  resolvedTags: JournalTag[],
  entryImages: JournalImageRecord[]
): string {
  let contentDocument: unknown;
  try {
    contentDocument = JSON.parse(entry.contentJson);
  } catch {
    contentDocument = [{ insert: `${entry.plainText}\n` }];
  }

  return JSON.stringify(
    {
      formatVersion: 1,
      schemaVersion: 1,
      app: 'candlebook',
      schema: 'candlebook.entry.v1',
      dateKey: entry.entryDateKey,
      backedUpAt: new Date().toISOString(),
      entry: {
        ...entry,
        contentDocument,
        syncStatus: 'synced',
        conflictPayloadJson: null,
      },
      tags: resolvedTags.map((t) => ({
        id: t.id,
        name: t.name,
        colorHex: t.color,
        color: t.color,
      })),
      images: entryImages.map((img) => {
        const ext = extensionFromStoragePath(img.storagePath);
        return {
          id: img.id,
          driveFileName: `${img.id}.${ext}`,
          originalFilename: img.originalFilename || `chart_crop.${ext}`,
          width: img.width ?? 0,
          height: img.height ?? 0,
          displayWidth: img.displayWidth ?? 420,
        };
      }),
    },
    null,
    2
  );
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
  targetUserId: string
): Promise<{
  entries: JournalEntry[];
  entryTags: JournalTag[];
  entryImages: JournalImageRecord[];
  manifest: DriveManifestPayload | null;
  imageFilesByName: Map<string, string>;
  dateImageFilesByDateKey: Map<string, RemoteDateImageRef[]>;
  entryFileIdsByDateKey: Map<string, string>;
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
      imageFilesByName: new Map(),
      dateImageFilesByDateKey: new Map(),
      entryFileIdsByDateKey: new Map(),
    };
  }

  let manifest: DriveManifestPayload | null = null;
  const manifestFile = await findItemByName(
    token.accessToken,
    MANIFEST_FILENAME,
    rootFolder.id
  );
  if (manifestFile) {
    const res = await driveFetch(
      token.accessToken,
      `${DRIVE_API}/files/${manifestFile.id}?alt=media`
    );
    manifest = (await res.json()) as DriveManifestPayload;
  }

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

  const legacyImagesFolder = await findItemByName(
    token.accessToken,
    IMAGES_FOLDER_NAME,
    rootFolder.id,
    'application/vnd.google-apps.folder'
  );
  if (legacyImagesFolder) {
    const files = await listFolderChildren(
      token.accessToken,
      legacyImagesFolder.id
    );
    for (const f of files) {
      imageFilesByName.set(f.name, f.id);
    }
  }

  const entriesByDate = new Map<string, { isDateFolder: boolean; record: ParsedDriveEntryRecord }>();
  const entryTags: JournalTag[] = [];
  const entryImages: JournalImageRecord[] = [];
  const entryFileIdsByDateKey = new Map<string, string>();

  const topChildren = await listFolderChildren(
    token.accessToken,
    rootFolder.id,
    `mimeType = 'application/vnd.google-apps.folder'`
  );

  for (const yearFolder of topChildren) {
    if (!/^\d{4}$/.test(yearFolder.name)) continue;
    const monthFolders = await listFolderChildren(
      token.accessToken,
      yearFolder.id,
      `mimeType = 'application/vnd.google-apps.folder'`
    );
    for (const monthFolder of monthFolders) {
      const monthChildren = await listFolderChildren(
        token.accessToken,
        monthFolder.id
      );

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
          // Date-wise folder (<YYYY-MM-DD>)
          if (/^\d{4}-\d{2}-\d{2}$/.test(item.name)) {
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
                  imageFilesByName.set(f.name, f.id);
                  addDateImage(item.name, f);
                }
              } else if (/\.(webp|png|jpe?g)$/i.test(dc.name)) {
                imageFilesByName.set(dc.name, dc.id);
                addDateImage(item.name, dc);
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
                  entryFileIdsByDateKey.set(parsed.entry.entryDateKey, dc.id);
                  entriesByDate.set(parsed.entry.entryDateKey, {
                    isDateFolder: true,
                    record: parsed,
                  });
                }
              }
            }
          }
        } else if (item.name.endsWith('.candlebook.v1.json')) {
          const entryRes = await driveFetch(
            token.accessToken,
            `${DRIVE_API}/files/${item.id}?alt=media`
          );
          const parsed = parseRemoteEntryPayload(
            (await entryRes.json()) as Record<string, unknown>,
            targetUserId
          );
          if (parsed && !entriesByDate.has(parsed.entry.entryDateKey)) {
            entryFileIdsByDateKey.set(parsed.entry.entryDateKey, item.id);
            entriesByDate.set(parsed.entry.entryDateKey, {
              isDateFolder: false,
              record: parsed,
            });
          }
        }
      }
    }
  }

  const entries: JournalEntry[] = [];
  for (const { record } of entriesByDate.values()) {
    entries.push(record.entry);
    entryTags.push(...record.tags);
    entryImages.push(...record.images);
  }

  return {
    entries,
    entryTags,
    entryImages,
    manifest,
    imageFilesByName,
    dateImageFilesByDateKey,
    entryFileIdsByDateKey,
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
  const year = dateKey.slice(0, 4);
  const monthKey = dateKey.slice(0, 7);
  const yearId = await ensureFolder(accessToken, year, rootId);
  const monthId = await ensureFolder(accessToken, monthKey, yearId);
  return ensureFolder(accessToken, dateKey, monthId);
}

export async function pushEntryToDrive(
  token: DriveAuthToken,
  entry: JournalEntry,
  resolvedTags: JournalTag[] = [],
  entryImages: JournalImageRecord[] = []
): Promise<void> {
  const dateFolderId = await ensureDateFolderId(
    token.accessToken,
    entry.entryDateKey
  );

  await upsertMultipartFile(token.accessToken, {
    name: `${entry.entryDateKey}.candlebook.v1.json`,
    parentId: dateFolderId,
    mimeType: 'application/json',
    body: encodeCanonicalEntryPayload(entry, resolvedTags, entryImages),
  });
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
  dateKey?: string
): Promise<{ extension: string; mimeType: string }> {
  const parentBaseId = dateKey
    ? await ensureDateFolderId(token.accessToken, dateKey)
    : await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const imagesFolderId = await ensureFolder(
    token.accessToken,
    IMAGES_FOLDER_NAME,
    parentBaseId
  );
  const blob =
    typeof blobOrDataUrl === 'string'
      ? await (await fetch(blobOrDataUrl)).blob()
      : blobOrDataUrl;
  const fmt = detectImageFormatFromBlob(blob);
  await upsertMultipartFile(token.accessToken, {
    name: `${imageId}.${fmt.extension}`,
    parentId: imagesFolderId,
    mimeType: fmt.mimeType,
    body: blob,
  });
  return fmt;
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
  return upsertMultipartFile(token.accessToken, {
    name: MANIFEST_FILENAME,
    parentId: rootId,
    mimeType: 'application/json',
    body: JSON.stringify(manifest, null, 2),
  });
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

  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const yearFolders = new Map<string, string>();
  const monthFolders = new Map<string, string>();
  const dateFolders = new Map<string, string>();

  let imagesBackedUp = 0;

  for (const entry of entries) {
    const year = entry.entryDateKey.slice(0, 4);
    const monthKey = entry.entryDateKey.slice(0, 7);

    let yearId = yearFolders.get(year);
    if (!yearId) {
      yearId = await ensureFolder(token.accessToken, year, rootId);
      yearFolders.set(year, yearId);
    }
    let monthId = monthFolders.get(monthKey);
    if (!monthId) {
      monthId = await ensureFolder(token.accessToken, monthKey, yearId);
      monthFolders.set(monthKey, monthId);
    }
    let dateId = dateFolders.get(entry.entryDateKey);
    if (!dateId) {
      dateId = await ensureFolder(
        token.accessToken,
        entry.entryDateKey,
        monthId
      );
      dateFolders.set(entry.entryDateKey, dateId);
    }

    const entryImages = images.filter((im) => im.entryId === entry.id);
    if (entryImages.length > 0) {
      const dateImagesId = await ensureFolder(
        token.accessToken,
        IMAGES_FOLDER_NAME,
        dateId
      );
      for (const img of entryImages) {
        const blob = await localStore.getImageBlob(img.id);
        if (!blob) continue;
        const fmt = detectImageFormatFromBlob(blob);
        await upsertMultipartFile(token.accessToken, {
          name: `${img.id}.${fmt.extension}`,
          parentId: dateImagesId,
          mimeType: fmt.mimeType,
          body: blob,
        });
        await localStore.upsertImageRecord({
          ...img,
          storagePath: `${userId}/${entry.id}/${img.id}.${fmt.extension}`,
          syncStatus: 'synced',
        });
        imagesBackedUp += 1;
      }
    }

    const resolvedTags = entry.tagIds
      .map((id) => tagById.get(id))
      .filter((t): t is JournalTag => Boolean(t));

    const syncedEntry: JournalEntry = {
      ...entry,
      baseUpdatedAt: entry.updatedAt,
      syncStatus: 'synced',
      conflictPayloadJson: null,
    };
    await localStore.upsertEntry(syncedEntry);

    await upsertMultipartFile(token.accessToken, {
      name: `${entry.entryDateKey}.candlebook.v1.json`,
      parentId: dateId,
      mimeType: 'application/json',
      body: encodeCanonicalEntryPayload(syncedEntry, resolvedTags, entryImages),
    });
  }

  const completedAt = new Date().toISOString();
  const manifestId = await pushManifestToDrive(token, {
    entriesCount: entries.length,
    tags,
    images,
    deletedEntryIds: [],
    deletedTagIds: [],
    deletedImageIds: [],
  });

  return {
    entriesBackedUp: entries.length,
    imagesBackedUp,
    manifestFileId: manifestId,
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
    imageFilesByName,
    dateImageFilesByDateKey,
  } = await fetchAllFromGoogleDrive(token, userId);

  if (!manifest && remoteEntries.length === 0) {
    throw new Error('No Candlebook backup folder found on Google Drive.');
  }

  let restoredTags = 0;
  let restoredImages = 0;
  let restoredEntries = 0;
  let skippedEntries = 0;
  let conflictsCreated = 0;

  const allTagsMap = new Map<string, JournalTag>();
  for (const t of manifest?.tags ?? []) allTagsMap.set(t.id, t);
  for (const t of entryTags) allTagsMap.set(t.id, t);

  for (const t of allTagsMap.values()) {
    await localStore.upsertTag({ ...t, userId, syncStatus: 'synced' });
    restoredTags += 1;
  }

  const deletedImageIds = new Set(manifest?.deletedImageIds ?? []);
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
        displayWidth: 340,
        createdAt: `${dateKey}T00:00:00.000Z`,
        deletedAt: null,
        syncStatus: 'synced',
      });
    }
  }

  for (const remoteEntry of remoteEntries) {
    const existing = await localStore.getEntryByDateKey(
      userId,
      remoteEntry.entryDateKey
    );

    if (!existing) {
      await localStore.upsertEntry(remoteEntry);
      restoredEntries += 1;
    } else if (conflictMode === 'skipExisting') {
      skippedEntries += 1;
    } else {
      const conflictPayload = JSON.stringify({
        title: remoteEntry.title,
        contentJson: remoteEntry.contentJson,
        plainText: remoteEntry.plainText,
        mood: remoteEntry.mood,
        showMarginLine: remoteEntry.showMarginLine,
        tagIds: remoteEntry.tagIds,
        updatedAt: remoteEntry.updatedAt,
      });
      await localStore.upsertEntry({
        ...existing,
        syncStatus: 'conflict',
        conflictPayloadJson: conflictPayload,
      });
      conflictsCreated += 1;
    }
  }

  // Always restore missing images linked cleanly to local entry IDs
  const localEntriesAfter = await localStore.getAllEntries(userId);
  const localEntryById = new Map(localEntriesAfter.map((e) => [e.id, e]));
  const localEntryByDate = new Map(
    localEntriesAfter.map((e) => [e.entryDateKey, e])
  );
  const remoteEntryById = new Map(remoteEntries.map((e) => [e.id, e]));

  for (const imgMeta of allImagesMap.values()) {
    if (imgMeta.deletedAt || deletedImageIds.has(imgMeta.id)) continue;
    const remoteOwner = remoteEntryById.get(imgMeta.entryId);
    const localOwner =
      localEntryById.get(imgMeta.entryId) ??
      (remoteOwner ? localEntryByDate.get(remoteOwner.entryDateKey) : undefined) ??
      localEntryByDate.get(imgMeta.createdAt.slice(0, 10));
    const targetEntryId = localOwner?.id ?? imgMeta.entryId;

    let ext = extensionFromStoragePath(imgMeta.storagePath);
    const existingBlob = await localStore.getImageBlob(imgMeta.id);
    if (existingBlob) {
      ext = detectImageFormatFromBlob(existingBlob).extension;
    } else {
      const driveId = resolveDriveImageFileId(imageFilesByName, imgMeta.id);
      if (driveId) {
        const downloadedBlob = await downloadDriveImageBlob(token, driveId);
        if (downloadedBlob) {
          ext = detectImageFormatFromBlob(downloadedBlob).extension;
          await localStore.saveImageBlob(imgMeta.id, downloadedBlob);
        }
      }
    }
    await localStore.upsertImageRecord({
      ...imgMeta,
      userId,
      entryId: targetEntryId,
      storagePath: `${userId}/${targetEntryId}/${imgMeta.id}.${ext}`,
      syncStatus: 'synced',
    });
    if (localOwner) {
      const decodedOwner = decodeNotebookDocument(localOwner.contentJson);
      const inlineIds = new Set(
        extractInlineImagesFromOps(decodedOwner.ops).map((ii) => ii.imageId)
      );
      if (
        !inlineIds.has(imgMeta.id) &&
        !decodedOwner.canvasImages.some((c) => c.imageId === imgMeta.id)
      ) {
        const ratio =
          imgMeta.width && imgMeta.height && imgMeta.height > 0
            ? imgMeta.width / imgMeta.height
            : 1.5;
        const w = imgMeta.displayWidth ?? 320;
        const h = Math.round(w / Math.max(0.2, ratio));
        const maxY = decodedOwner.canvasImages.reduce(
          (acc, c) => Math.max(acc, c.y + c.height + 16),
          24
        );
        const maxZ = decodedOwner.canvasImages.reduce(
          (acc, c) => Math.max(acc, c.zIndex),
          0
        );
        localOwner.contentJson = encodeNotebookDocument(decodedOwner.ops, [
          ...decodedOwner.canvasImages,
          {
            id: imgMeta.id,
            imageId: imgMeta.id,
            storagePath: `${userId}/${targetEntryId}/${imgMeta.id}.${ext}`,
            x: localOwner.showMarginLine ? 64 : 24,
            y: maxY,
            width: w,
            height: h,
            lockAspectRatio: true,
            aspectRatio: ratio,
            zIndex: maxZ + 1,
          },
        ]);
        await localStore.upsertEntry(localOwner);
      }
    }
    restoredImages += 1;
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
