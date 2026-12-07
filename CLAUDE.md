# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

EcoWell is an Android-first Flutter wellness app (BSIT capstone): users discover green spaces, the app detects arrival via geofencing, measures stress before/after a visit with the PSS-4 questionnaire, and computes a Stress Reduction Score, Quiet Score, and streak. Around that loop: guided breathing/grounding activities, Quick Runs (GPS walks), a community feed with 24-hour "My Day" stories, an AI wellness coach, reminders, a PDF summary export, weather, and announcements. Backend is Supabase (Auth, Postgres/PostGIS, Storage, Realtime, Edge Functions).

## Commands

```sh
flutter pub get
flutter run                     # or: flutter run -d <device-id>
flutter analyze                 # must report no issues (unawaited_futures, directives_ordering are on)
flutter test -j 1               # all tests; parallel loading stalls on the dev machine
flutter test test/run_models_test.dart                   # one file
flutter test test/run_models_test.dart --plain-name "x"  # one test by name
flutter build apk --release     # output: build/app/outputs/flutter-apk/
deno test supabase/functions    # Edge Function input checks
deno check supabase/functions/ai/index.ts
supabase functions deploy ai | greeting-clip | delete-account | route
```

GPS, geofence, foreground-notification, reminder and offline behavior should be verified on a real Android device (checklist: `docs/smoke-test.md`); the emulator is not sufficient. After changing assets, the first `flutter test` run can take minutes while the asset bundle rebuilds.

## Architecture

**Layout:** `lib/core/` holds app-wide config, routing, theme, offline storage, logging, and services; `lib/features/<feature>/` is split into `data/` (repositories, Riverpod providers, sync services), `domain/` (models, pure logic), and `presentation/` (screens/widgets). `lib/shared/widgets/` holds cross-feature widgets (including `async_ui/` loading/skeleton helpers and `crisis_contacts_card.dart`). Large screens are split with Dart `part` files (e.g. `streak_popup.dart` + `streak_*.dart`, `home_screen.dart` + `home_header.dart`/`home_places.dart`), so private classes stay shared within the library.

**Startup & routing:** `lib/main.dart` initializes Supabase (with `core/network/timeout_client.dart`, which times out every Supabase request), creates a `ProviderContainer`, starts the `app_links` deep-link listener with it, and runs `UncontrolledProviderScope`. `routerProvider` in `lib/core/router.dart` builds the go_router; its redirect rules are the pure function `redirectFor()` (tested in `test/router_redirect_test.dart`) and are re-run on every Supabase auth change by `GoRouterRefreshStream`. The rules: the password-recovery flow (`passwordRecoveryProvider` in `core/auth_flags.dart`) overrides everything; signed-out-only pages; and guards for routes that require a typed `state.extra` (`/visit` and `/navigate` need a `GreenSpace`; `/activity` needs an `Activity`; `/verify-email` and `/reset-code` need the email `String`). `/location/:id` works without `extra` (`LocationByIdScreen` loads the place). When adding a route that takes `extra`, add the matching guard in `redirectFor()`. A shared-post link opened while signed out waits in `pendingDeepLinkProvider` (`core/deep_links.dart`) and is opened after sign-in by `GoRouterRefreshStream`, or by the splash screen at startup; the redirect itself never changes state. Main tabs live under `features/shell/presentation/main_shell.dart` (`shellTabProvider` switches tabs).

**Supabase access:** The global `supabase` getter is in `lib/core/config.dart` (only the publishable key belongs there, never a service-role key). Repositories call tables directly or use Postgres RPCs (`get_green_spaces`, `get_dashboard`, `finish_visit`, `get_post`, `get_profile`, `get_place_social`, `get_my_day_items`, etc.). Server-side logic such as score and streak computation lives in these RPCs, not in Dart. SQL scripts in `supabase/*.sql` are per-feature, not a complete schema; their order is in `supabase/README.md`. `schema.json` (repo root) is an export of the live schema: check it before assuming a table, column, policy or cascade exists. When a query uses the service role or a view, filter by `user_id` explicitly.

**Edge Functions (Deno/TypeScript, `supabase/functions/`):**
- `ai/`: verifies the JWT, refuses with 403 `ai_consent_required` unless `profiles.ai_consent_at` is set (Optional Consent B), enforces a daily quota (`AI_DAILY_LIMIT`), answers crisis language locally, and calls Gemini. `mode: "visit_summary"` writes the post-visit note into `visits.ai_summary`; chat requests get the last 5 visits, streak and weather as context. Input checks live in `ai/input.ts` (tested). Client side: `features/ai/` (`ai_safety.dart` duplicates crisis detection for offline fallback; `ai_consent_repository.dart`). See `docs/ai-assistant-changes.md`.
- `greeting-clip/`: ElevenLabs TTS for the user's first name in Home greetings (`NameClip` caches it); JSON error bodies; bundled MP3s in `assets/audio/` work without it.
- `route/`: verifies the JWT, checks the coordinates and mode (`route/input.ts`, tested; walking/cycling, at most 100 km), takes the daily per-user limit (`consume_route_quota` from `supabase/routes.sql`, `ROUTE_DAILY_LIMIT`, fails closed), then calls Google `computeRoutes` with the `GOOGLE_ROUTES_KEY` secret and returns Google's JSON unchanged. Errors are JSON `{code, error}`; the app maps codes to messages in `google_routes_service.dart`.
- `delete-account/`: removes the user's Storage folders and deletes the auth user; every table row goes with it via `ON DELETE CASCADE`.

