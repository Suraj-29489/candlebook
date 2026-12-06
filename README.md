# Trading Journal (Candlebook)

A warm, paper-textured, cross-platform digital trading diary built with **Flutter**, **Dart**, **Riverpod**, **Flutter Quill**, **Drift (SQLite)**, and **Supabase**.

The visible product name across the UI is **Trading Journal** (internal codename: `candlebook`).

---

## Core Features

- **Editorial Vintage Notebook Design**: Warm cream (`#F4E9D9`), deep brown (`#704628`), paper beige (`#E9D6BD`), notebook white (`#FFF9F0`), and text brown (`#68472E`) palette with paper grain texture, ruled notebook pages, and serif/sans/handwriting typography.
- **Platform-Tailored Navigation**:
  - **Website**: Smooth splash reveal → Monthly Calendar Dashboard with left sidebar (`Calendar`, `Entries`, `Gallery`, `Tags`, `Insights`, `Settings`), recent entries panel, search, and `Write Today's Journal`.
  - **Mobile**: Smooth splash reveal → Journal Homepage (`Journal`, `Calendar`, `Insights`, `Gallery`, `Profile` bottom nav) with `Yearly Calendar → Month → Date → Journal Editor` flow.
- **Ruled Notebook Rich-Text Editor**:
  - Horizontal ruled lines synchronized with the page, toggleable left margin line, serif title, custom tags, optional neutral reflection markers, and text highlighting.
  - Flexible writing: free writing, custom headings, or optional highlighted sections (`Market Overview`, `My Trades`, `Market Conditions`, `Psychology`, `Mistakes`, `Learnings`, `Tomorrow's Plan`).
- **Inline Screenshot Cropping & Insertion**:
  - Picking an image automatically opens a cross-platform **Freeform Image Cropper** (4 independent edge handles + 4 corners, pinch/slider zoom, pan, rotate, reset, preview) before inserting directly at the cursor position between paragraphs.
  - Supports resizing, replacing, deleting, and retrying failed uploads without losing text.
- **Offline-First Persistence & Cross-Device Sync**:
  - Local SQLite persistence via **Drift** (native SQLite on Android/iOS, `sqlite3.wasm` + `drift_worker.js` on Web).
  - Automatic background sync with **Supabase** (Auth, PostgreSQL, Storage, Row Level Security) plus non-destructive conflict detection & resolution.

---

## Project Structure

```text
Trading Journal/
├── android/
├── ios/
├── web/
├── assets/fonts/
├── lib/
│   ├── main.dart
│   ├── app.dart
│   ├── core/
│   │   ├── config/
│   │   ├── constants/
│   │   ├── routing/
│   │   └── theme/
│   ├── shared/
│   │   ├── models/
│   │   ├── providers/
│   │   └── widgets/
│   ├── features/
│   │   ├── authentication/
│   │   ├── splash/
│   │   ├── home/
│   │   ├── calendar/
│   │   ├── journal_editor/
│   │   ├── image_cropper/
│   │   ├── entries/
│   │   ├── gallery/
│   │   ├── tags/
│   │   ├── insights/
│   │   └── settings/
│   └── backend/
│       ├── local/
│       ├── repositories/
│       └── supabase/
├── supabase/
│   ├── config.toml
│   └── migrations/0001_initial_schema.sql
├── test/
└── .env.example
```

---

## Supabase Backend Setup

1. Create a new Supabase project at [supabase.com](https://supabase.com).
2. Apply the database schema, Row Level Security policies, triggers, and `journal-images` storage policies by running:
   ```sql
   -- Execute the contents of:
   supabase/migrations/0001_initial_schema.sql
   ```
   (Or run `supabase db push` with the Supabase CLI.)
3. Copy `.env.example` to `.env` (never commit `.env`):
   ```bash
   cp .env.example .env
   ```
4. Fill in `SUPABASE_URL` and `SUPABASE_ANON_KEY` in `.env` (or pass via `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...` during build).
5. In Supabase Dashboard → **Authentication → URL Configuration**, add:
   - Site URL: your web origin (e.g. `http://localhost:8001` for local web testing)
   - Additional Redirect URLs: `com.candlebook.candlebook://login-callback` (for Android deep linking on email verification, password reset, and Google OAuth)
6. In Supabase Dashboard → **Authentication → Providers → Google**, enable Google OAuth using your Google Cloud Web Client ID and Client Secret so **Continue with Google** works across Web and Android.

> Without `.env` credentials configured, the app automatically runs in **Offline Notebook Mode** backed by Drift SQLite. Once credentials are provided and you sign in, existing local guest entries are migrated and synchronized to your Supabase account.

---

## Google Cloud Console & Google Drive Backup Setup

Trading Journal supports optional user-controlled backups to Google Drive under **`Settings → Cloud Storage — Google Drive`**. It strictly requests only the least-privilege `https://www.googleapis.com/auth/drive.file` scope (accessing only `Candlebook/<Year>/<YYYY-MM>/` files created by the app) and keeps OAuth access tokens exclusively in memory.

1. Open [Google Cloud Console](https://console.cloud.google.com/) and select or create a project.
2. Enable the **Google Drive API** under **APIs & Services → Library**.
3. Configure the **OAuth consent screen**:
   - Choose **External** (or Internal), add app name `Trading Journal`, and add the non-sensitive/restricted scope `.../auth/drive.file`.
   - Add test users while in Testing mode.
4. Create OAuth 2.0 Client IDs under **APIs & Services → Credentials**:
   - **Web application**:
     - Authorized JavaScript origins: e.g. `http://localhost:8001`, `https://your-domain.com`
     - Copy this Client ID into `.env` as `GOOGLE_WEB_CLIENT_ID` (and `GOOGLE_SERVER_CLIENT_ID` for Android).
   - **Android**:
     - Package name: `com.candlebook.candlebook`
     - SHA-1 signing certificate fingerprint (`cd android && ./gradlew signingReport` for debug SHA-1, plus Play App Signing SHA-1 for production).
   - **iOS** (optional):
     - Bundle ID matching Xcode project; copy Client ID to `GOOGLE_IOS_CLIENT_ID`.
5. Rebuild with `.env` or `--dart-define=GOOGLE_WEB_CLIENT_ID=... --dart-define=GOOGLE_SERVER_CLIENT_ID=...`.

---

## Development & Build Commands

### Analyze & Test
```bash
flutter analyze
flutter test
```

### Build Flutter Web
```bash
flutter build web --release
# Output in build/web/
```
For production with explicit defines:
```bash
flutter build web --release \
  --dart-define=SUPABASE_URL=https://your-project-id.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=your-anon-key
```

### Build Android APK
```bash
flutter build apk --debug
# or release:
flutter build apk --release
```
