# Lego Tracker

A cross-platform LEGO set rebuilding and inventory tracking application. Built with Flutter, Supabase and [forui](https://forui.dev).

## Features

- **Set Tracking & Organization:** View your entire Lego set collection, filter by build status, and track your rebuilding progress.
- **Advanced Part Inventory:** 
  - Manage individual parts needed for a set.
  - Mark parts as found, missing, or spare.
  - "Unable to find" parts highlight in red, and "Spare" parts in purple for quick visual identification.
- **Rebrickable Missing Parts Ordering:** Quick Action to export all pieces marked as "Unable to find" across sets into a new custom Rebrickable Part List. From there, users can directly purchase pieces on BrickLink or BrickOwl using Rebrickable's multi-store buying integration.
- **Rebrickable Integration:** Securely sync your collection, fetch accurate part metadata, and load official Lego colors.
- **Brickset Integration:** Automatically fetch and open official PDF building instructions for your sets.
- **Identify parts:** Photograph a loose piece (Brickognize) *or* type a part number / name to see which of your sets still need it, and count it right there.
- **Cross-Platform & Desktop Native:** Responsive layouts from phones to wide desktop windows. On desktop, dialogs open as native windows using Flutter's new multi-window API (see below).
- **Cloud Sync:** Real-time database and user authentication powered by Supabase.

## Screenshots

### Dashboard

The Dashboard displays quick information like current collection status, quick actions and sets which you are currently building.

![Dashboard](screenshots/dashboard.png)

### Sets

The Sets page lists all sets you currently own, and lets you filter between "all", "building", "backlog", and "built".

![Sets](screenshots/sets.png)

### Set

The set page shows basic information about the selected set, gives you quick access to functions like downloading and viewing instructions, and lists all the pieces in a set so you can check them off one by one. 

![Set](screenshots/set.png)

### Identify

The identify lets you take an image of a piece. The app then uses the Brickognize api to figure out which piece it is and which of your sets contain it.

![Set](screenshots/identify.png)

### Settings

The Settings let you set your own api keys, sync your collection, change the theme, and edit your user account. 

![Settings](screenshots/settings.png)

## Tech Stack & Architecture

- **Framework:** [Flutter](https://flutter.dev) (Linux, macOS, Windows, Android, iOS, Web)
- **State Management:** [Riverpod](https://riverpod.dev/) (`hooks_riverpod` + `riverpod_annotation`)
- **Backend:** [Supabase](https://supabase.com) (PostgreSQL Database & Auth)
- **UI / Design System:** [forui](https://forui.dev) (shadcn-style widgets, Lucide icons) with a LEGO-blue theme, light/dark mode and translucent "glass" surfaces. Small app-specific building blocks live in `lib/components/ui/`.
- **Desktop windowing:** Flutter's experimental multi-window API (`lib/platform/windowing.dart`) creates the main window and opens dialogs as separate native windows. `url_launcher` opens external links.

## Core Code Architecture

For future developers and AI agents, here is a high-level overview of how the app is structured:

### Database & Models (`lib/db/models/`, `lib/data/`)
- `LegoSet`: Represents a tracked set, linking to Rebrickable's set number, theme, and overall build status.
- `SetPart`: Represents an individual piece in a set. Tracks `quantityNeeded`, `quantityFound`, `isSpare`, and `isLost`.
- `SetProgress`: Aggregated found/needed counts of a set (spares excluded).
- `LegoRepository` (`lib/data/lego_repository.dart`): the only place that talks to Supabase. List queries are paginated because Supabase caps responses at 1000 rows.

### API Integrations (`lib/api/`)
- **Rebrickable API**: Separated into services (`lego_api.dart`, `users_api.dart`). Fetches parts lists, colors, and user collections.
- **Brickset API**: `brickset_api.dart` handles fetching external resources like PDF instruction manuals.

### State & Providers (`lib/providers/`)
- `settings.dart`: Manages local application state like the Rebrickable API Key, Brickset API Key, and User Tokens (persisted locally).
- `db_providers.dart`: Auth-aware data providers (they rebuild when the signed-in account changes). `SetPartsNotifier` applies part edits optimistically, debounces quantity writes, and rolls back + reports via `saveErrorsProvider` when a write fails. `setsProgressProvider` loads the progress of every set in one query. `partLookupProvider` powers the scanner and the part lookup.
- `rebrickable_providers.dart`: Handles caching complex API data (like the global color palette).

### UI Tabs (`lib/tabs/`)
- **Dashboard**: Collection and piece progress, stats, quick actions and the sets currently being built.
- **Sets**: The core list of tracked sets. Features the `DetailsPage` where individual parts are tracked (two-column layout on wide windows, `Ctrl/⌘+F` focuses the part search).
  - `PartDetailDialog`: Live part details: found count, "Unable to find" / "Spare" flags, BrickLink/Rebrickable links.
  - Set actions: mark all found, reset progress, export lost parts, open on Rebrickable.
- **Identify**: Brickognize photo recognition and manual part number/name lookup across the collection.
- **Settings**: Account, API keys, Rebrickable linking & sync, theme (system/light/dark) and default part sorting.

## Running the App

1. Ensure you have the Flutter SDK (via [FVM](https://fvm.app/) recommended; the project uses the `main` channel, see `.fvmrc`).
2. Configure Supabase environment variables if building from scratch (the app currently initializes with a public key in `main.dart`).
3. Run `flutter pub get` to install dependencies (and `dart run build_runner build` after changing providers).
4. Run `flutter run -d <platform>` to start the app.

### Native desktop windows (experimental)

Flutter's multi-window API is still experimental and only available on the `main` channel behind a feature flag:

```bash
flutter config --enable-windowing
```

With the flag on, Linux and Windows builds create their windows from Dart: the main window and a separate, modal native window for each dialog. Without the flag, and on Android, iOS, web and macOS, the app runs as a normal single-window app and dialogs are in-app overlays, so mobile builds are unaffected. macOS is not enabled yet because its runner shows the storyboard window immediately; it needs the headless-engine runner setup from Flutter's `examples/multiple_windows` first. The API may change with any Flutter update; everything that touches it lives in `lib/platform/windowing.dart`.

## Android releases and Obtainium

Every push to `master` runs the **Android release** workflow. It builds a
universal release APK, signs it with the project upload key, and publishes it
as the latest GitHub Release. The APK is named `lego-tracker.apk`; its Android
version code increases automatically, so Android and Obtainium recognize every
new build as an update. The existing GitHub Pages Makefile is not used.

### One-time repository setup

Create an Android upload key once, keep a backup somewhere safe, and add these
repository secrets in **GitHub → Settings → Secrets and variables → Actions**:

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded `.jks` file |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Key alias |
| `ANDROID_KEY_PASSWORD` | Key password |

On Linux or macOS, run `scripts/create-android-keystore.sh` to create the key
and print the Base64 value to paste into GitHub. Do not commit the generated
`.jks` file or share its passwords. The workflow deliberately fails before
publishing if any of these secrets are missing, which prevents accidentally
shipping APKs signed by a different key.

### Install and update with Obtainium

1. In Obtainium, add `https://github.com/4A6F6F6E61/lego_app` as a GitHub app.
2. Select the single `lego-tracker.apk` asset and install it.
3. In the app's GitHub source options, enable **Verify Latest Tag**. This makes
   Obtainium follow the release explicitly marked latest by GitHub.
4. Enable Obtainium background checks/updates if desired.

After that, push to `master`, wait for the **Android release** workflow to
finish, and Obtainium will offer the new APK on its next check.

If this app was previously installed from a differently signed APK, Android
will require uninstalling that old copy once before installing the first
release from this workflow. App data may be removed by that uninstall.