**Offline-first pattern:** `core/offline/offline_database.dart` is a single SQLite DB (`ecowell.db`, versioned with `onUpgrade` migrations) with three tables:
- `cache_entries`: JSON snapshots of server responses, accessed through `JsonCache` (`core/offline/json_cache.dart`, keys come from `CacheKeys`). Repositories write after a successful fetch and fall back to the cache when the network call fails. `clearPersonal()` runs on sign-out.
- `offline_visits`: visits recorded offline (`OfflineVisitStore`). New local ids are UUIDs and become the server row id, so `VisitSyncService` can retry an upload without creating a second visit (insert, pre-answers, then the `finish_visit` RPC).
- `offline_runs`: Quick Run checkpoints and finished runs (`RunStore`), synced by `RunSyncService`.
Both queue stores use `OfflineTable`. Personal columns (cache JSON, PSS-4 answers, run paths) are encrypted with AES-256-GCM by `LocalCipher` (`core/offline/local_cipher.dart`, key in flutter_secure_storage); values without the `enc1:` prefix are older plain rows and are read as-is. Sync triggers come from `core/offline/connectivity_service.dart`, app resume, and post-finish. Likes, comments, and other social writes are online-only.

**Location:** `GeofenceService` (`features/geofence/`) watches position as an Android foreground service and emits enter/exit events for green-space boundaries. It saves battery far from every place (`GeofencePower.saving`) and is precise near a place, during a visit, or while something calls `holdPrecise()`. geolocator on Android keeps one position stream and ignores a later caller's settings, so nothing calls `getPositionStream` except `LocationHub` (`core/services/location_hub.dart`): the geofence, `RunRecorder` and the navigation screen each take a `LocationLease` with their own `LocationDemand`, and the hub runs the GPS at the strictest one (they also `holdPrecise()` so arrival detection stays precise). The directions screen's "facing" cone comes from the compass (`flutter_compass`, rules in `core/utils/heading.dart`); while the camera follows, the dot and cone are a Flutter overlay at the camera target (`UserPuck`, and `CompassPuck` on Quick Run, both in `shared/widgets/user_puck.dart`), not a map marker, so they cannot shake. Where the directions dot goes is decided by `RouteDot` (`navigation/domain/route_dot.dart`, tested with simulated GPS in `test/route_dot_test.dart`): it smooths fixes, uses `OffRouteTracker` for on/off the route, moves the dot forward between fixes only after Start and while really moving (`core/utils/motion.dart`, shared with Quick Run), ignores small GPS wander while standing, and corrects in both directions. Debug builds show a GPS readout on the directions map. Quick Run passes every fix through `PositionFilter` (`core/utils/position_filter.dart`, a constant-velocity Kalman filter): the camera follows the smoothed position, the path stores smoothed points, and a point is added only when it is at least `max(5 m, accuracy)` from the last one and the filter says the user is moving (`RunRecorder.isMoving`), so GPS drift while standing adds no distance. Walking and cycling directions use the Google Routes API through the `route` Edge Function (`GoogleRoutesService` in `features/navigation/`); the app never holds the Google key and routes to the place's own coordinates (or the pin the user drags). Weather comes from Open-Meteo. Release updates check GitHub Releases for `Zeachy25/EcoWellV1` (`features/announcements/data/release_update_service.dart`).

**Reminders:** `features/reminders/`: `reminder_rules.dart` (pure, tested) decides the daily, streak and follow-up reminders from visit history and quiet hours; `ReminderScheduler` schedules them with `zonedSchedule` in Asia/Manila time. It reschedules when the shell opens, after a visit and when Settings change, and cancels on sign-out.

**State:** Riverpod (`flutter_riverpod` 3.x). Repositories are exposed as `Provider`s, data as `FutureProvider`/`autoDispose`. Mutations refresh data with `ref.invalidate(...)` (e.g. `activeVisitProvider` after a visit starts, finishes, or is cancelled). There are no global mutable variables (`homeSearchQuery` in `home_search_bar.dart` is the one exception left). Screens that show posts use the `PostActions` mixin (`community/presentation/post_actions.dart`) for like, comments, share, delete and report.

**Theme:** `core/theme.dart` builds the light and dark themes; `themeModeProvider` (`core/theme/theme_mode.dart`) holds the System/Light/Dark choice, saved in shared_preferences and loaded in `main()` before the first frame. Read page, card, border and text colours from `colorScheme` or `context.eco` (`core/theme/eco_colors.dart`), not fixed `AppColors` light values; `AppColors` constants are for brand colours on fills and gradients (green text and icons use `context.eco.accent`). Screens without an `AppBar` whose top is always dark or light wrap their `Scaffold` in `StatusBarStyle` (`core/theme/status_bar.dart`). Migration progress is Phase 11 in the fix plan.

**Conventions:** log with `logDebug()` (`core/logger.dart`; prints only in debug builds), never `print`/`debugPrint`. Read `ref` before an `await` and check `mounted` after it. Stress Reduction Score labels come from `StressBand` (`features/visit/domain/stress_band.dart`, the paper's Table 2).

## Planning docs

- `EcoWell Fix Plan.md`: the phased cleanup plan with each item ticked (☑ done, ◐ partly, ☐ open) and notes on how it was done. Check it before larger changes.
- `docs/SCAN_REPORT.md`: the read-only scan the plan was checked against (Nov 28, 2026).
- `PLAN.md`: the original product/architecture plan.
