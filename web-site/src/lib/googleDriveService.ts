import * as localStore from '@/lib/localStore';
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
  ];
  if (parentId) clauses.push(`'${parentId}' in parents`);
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

export async function fetchAllFromGoogleDrive(
  token: DriveAuthToken,
  targetUserId: string
): Promise<{
  entries: JournalEntry[];
  manifest: DriveManifestPayload | null;
  imageFilesByName: Map<string, string>;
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
      manifest: null,
      imageFilesByName: new Map(),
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
  const imagesFolder = await findItemByName(
    token.accessToken,
    IMAGES_FOLDER_NAME,
    rootFolder.id,
    'application/vnd.google-apps.folder'
  );
  if (imagesFolder) {
    const files = await listFolderChildren(token.accessToken, imagesFolder.id);
    for (const f of files) {
      imageFilesByName.set(f.name, f.id);
    }
  }

  const entries: JournalEntry[] = [];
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
      const files = await listFolderChildren(token.accessToken, monthFolder.id);
      for (const file of files) {
        if (!file.name.endsWith('.candlebook.v1.json')) continue;
        const entryRes = await driveFetch(
          token.accessToken,
          `${DRIVE_API}/files/${file.id}?alt=media`
        );
        const parsed = (await entryRes.json()) as { entry?: JournalEntry };
        if (parsed.entry) {
          entryFileIdsByDateKey.set(parsed.entry.entryDateKey, file.id);
          entries.push({
            ...parsed.entry,
            userId: targetUserId,
            baseUpdatedAt: parsed.entry.updatedAt,
            syncStatus: 'synced',
            conflictPayloadJson: null,
          });
        }
      }
    }
  }

  return { entries, manifest, imageFilesByName, entryFileIdsByDateKey };
}

export async function downloadDriveImageDataUrl(
  token: DriveAuthToken,
  fileId: string
): Promise<string | null> {
  const res = await driveFetch(
    token.accessToken,
    `${DRIVE_API}/files/${fileId}?alt=media`
  );
  const blob = await res.blob();
  const dataUrl = await blobToDataUrl(blob);
  return dataUrl || null;
}

export async function pushEntryToDrive(
  token: DriveAuthToken,
  entry: JournalEntry
): Promise<void> {
  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const year = entry.entryDateKey.slice(0, 4);
  const monthKey = entry.entryDateKey.slice(0, 7);
  const yearId = await ensureFolder(token.accessToken, year, rootId);
  const monthId = await ensureFolder(token.accessToken, monthKey, yearId);

  await upsertMultipartFile(token.accessToken, {
    name: `${entry.entryDateKey}.candlebook.v1.json`,
    parentId: monthId,
    mimeType: 'application/json',
    body: JSON.stringify(
      {
        schemaVersion: 1,
        app: 'Candlebook',
        dateKey: entry.entryDateKey,
        entry: {
          ...entry,
          syncStatus: 'synced',
          conflictPayloadJson: null,
        },
      },
      null,
      2
    ),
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
  const target = await findItemByName(
    token.accessToken,
    `${dateKey}.candlebook.v1.json`,
    monthFolder.id
  );
  if (target) await deleteDriveFileById(token.accessToken, target.id);
}

export async function pushImageToDrive(
  token: DriveAuthToken,
  imageId: string,
  dataUrl: string
): Promise<void> {
  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const imagesFolderId = await ensureFolder(
    token.accessToken,
    IMAGES_FOLDER_NAME,
    rootId
  );
  const blob = await (await fetch(dataUrl)).blob();
  await upsertMultipartFile(token.accessToken, {
    name: `${imageId}.png`,
    parentId: imagesFolderId,
    mimeType: 'image/png',
    body: blob,
  });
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

  const rootId = await ensureFolder(token.accessToken, ROOT_FOLDER_NAME);
  const imagesFolderId = await ensureFolder(
    token.accessToken,
    IMAGES_FOLDER_NAME,
    rootId
  );

  const yearFolders = new Map<string, string>();
  const monthFolders = new Map<string, string>();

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

    const syncedEntry: JournalEntry = {
      ...entry,
      baseUpdatedAt: entry.updatedAt,
      syncStatus: 'synced',
      conflictPayloadJson: null,
    };
    await localStore.upsertEntry(syncedEntry);

    await upsertMultipartFile(token.accessToken, {
      name: `${entry.entryDateKey}.candlebook.v1.json`,
      parentId: monthId,
      mimeType: 'application/json',
      body: JSON.stringify(
        {
          schemaVersion: 1,
          app: 'Candlebook',
          dateKey: entry.entryDateKey,
          entry: syncedEntry,
        },
        null,
        2
      ),
    });
  }

  let imagesBackedUp = 0;
  for (const img of images) {
    const dataUrl = await localStore.getImageDataUrl(img.id);
    if (!dataUrl) continue;
    const blob = await (await fetch(dataUrl)).blob();
    await upsertMultipartFile(token.accessToken, {
      name: `${img.id}.png`,
      parentId: imagesFolderId,
      mimeType: 'image/png',
      body: blob,
    });
    await localStore.upsertImageRecord({ ...img, syncStatus: 'synced' });
    imagesBackedUp += 1;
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
  const { entries: remoteEntries, manifest, imageFilesByName } =
    await fetchAllFromGoogleDrive(token, userId);

  if (!manifest && remoteEntries.length === 0) {
    throw new Error('No Candlebook backup folder found on Google Drive.');
  }

  let restoredTags = 0;
  let restoredImages = 0;
  let restoredEntries = 0;
  let skippedEntries = 0;
  let conflictsCreated = 0;

  if (manifest?.tags) {
    for (const t of manifest.tags) {
      await localStore.upsertTag({ ...t, userId, syncStatus: 'synced' });
      restoredTags += 1;
    }
  }

  if (manifest?.images) {
    for (const imgMeta of manifest.images) {
      const driveId = imageFilesByName.get(`${imgMeta.id}.png`);
      if (driveId) {
        const dataUrl = await downloadDriveImageDataUrl(token, driveId);
        if (dataUrl) {
          await localStore.saveImageBytes(imgMeta.id, dataUrl);
        }
      }
      await localStore.upsertImageRecord({
        ...imgMeta,
        userId,
        storagePath: `${userId}/${imgMeta.entryId}/${imgMeta.id}.png`,
        syncStatus: 'synced',
      });
      restoredImages += 1;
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
