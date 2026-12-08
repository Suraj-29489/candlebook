'use client';

import React, {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import * as drive from '@/lib/googleDriveService';
import * as localStore from '@/lib/localStore';
import {
  decodeNotebookDocument,
  extractInlineImagesFromOps,
  parseImageDataUri,
} from '@/lib/notebookCodec';
import { computeJournalStats } from '@/lib/stats';
import * as syncEngine from '@/lib/syncEngine';
import {
  AppPreferencesState,
  ConflictChoice,
  JournalEntry,
  JournalImageRecord,
  JournalStats,
  JournalTag,
  PaperTheme,
  SyncStateKind,
  UserProfile,
  WritingFontFamily,
} from '@/types/journal';

interface CandlebookContextValue {
  isReady: boolean;
  profile: UserProfile;
  isGuest: boolean;
  isSignedIn: boolean;
  isGoogleAuthReady: boolean;
  hasDrivePermission: boolean;
  preferences: AppPreferencesState;
  entries: JournalEntry[];
  tags: JournalTag[];
  images: JournalImageRecord[];
  stats: JournalStats;
  syncState: SyncStateKind;
  syncMessage: string | null;
  imageDataUrls: Record<string, string>;
  refreshData: () => Promise<void>;
  loadImageUrl: (imageId: string) => Promise<string | null>;
  updatePreferences: (patch: Partial<AppPreferencesState>) => Promise<void>;
  setPaperTheme: (theme: PaperTheme) => Promise<void>;
  setDefaultMarginLine: (val: boolean) => Promise<void>;
  setAutoSaveEnabled: (val: boolean) => Promise<void>;
  setWritingTypography: (opts: {
    fontFamily?: WritingFontFamily;
    fontSize?: number;
  }) => Promise<void>;
  setDriveAutoBackup: (val: boolean) => Promise<void>;
  syncNow: (interactive?: boolean) => Promise<void>;
  signInWithGoogle: () => Promise<{
    error: string | null;
    needsDriveConsent?: boolean;
  }>;
  grantDriveAccess: () => Promise<drive.DriveAuthToken>;
  signOut: () => Promise<void>;
  continueOffline: () => void;
  saveEntry: (opts: {
    id?: string;
    entryDate: Date;
    title: string;
    contentJson: string;
    plainText: string;
    mood: string | null;
    showMarginLine: boolean;
    tagIds: string[];
    triggerSync?: boolean;
  }) => Promise<JournalEntry>;
  deleteEntry: (entry: JournalEntry) => Promise<void>;
  resolveConflict: (
    entry: JournalEntry,
    choice: ConflictChoice
  ) => Promise<JournalEntry>;
  saveTag: (opts: {
    id?: string;
    name: string;
    color: string;
  }) => Promise<JournalTag>;
  deleteTag: (tag: JournalTag) => Promise<void>;
  addImage: (opts: {
    entryId: string;
    blobOrDataUrl: Blob | string;
    width: number;
    height: number;
    filename: string | null;
    displayWidth?: number;
  }) => Promise<JournalImageRecord>;
  replaceImageBytes: (
    image: JournalImageRecord,
    blobOrDataUrl: Blob | string,
    width: number,
    height: number
  ) => Promise<JournalImageRecord>;
  deleteImage: (image: JournalImageRecord) => Promise<void>;
  connectGoogleDrive: () => Promise<drive.DriveAuthToken>;
  disconnectGoogleDrive: () => Promise<void>;
  backupToDrive: () => Promise<drive.DriveBackupSummary>;
  restoreFromDrive: (
    mode: drive.DriveRestoreConflictMode
  ) => Promise<drive.DriveRestoreSummary>;
  exportArchive: () => Promise<string>;
  importArchive: (jsonText: string) => Promise<{
    entriesImported: number;
    tagsImported: number;
    imagesImported: number;
  }>;
}

const CandlebookContext = createContext<CandlebookContextValue | null>(null);

export function CandlebookProvider({
  children,
}: {
  children: React.ReactNode;
}) {
  const [isReady, setIsReady] = useState(false);
  const [profile, setProfile] = useState<UserProfile>(() =>
    localStore.guestProfile()
  );
  const [preferences, setPreferences] = useState<AppPreferencesState>(() =>
    localStore.defaultPreferences()
  );
  const [hasDrivePermission, setHasDrivePermission] = useState(false);
  const [isGoogleAuthReady, setIsGoogleAuthReady] = useState(() =>
    drive.isGoogleAuthConfigured()
  );
  const [entries, setEntries] = useState<JournalEntry[]>([]);
  const [tags, setTags] = useState<JournalTag[]>([]);
  const [images, setImages] = useState<JournalImageRecord[]>([]);
  const [imageDataUrls, setImageDataUrls] = useState<Record<string, string>>(
    {}
  );
  const [syncState, setSyncState] = useState<SyncStateKind>('idle');
  const [syncMessage, setSyncMessage] = useState<string | null>(null);

  const syncingRef = useRef(false);
  const resyncQueuedRef = useRef(false);
  const resyncInteractiveRef = useRef(false);
  const profileRef = useRef<UserProfile>(profile);
  const prefsRef = useRef<AppPreferencesState>(preferences);
  const objectUrlsRef = useRef<Map<string, string>>(new Map());

  useEffect(() => {
    profileRef.current = profile;
  }, [profile]);

  useEffect(() => {
    prefsRef.current = preferences;
  }, [preferences]);

  useEffect(() => {
    const urlsMap = objectUrlsRef.current;
    return () => {
      for (const u of urlsMap.values()) {
        if (u.startsWith('blob:')) {
          URL.revokeObjectURL(u);
        }
      }
      urlsMap.clear();
    };
  }, []);

  const loadLocalCollection = useCallback(async (userId: string) => {
    await syncEngine.autoHealAllEntriesAndConflicts(userId);
    const [rawEntries, nextTags, rawImages] = await Promise.all([
      localStore.getAllEntries(userId),
      localStore.getAllTags(userId),
      localStore.getAllImages(userId),
    ]);

    // Ensure inline rich-text screenshots (e.g. pasted in editor body) are
    // hydrated into localStore so Gallery and Drive sync always see them.
    for (const entry of rawEntries) {
      await syncEngine.hydrateInlineImagesForEntry(userId, entry);
    }
    const nextImages = await localStore.getAllImages(userId);
    const nextEntries = rawEntries;

    setEntries(nextEntries);
    setTags(nextTags);
    setImages(nextImages.length > 0 ? nextImages : rawImages);

    const activeList = nextImages.length > 0 ? nextImages : rawImages;
    const activeIds = new Set(activeList.map((im) => im.id));
    for (const [id, oldUrl] of objectUrlsRef.current.entries()) {
      if (!activeIds.has(id)) {
        if (oldUrl.startsWith('blob:')) URL.revokeObjectURL(oldUrl);
        objectUrlsRef.current.delete(id);
      }
    }

    const urls: Record<string, string> = {};
    for (const img of activeList) {
      const cached = objectUrlsRef.current.get(img.id);
      if (cached) {
        urls[img.id] = cached;
        continue;
      }
      const blob = await localStore.getImageBlob(img.id);
      if (blob) {
        const objUrl = URL.createObjectURL(blob);
        objectUrlsRef.current.set(img.id, objUrl);
        urls[img.id] = objUrl;
      }
    }
    setImageDataUrls(urls);
  }, []);

  const syncNow = useCallback(
    async (interactive = false) => {
      const active = profileRef.current;
      if (active.isGuest) {
        return;
      }
      if (syncingRef.current) {
        resyncQueuedRef.current = true;
        if (interactive) resyncInteractiveRef.current = true;
        return;
      }
      if (typeof navigator !== 'undefined' && !navigator.onLine) {
        setSyncState('offline');
        setSyncMessage('Offline — saved locally');
        return;
      }

      syncingRef.current = true;
      let runInteractive = interactive;

      try {
        do {
          resyncQueuedRef.current = false;
          setSyncState('syncing');
          setSyncMessage('Syncing with Google Drive...');

          const { summary, preferences: syncedPrefs } =
            await syncEngine.syncAllWithGoogleDrive(
              profileRef.current.id,
              prefsRef.current,
              { interactive: runInteractive }
            );

          const hasToken = drive.hasActiveDriveAccess();
          setHasDrivePermission(hasToken);

          if (summary.errorMessage === 'DRIVE_AUTH_REQUIRED') {
            setSyncState('error');
            setSyncMessage('Grant Drive Access');
            break;
          }

          const token = drive.getCachedDriveToken();
          const nowIso = new Date().toISOString();
          const updatedPrefs: AppPreferencesState =
            !summary.errorMessage &&
            (summary.pushedEntries > 0 ||
              summary.pulledEntries > 0 ||
              summary.uploadedImages > 0)
              ? {
                  ...syncedPrefs,
                  driveMetadata: {
                    ...syncedPrefs.driveMetadata,
                    connectedEmail:
                      token?.email ?? syncedPrefs.driveMetadata.connectedEmail,
                    connectedName:
                      token?.name ?? syncedPrefs.driveMetadata.connectedName,
                    lastBackupAt: nowIso,
                    lastStatus: `Synced (${summary.pushedEntries} up, ${summary.pulledEntries} down)`,
                  },
                }
              : syncedPrefs;

          setPreferences(updatedPrefs);
          prefsRef.current = updatedPrefs;
          await localStore.savePreferences(updatedPrefs);
          await loadLocalCollection(profileRef.current.id);

          if (summary.errorMessage) {
            setSyncState('error');
            setSyncMessage(summary.errorMessage);
          } else if (summary.conflictsFound > 0) {
            setSyncState('error');
            setSyncMessage(
              `${summary.conflictsFound} page conflict needs review`
            );
          } else {
            setSyncState('synced');
            setSyncMessage(null);
          }

          runInteractive = resyncInteractiveRef.current;
          resyncInteractiveRef.current = false;
        } while (resyncQueuedRef.current);
      } finally {
        syncingRef.current = false;
      }
    },
    [loadLocalCollection]
  );

  // Initial bootstrap from HTTP-only Google OAuth session cookie + IndexedDB
  useEffect(() => {
    let mounted = true;
    const init = async () => {
      const savedPrefs = await localStore.loadPreferences();
      if (!mounted) return;
      setPreferences(savedPrefs);
      prefsRef.current = savedPrefs;

      const serverSession = await drive.fetchServerGoogleSession();
      if (!mounted) return;
      setIsGoogleAuthReady(
        serverSession.configured || drive.isGoogleAuthConfigured()
      );

      let activeProfile: UserProfile;
      let tokenActive = false;

      if (serverSession.authenticated && serverSession.profile) {
        activeProfile = serverSession.profile;
        await localStore.migrateGuestDataToUser(activeProfile.id);
        await localStore.saveCachedProfile(activeProfile);
        tokenActive = Boolean(serverSession.token?.hasDriveScope);
      } else {
        const cached = await localStore.loadCachedProfile();
        activeProfile = cached ?? localStore.guestProfile();
        tokenActive = drive.hasActiveDriveAccess();
      }

      if (!mounted) return;
      setProfile(activeProfile);
      profileRef.current = activeProfile;

      await loadLocalCollection(activeProfile.id);
      setHasDrivePermission(tokenActive);

      if (activeProfile.isGuest) {
        setSyncState(
          typeof navigator !== 'undefined' && !navigator.onLine
            ? 'offline'
            : 'synced'
        );
      } else if (!tokenActive) {
        setSyncState('error');
        setSyncMessage('Grant Drive Access');
      }

      setIsReady(true);

      if (!activeProfile.isGuest && tokenActive) {
        void syncNow(false);
      }
    };

    void init();

    const onOnline = () => {
      if (!profileRef.current.isGuest && drive.hasActiveDriveAccess()) {
        void syncNow(false);
      } else {
        setSyncState('synced');
      }
    };
    const onOffline = () => {
      setSyncState('offline');
    };
    window.addEventListener('online', onOnline);
    window.addEventListener('offline', onOffline);

    return () => {
      mounted = false;
      window.removeEventListener('online', onOnline);
      window.removeEventListener('offline', onOffline);
    };
  }, [loadLocalCollection, syncNow]);

  const refreshData = useCallback(async () => {
    await loadLocalCollection(profileRef.current.id);
  }, [loadLocalCollection]);

  const loadImageUrl = useCallback(
    async (imageId: string): Promise<string | null> => {
      if (imageDataUrls[imageId]) return imageDataUrls[imageId];
      const existing = objectUrlsRef.current.get(imageId);
      if (existing) return existing;
      const blob = await localStore.getImageBlob(imageId);
      if (blob) {
        const objUrl = URL.createObjectURL(blob);
        objectUrlsRef.current.set(imageId, objUrl);
        setImageDataUrls((prev) => ({ ...prev, [imageId]: objUrl }));
        return objUrl;
      }
      // Check inline data URIs in active entries before hitting Google Drive
      for (const entry of entries) {
        const decoded = decodeNotebookDocument(entry.contentJson);
        for (const ii of extractInlineImagesFromOps(decoded.ops)) {
          if (ii.imageId === imageId && ii.isDataUri) {
            const parsed = parseImageDataUri(ii.src);
            if (parsed) {
              await localStore.saveImageBlob(imageId, parsed.blob);
              const objUrl = URL.createObjectURL(parsed.blob);
              objectUrlsRef.current.set(imageId, objUrl);
              setImageDataUrls((prev) => ({ ...prev, [imageId]: objUrl }));
              return objUrl;
            }
            return ii.src;
          }
        }
      }
      // Fall back to fetching missing binary from Google Drive when signed in
      if (!profileRef.current.isGuest) {
        try {
          const token = await drive.authorizeGoogleDrive(false);
          const remoteBlob = await drive.findAndDownloadImageBlobById(
            token,
            imageId
          );
          if (remoteBlob) {
            await localStore.saveImageBlob(imageId, remoteBlob);
            const objUrl = URL.createObjectURL(remoteBlob);
            objectUrlsRef.current.set(imageId, objUrl);
            setImageDataUrls((prev) => ({ ...prev, [imageId]: objUrl }));
            return objUrl;
          }
        } catch {
          // Ignore silent Drive fetch failures
        }
      }
      return null;
    },
    [entries, imageDataUrls]
  );

  const persistPreferences = useCallback(async (next: AppPreferencesState) => {
    setPreferences(next);
    prefsRef.current = next;
    await localStore.savePreferences(next);
    const active = profileRef.current;
    const token = drive.getCachedDriveToken();
    if (!active.isGuest && token?.hasDriveScope) {
      void drive.upsertPreferencesToDrive(token, next).catch(() => undefined);
    }
  }, []);

  const updatePreferences = useCallback(
    async (patch: Partial<AppPreferencesState>) => {
      await persistPreferences({ ...prefsRef.current, ...patch });
    },
    [persistPreferences]
  );

  const setPaperTheme = useCallback(
    (themePaperTone: PaperTheme) => updatePreferences({ themePaperTone }),
    [updatePreferences]
  );

  const setDefaultMarginLine = useCallback(
    (defaultMarginLine: boolean) => updatePreferences({ defaultMarginLine }),
    [updatePreferences]
  );

  const setAutoSaveEnabled = useCallback(
    (autoSaveEnabled: boolean) => updatePreferences({ autoSaveEnabled }),
    [updatePreferences]
  );

  const setWritingTypography = useCallback(
    async (opts: { fontFamily?: WritingFontFamily; fontSize?: number }) => {
      await updatePreferences({
        writingFontFamily:
          opts.fontFamily ?? prefsRef.current.writingFontFamily,
        writingFontSize: opts.fontSize ?? prefsRef.current.writingFontSize,
      });
    },
    [updatePreferences]
  );

  const setDriveAutoBackup = useCallback(
    async (autoBackupEnabled: boolean) => {
      await persistPreferences({
        ...prefsRef.current,
        driveMetadata: {
          ...prefsRef.current.driveMetadata,
          autoBackupEnabled,
        },
      });
    },
    [persistPreferences]
  );

  const saveEntry = useCallback<CandlebookContextValue['saveEntry']>(
    async (opts) => {
      const saved = await syncEngine.saveJournalEntry({
        ...opts,
        userId: profileRef.current.id,
      });
      await loadLocalCollection(profileRef.current.id);
      if (
        opts.triggerSync !== false &&
        !profileRef.current.isGuest &&
        prefsRef.current.driveMetadata.autoBackupEnabled &&
        saved.syncStatus !== 'conflict'
      ) {
        void syncNow(false);
      }
      return saved;
    },
    [loadLocalCollection, syncNow]
  );

  const deleteEntry = useCallback<CandlebookContextValue['deleteEntry']>(
    async (entry) => {
      await syncEngine.deleteJournalEntry(entry);
      await loadLocalCollection(profileRef.current.id);
      if (!profileRef.current.isGuest) {
        void syncNow(false);
      }
    },
    [loadLocalCollection, syncNow]
  );

  const resolveConflict = useCallback<CandlebookContextValue['resolveConflict']>(
    async (entry, choice) => {
      const resolved = await syncEngine.resolveEntryConflict(entry, choice);
      await loadLocalCollection(profileRef.current.id);
      if (!profileRef.current.isGuest) {
        void syncNow(false);
      }
      return resolved;
    },
    [loadLocalCollection, syncNow]
  );

  const saveTag = useCallback<CandlebookContextValue['saveTag']>(
    async (opts) => {
      const tag = await syncEngine.saveTag({
        ...opts,
        userId: profileRef.current.id,
      });
      await loadLocalCollection(profileRef.current.id);
      if (!profileRef.current.isGuest) {
        void syncNow(false);
      }
      return tag;
    },
    [loadLocalCollection, syncNow]
  );

  const deleteTag = useCallback<CandlebookContextValue['deleteTag']>(
    async (tag) => {
      await syncEngine.deleteTag(tag);
      await loadLocalCollection(profileRef.current.id);
      if (!profileRef.current.isGuest) {
        void syncNow(false);
      }
    },
    [loadLocalCollection, syncNow]
  );

  const addImage = useCallback<CandlebookContextValue['addImage']>(
    async (opts) => {
      const rec = await syncEngine.addImageToEntry({
        ...opts,
        userId: profileRef.current.id,
      });
      const url =
        opts.blobOrDataUrl instanceof Blob
          ? URL.createObjectURL(opts.blobOrDataUrl)
          : opts.blobOrDataUrl;
      const prevUrl = objectUrlsRef.current.get(rec.id);
      if (prevUrl && prevUrl.startsWith('blob:')) {
        URL.revokeObjectURL(prevUrl);
      }
      objectUrlsRef.current.set(rec.id, url);
      setImageDataUrls((prev) => ({ ...prev, [rec.id]: url }));
      await loadLocalCollection(profileRef.current.id);
      return rec;
    },
    [loadLocalCollection]
  );

  const replaceImageBytes = useCallback<
    CandlebookContextValue['replaceImageBytes']
  >(
    async (image, blobOrDataUrl, width, height) => {
      const rec = await syncEngine.updateImageBytes(
        image,
        blobOrDataUrl,
        width,
        height
      );
      const url =
        blobOrDataUrl instanceof Blob
          ? URL.createObjectURL(blobOrDataUrl)
          : blobOrDataUrl;
      const prevUrl = objectUrlsRef.current.get(rec.id);
      if (prevUrl && prevUrl.startsWith('blob:')) {
        URL.revokeObjectURL(prevUrl);
      }
      objectUrlsRef.current.set(rec.id, url);
      setImageDataUrls((prev) => ({ ...prev, [rec.id]: url }));
      await loadLocalCollection(profileRef.current.id);
      return rec;
    },
    [loadLocalCollection]
  );

  const deleteImage = useCallback<CandlebookContextValue['deleteImage']>(
    async (image) => {
      await syncEngine.removeImageFromEntry(image);
      await loadLocalCollection(profileRef.current.id);
      if (!profileRef.current.isGuest) {
        void syncNow(false);
      }
    },
    [loadLocalCollection, syncNow]
  );

  const applySignedInProfile = useCallback(
    async (nextProfile: UserProfile, token: drive.DriveAuthToken) => {
      await localStore.migrateGuestDataToUser(nextProfile.id);
      await localStore.saveCachedProfile(nextProfile);
      setProfile(nextProfile);
      profileRef.current = nextProfile;
      setHasDrivePermission(token.hasDriveScope);

      const nextPrefs: AppPreferencesState = {
        ...prefsRef.current,
        driveMetadata: {
          ...prefsRef.current.driveMetadata,
          connectedEmail: token.email,
          connectedName: token.name,
          lastStatus: token.hasDriveScope
            ? 'Google Drive connected'
            : 'Drive permission needed',
        },
      };
      setPreferences(nextPrefs);
      prefsRef.current = nextPrefs;
      await localStore.savePreferences(nextPrefs);
      await loadLocalCollection(nextProfile.id);

      if (token.hasDriveScope) {
        await syncNow(false);
      } else {
        setSyncState('error');
        setSyncMessage('Grant Drive Access');
      }
    },
    [loadLocalCollection, syncNow]
  );

  const signInWithGoogle = useCallback(async () => {
    try {
      const { profile: nextProfile, token } =
        await drive.signInWithGoogleForDrive();
      await applySignedInProfile(nextProfile, token);
      return { error: null, needsDriveConsent: !token.hasDriveScope };
    } catch (err) {
      return {
        error: err instanceof Error ? err.message : String(err),
      };
    }
  }, [applySignedInProfile]);

  const grantDriveAccess = useCallback(async () => {
    const token = await drive.authorizeGoogleDrive(true);
    setHasDrivePermission(token.hasDriveScope);
    if (token.hasDriveScope) {
      const active = profileRef.current;
      if (active.isGuest) {
        const now = new Date().toISOString();
        const promoted: UserProfile = {
          id: `gdrive:${token.sub || token.email || 'user'}`,
          displayName:
            token.name || token.email?.split('@')[0] || 'Candlebook Author',
          email: token.email,
          avatarUrl: token.avatarUrl,
          createdAt: now,
          updatedAt: now,
          isGuest: false,
        };
        await applySignedInProfile(promoted, token);
      } else {
        await persistPreferences({
          ...prefsRef.current,
          driveMetadata: {
            ...prefsRef.current.driveMetadata,
            connectedEmail: token.email ?? prefsRef.current.driveMetadata.connectedEmail,
            connectedName: token.name ?? prefsRef.current.driveMetadata.connectedName,
            lastStatus: 'Google Drive authorized',
          },
        });
        await syncNow(false);
      }
    }
    return token;
  }, [applySignedInProfile, persistPreferences, syncNow]);

  const signOut = useCallback(async () => {
    await drive.signOutServerSession();
    setHasDrivePermission(false);
    await localStore.saveCachedProfile(null);
    const guest = localStore.guestProfile();
    setProfile(guest);
    profileRef.current = guest;
    await persistPreferences({
      ...prefsRef.current,
      driveMetadata: {
        ...prefsRef.current.driveMetadata,
        connectedEmail: null,
        connectedName: null,
        lastStatus: null,
      },
    });
    await loadLocalCollection(guest.id);
    setSyncState('synced');
    setSyncMessage(null);
  }, [loadLocalCollection, persistPreferences]);

  const continueOffline = useCallback(() => {
    const guest = localStore.guestProfile();
    setProfile(guest);
    profileRef.current = guest;
    setHasDrivePermission(false);
    void loadLocalCollection(guest.id);
  }, [loadLocalCollection]);

  const connectGoogleDrive = grantDriveAccess;

  const disconnectGoogleDrive = useCallback(async () => {
    drive.clearCachedDriveToken();
    setHasDrivePermission(false);
    setSyncState('error');
    setSyncMessage('Grant Drive Access');
    await persistPreferences({
      ...prefsRef.current,
      driveMetadata: {
        ...prefsRef.current.driveMetadata,
        lastStatus: 'Drive paused',
      },
    });
  }, [persistPreferences]);

  const backupToDrive = useCallback(async () => {
    if (syncingRef.current) {
      throw new Error('Sync already in progress — please wait a moment.');
    }
    syncingRef.current = true;
    try {
      const token = await drive.authorizeGoogleDrive(true);
      setHasDrivePermission(token.hasDriveScope);
      setSyncState('syncing');
      const summary = await drive.backupAllToGoogleDrive(profileRef.current.id);
      const record = {
        backedUpAt: summary.completedAt,
        entriesCount: summary.entriesBackedUp,
        imagesCount: summary.imagesBackedUp,
        status: `Backed up ${summary.entriesBackedUp} entries`,
      };
      await persistPreferences({
        ...prefsRef.current,
        driveMetadata: {
          ...prefsRef.current.driveMetadata,
          connectedEmail:
            token.email ?? prefsRef.current.driveMetadata.connectedEmail,
          connectedName:
            token.name ?? prefsRef.current.driveMetadata.connectedName,
          lastBackupAt: summary.completedAt,
          lastStatus: record.status,
          history: [record, ...prefsRef.current.driveMetadata.history].slice(
            0,
            10
          ),
        },
      });
      await loadLocalCollection(profileRef.current.id);
      setSyncState('synced');
      setSyncMessage(null);
      return summary;
    } finally {
      syncingRef.current = false;
    }
  }, [loadLocalCollection, persistPreferences]);

  const restoreFromDrive = useCallback(
    async (mode: drive.DriveRestoreConflictMode) => {
      if (syncingRef.current) {
        throw new Error('Sync already in progress — please wait a moment.');
      }
      syncingRef.current = true;
      try {
        const token = await drive.authorizeGoogleDrive(true);
        setHasDrivePermission(token.hasDriveScope);
        setSyncState('syncing');
        const summary = await drive.restoreFromGoogleDrive(
          profileRef.current.id,
          mode
        );
        await loadLocalCollection(profileRef.current.id);
        setSyncState('synced');
        setSyncMessage(null);
        return summary;
      } finally {
        syncingRef.current = false;
      }
    },
    [loadLocalCollection]
  );

  const exportArchive = useCallback(async () => {
    return drive.exportLocalArchiveJson(profileRef.current.id);
  }, []);

  const importArchive = useCallback(
    async (jsonText: string) => {
      const summary = await drive.importLocalArchiveJson(
        profileRef.current.id,
        jsonText
      );
      await loadLocalCollection(profileRef.current.id);
      if (!profileRef.current.isGuest && drive.hasActiveDriveAccess()) {
        void syncNow(false);
      }
      return summary;
    },
    [loadLocalCollection, syncNow]
  );

  const stats = useMemo(
    () => computeJournalStats(entries, tags),
    [entries, tags]
  );

  const value: CandlebookContextValue = {
    isReady,
    profile,
    isGuest: profile.isGuest,
    isSignedIn: !profile.isGuest,
    isGoogleAuthReady,
    hasDrivePermission,
    preferences,
    entries,
    tags,
    images,
    stats,
    syncState,
    syncMessage,
    imageDataUrls,
    refreshData,
    loadImageUrl,
    updatePreferences,
    setPaperTheme,
    setDefaultMarginLine,
    setAutoSaveEnabled,
    setWritingTypography,
    setDriveAutoBackup,
    syncNow,
    signInWithGoogle,
    grantDriveAccess,
    signOut,
    continueOffline,
    saveEntry,
    deleteEntry,
    resolveConflict,
    saveTag,
    deleteTag,
    addImage,
    replaceImageBytes,
    deleteImage,
    connectGoogleDrive,
    disconnectGoogleDrive,
    backupToDrive,
    restoreFromDrive,
    exportArchive,
    importArchive,
  };

  return (
    <CandlebookContext.Provider value={value}>
      {children}
    </CandlebookContext.Provider>
  );
}

export function useCandlebook(): CandlebookContextValue {
  const ctx = useContext(CandlebookContext);
  if (!ctx) {
    throw new Error('useCandlebook must be used inside CandlebookProvider');
  }
  return ctx;
}
