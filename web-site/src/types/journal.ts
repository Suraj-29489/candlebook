export type EntrySyncStatus =
  | 'synced'
  | 'pendingUpsert'
  | 'pendingDelete'
  | 'conflict';

export interface ConflictRemoteVersion {
  title: string;
  contentJson: string;
  plainText: string;
  mood: string | null;
  showMarginLine: boolean;
  tagIds: string[];
  updatedAt: string;
}

export interface JournalEntry {
  id: string;
  userId: string;
  entryDateKey: string; // YYYY-MM-DD local date key
  title: string;
  contentJson: string;
  plainText: string;
  mood: string | null;
  showMarginLine: boolean;
  tagIds: string[];
  createdAt: string; // ISO UTC
  updatedAt: string; // ISO UTC
  baseUpdatedAt: string | null;
  syncStatus: EntrySyncStatus;
  conflictPayloadJson: string | null;
  deletedAt: string | null;
}

export interface JournalTag {
  id: string;
  userId: string;
  name: string;
  color: string; // hex #RRGGBB
  createdAt: string;
  updatedAt: string;
  syncStatus: EntrySyncStatus;
}

export interface JournalImageRecord {
  id: string;
  userId: string;
  entryId: string;
  storagePath: string;
  originalFilename: string | null;
  width: number | null;
  height: number | null;
  displayWidth: number | null;
  createdAt: string;
  deletedAt: string | null;
  syncStatus: EntrySyncStatus;
}

export interface CanvasImageItem {
  id: string;
  imageId: string;
  storagePath?: string;
  x: number;
  y: number;
  width: number;
  height: number;
  lockAspectRatio: boolean;
  lockAspect?: boolean;
  aspectRatio: number;
  naturalAspectRatio?: number;
  zIndex: number;
}

export interface UserProfile {
  id: string;
  displayName: string | null;
  email: string | null;
  avatarUrl: string | null;
  createdAt: string;
  updatedAt: string;
  isGuest: boolean;
}

export type PaperTheme = 'warmCream' | 'crispIvory' | 'agedParchment';
export type WritingFontFamily = 'sans' | 'serif';

export interface GoogleDriveBackupRecord {
  backedUpAt: string;
  entriesCount: number;
  imagesCount: number;
  status: string;
}

export interface GoogleDriveBackupMetadata {
  connectedEmail: string | null;
  connectedName: string | null;
  autoBackupEnabled: boolean;
  lastBackupAt: string | null;
  lastStatus: string | null;
  history: GoogleDriveBackupRecord[];
}

export interface AppPreferencesState {
  defaultMarginLine: boolean;
  themePaperTone: PaperTheme;
  writingFontSize: number;
  writingFontFamily: WritingFontFamily;
  autoSaveEnabled: boolean;
  driveMetadata: GoogleDriveBackupMetadata;
}

export interface SyncSummary {
  pushedEntries: number;
  pulledEntries: number;
  uploadedImages: number;
  conflictsFound: number;
  errorMessage: string | null;
}

export type SyncStateKind = 'idle' | 'syncing' | 'synced' | 'offline' | 'error';

export type ConflictChoice = 'keepLocal' | 'keepRemote' | 'mergeBoth';

export interface QuillDeltaOp {
  insert: string | Record<string, unknown>;
  attributes?: Record<string, unknown>;
}

export interface DecodedNotebookDocument {
  ops: QuillDeltaOp[];
  canvasImages: CanvasImageItem[];
}

export interface JournalStats {
  totalEntries: number;
  currentStreak: number;
  thisMonthEntries: number;
  totalWords: number;
  monthlyCounts: { monthKey: string; label: string; count: number }[];
  tagCounts: { tag: JournalTag; count: number }[];
  moodCounts: { mood: string; count: number }[];
}
