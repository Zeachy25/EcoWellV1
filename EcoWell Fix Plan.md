# EcoWell Fix Plan

EcoWellV1 · based on the static analysis of Nov 28, 2026, updated for commit 7bf7b9f (voice change) · work top to bottom, tick each box as you finish it

## How to use this plan

The plan has 11 phases (0 to 10). Each phase has a goal, concrete tasks with file paths, and a "done when" check. Do the phases in order, because later phases depend on earlier ones (for example, delete dead code before merging duplicates, and add tests before big refactors).

**Rules for every phase**

- Make one Git branch per phase (names are given below) and merge it into `main` only when its "done when" check passes.
- Run `flutter analyze` and `flutter test` before every merge. Nothing is merged with new warnings or failing tests.
- Commit in small steps, one logical fix per commit, for example `fix(visit): re-check mounted before setState`.
- Test on a real Android phone for anything that touches GPS, the geofence, the foreground notification, or offline mode. The emulator is not enough.

**Effort legend:** S = under 1 hour, M = 1 to 3 hours, L = half a day or more.

## Phase 0 · Baseline (branch: `chore/baseline`)

**Goal:** know the true starting state before changing anything, because the earlier analysis was static only.

- ☑ (S) Run `flutter pub get`, then `flutter analyze`. Save the full output as `docs/baseline-analyze.txt`.
- ☑ (S) Run `flutter test`. Save the output as `docs/baseline-test.txt`. Note which tests fail, if any.
- ☑ (S) Run `dart fix --dry-run` and `flutter pub outdated`. Note the results but do not apply anything yet. Both are saved in `docs/baseline-fixes-outdated.txt`. `dart fix` proposes only 4 fixes (3 unnecessary underscores, 1 missing braces). It does not fix the 7 `withOpacity` calls, so change those by hand in 3.10.
- ◐ (S) Build once with `flutter build apk --debug` and confirm it installs and signs in. The build succeeded on Nov 28, 2026 (`build/app/outputs/flutter-apk/app-debug.apk`). Installing it and signing in on the phone is still to do.
- ☑ (S) Write a one-page smoke-test checklist in `docs/smoke-test.md`: sign up, log in, open Map, start a check-in, finish a visit, start a Quick Run, post to Explore, ask the AI coach, go offline and finish a visit, come back online.

**Baseline result (Nov 28, 2026):** `flutter analyze` found 14 issues: 3 errors, all in `test/activity_audio_test.dart`, and 11 style hints, all in the activities folder (7 `withOpacity`, 3 unnecessary underscores, 1 missing braces). Nothing else in `lib/` has an analyzer issue. `flutter test` passed 69 tests and failed 3: one test file does not compile, and two streak popup tests expect labels the app no longer shows. Fixes are in 3.10.

**Done when:** you have the baseline files committed and the smoke test passes on your phone (or the failures are written down).

## Phase 1 · Security (branch: `fix/security`) — do this first

**Goal:** no secret in the repo or APK that can cost you money or be abused.

### 1.1 Move the routing key server-side (L)

The key in `lib/core/ors_config.dart` is in a public repo and would also be extractable from the APK, so rotating it alone is not enough.

Changed Dec 4, 2026: the openrouteservice API (`api.heigit.org`) stopped accepting connections, so directions now use the Google Routes API only, behind the Edge Function. openrouteservice and the Pelias destination lookup were removed from the app.

- ◐ Delete the old openrouteservice key in its dashboard (it is in Git history and must be treated as leaked). The app no longer uses it.
- ☑ Create `supabase/functions/route/index.ts` on the `ai` pattern: verifies the JWT, checks the body (`route/input.ts`, Deno tests), calls Google `computeRoutes`, returns Google's JSON.
- ☐ Store the key as a secret: `supabase secrets set GOOGLE_ROUTES_KEY=...` (Routes API only, daily cap in Google Cloud), apply `supabase/routes.sql`, deploy `route`.
- ☑ In the app, `GoogleRoutesService` calls `supabase.functions.invoke('route', ...)`; `DirectionsService`, `OrsRoutingService`, `DestinationGeocoder` and the ORS credit line are gone.
- ☑ Delete `lib/core/ors_config.dart` (and `google_routes_config.dart`).
- ☑ Daily per-user limit: `consume_route_quota` (`ROUTE_DAILY_LIMIT`, default 150), refunded when Google fails.

### 1.2 Restrict the Google Maps key (S)

- ☐ Google Cloud Console > Credentials > the Maps key > Application restrictions: Android apps.
- ☐ Add package name `aar.ecowell.app` and the SHA-1 of your release keystore (and your debug SHA-1 while developing).
- ☐ API restrictions: allow only "Maps SDK for Android" (and any other Maps API you actually use).

### 1.3 Clean the leaked key out of Git (S to M)

The repo has 17 commits, and the old key is in every commit since it was added, so deleting the file is not enough. After rotating the key, either rewrite history with git filter-repo (remove the key file from all commits) and force-push, or start a fresh repository.

- ☐ After the key is rotated and removed from the code, create a fresh repository (or force-push a new orphan commit) so the old key is no longer in history.
- ☐ Add a `.env.example` or README section that explains how secrets are supplied (`--dart-define` for build-time values, Supabase secrets for server-side values).

### 1.4 Review the database security functions (M)

- ☐ Decide on purpose whether posts are public to all signed-in users or only visible to followers.
- ☐ Keep exactly one `get_user_posts` function. Today there are two (`supabase/user_posts.sql` uses invoker rights and respects RLS; `supabase/post_shares.sql` uses `security definer` and returns any user's 50 newest posts to any signed-in user). Delete the other definition.
- ☐ Confirm `get_green_spaces` being granted to `anon` is intended (it lets signed-out users read places).
- ☐ After Phase 2 exports the full schema, check that every table has `enable row level security` and at least one policy.

### 1.5 Limit the greeting-clip function (M)

The new function `supabase/functions/greeting-clip/index.ts` lets any signed-in user trigger an ElevenLabs call with any name and has no limit, so one account can use up your credits.

- ☐ Add a daily per-user counter (like the AI quota) and return 429 when it is exceeded.
- ☐ Cache by name: store each generated clip in Supabase Storage under the lowercase name and serve it from there on later requests.
- ☐ Keep `verify_jwt = false` in `supabase/config.toml` only while the function checks the user itself, as it does now.

**Done when:** a search of the repo for the old keys finds nothing, routing still works through the new Edge Function, and the Maps key is restricted.

## Phase 2 · Make the database reproducible (branch: `chore/schema-export`)

**Goal:** anyone (including you after a mistake) can rebuild the Supabase project from the repo.

Only 6 tables currently have `create table` in `supabase/`. Missing: profiles, green spaces, visits, assessments, posts, follows, stories, and anything else the app reads.

- ☐ (S) Install the Supabase CLI and link the project: `supabase login`, then `supabase link --project-ref <your-ref>`.
- ☐ (S) Run `supabase db pull` (creates a migration with the current schema) or `supabase db dump --schema public -f supabase/schema.sql`.
- ☐ (M) Move your loose SQL files into `supabase/migrations/` with timestamped names, in the order they should run. Add a short `supabase/README.md` that states the order.
- ☐ (M) Open the exported schema and check each table for RLS and policies. Send me any table that has none and I will review it.
- ☐ (S) Test the result: create a new empty Supabase project, apply the migrations, and confirm the app can sign up and load places.

**Done when:** a brand new Supabase project built only from the repo runs the app.

## Phase 3 · Correctness bugs (branch: `fix/bugs`)

**Goal:** remove the known real bugs and risks.

### 3.1 `visit_flow_screen.dart` setState after await (S)

- ☑ Around lines 132 to 139: after `final pending = await ...find(_visit!.id)` add `if (!mounted) return;` before `ref.invalidate(...)` and `setState(...)`.
- ☑ Search the file for any other `await` followed by `setState` or `context` use. Done: `_submitRating` and `_cancelVisit` now read their providers before the first `await`, so the visit is still closed (geofence, Home, dashboard) if the user leaves the screen while it saves. The same missing `mounted` check was also fixed in comments_sheet.dart, place_comments_sheet.dart, edit_profile_sheet.dart, release_update_dialog.dart, register_screen.dart, complete_profile_screen.dart, and my_day_media_picker_screen.dart.

### 3.2 Duplicate visit on a crash during sync (M)

In `visit_sync_service.dart`, if the app dies after the `visits` insert but before `attachServerId`, the next sync inserts a second visit.

- ☑ Use the local visit id as the server row id (insert with the client-generated uuid), or use an upsert on a unique key. Done: new local visit ids are UUIDs (`core/utils/uuid.dart`), and the row is created with that id as "insert unless it exists". Visits queued by an older app version (`local-...` ids) still get a server id the old way. Needs the `visits.id` column to accept a client-supplied uuid; check this in Phase 2.
- ☐ Add a test for this case (see Phase 8; it needs a fake Supabase client).

### 3.3 Router (M)

In `lib/core/router.dart`:

- ◐ Make `/location/:id` load the place by id (use the green spaces provider or a repository call) instead of relying on `extra`. Do the same for `/visit` and `/navigate` if feasible. Done for `/location/:id` (`LocationByIdScreen`, which works offline from the cached list). `/visit` and `/navigate` have no id in their path, so they keep the guard.
- ☑ Move `consumePendingDeepLink()` out of `redirect`. A redirect should only decide where to go, not change state. Consume the link after login completes instead. Done: `GoRouterRefreshStream` opens it on the `signedIn` event when the user is on a sign-in page. The splash screen still opens it on a cold start.
- ☐ Test the flows: logged out opening a shared post link, password recovery link, and opening a place with no `extra`.

### 3.4 Run recorder outlier filter (M)

- ☑ In `run_recorder.dart`, ignore a new point when the speed implied by the distance and time since the previous point is above a sensible maximum (for example 12 m/s for running, higher if you support cycling).
- ☐ Walk or run a short route and compare the distance with another app.

### 3.5 Network timeouts (M)

- ◐ Search for every call to ORS and Supabase functions or RPCs. Add `.timeout(...)` (10 to 15 seconds) and show a friendly error with a retry button. Done: every Supabase request now goes through `core/network/timeout_client.dart` (15 s; 45 s for Edge Functions; 2 min for Storage). The ORS calls already had 20 s and 8 s timeouts. Still to do: check each screen shows a retry button when its request fails.

### 3.6 Silent failures (M)

- ☑ Find all 21 `catch (_)` blocks (`grep -rn "catch (_)" lib`). For each one decide: log it, show the user a message, or confirm that ignoring is intentional and add a comment saying why.

### 3.7 Fix the missing spoken name in the greeting (L)

Symptom: the app says "Good morning" and "Welcome (back) to EcoWell" but never the user's name. Every failure in `name_clip.dart` and `home_screen.dart` is swallowed (a `debugPrint` or an empty `catch (_) {}`), so the real cause is hidden. Do these in order:

- ☐ (S) Find the real error. Run `flutter run`, open Home, and look for "Name clip not created:" in the console. Then open Supabase Dashboard > Edge Functions > greeting-clip > Logs and read the status of each call.
- ☐ (S) Match the status to the cause:
  - 404: the function is not deployed. Run `supabase functions deploy greeting-clip`.
  - 503 "Not configured": the secrets `ELEVENLABS_API_KEY` or `ELEVENLABS_VOICE_ID` are missing in this Supabase project. Run `supabase secrets set` for both, then redeploy.
  - 502 "TTS failed": ElevenLabs refused the request, and the function log shows `ElevenLabs error` with its status. 401 means a wrong key or a key without Text to Speech permission. 402 or 403 means your plan cannot use that voice through the API (library voices need a paid plan; use a voice from your own voices or a premade one). 429 means a quota or concurrency limit.
  - 400: the first name failed the letters-only check (for example "J.R." or a name that starts with a symbol).
  - 401: the user's session token was rejected.
- ☑ (M) Make failures visible. In `NameClip._ensure`, log the status and the type of `res.data` when the response is not usable, because the `data is! Uint8List` check currently returns with no message. Accept a `List<int>` by converting it with `Uint8List.fromList`. Keep the function's `application/octet-stream` content type, since other types may be decoded as text.
- ☐ (S) Test the timing. The first time, no clip exists, and the function cold start plus the ElevenLabs call can take longer than the 5 seconds `_speakGreeting` waits, so that first greeting has no name by design. Open Home, wait 20 seconds, send the app to the background for more than 5 seconds (`_kGreetAfterAway` is 5 seconds), and come back. If the name is still silent after that, the clip is not being created, so go back to the logs.
- ☑ (M) Add a retry. `_ensuredKey` in `home_screen.dart` is set before the call, so a failed attempt is not tried again until the next launch. Set it only after success and retry with a short delay. Done: retries after 30 s, then 2 min, at most 3 attempts per launch.
- ☑ (S) Improve the sound. The text sent to ElevenLabs is the bare name. Try the name followed by a comma (for example "Reyan,") so it flows between the two bundled clips.
- ◐ (M) Harden the function: pass the token to `getUser(token)` as the `ai` function does, add a timeout of about 15 seconds to the ElevenLabs fetch, and return a short JSON error body so the app can log a clear reason. The code is done; redeploy it with `supabase functions deploy greeting-clip`.
- ☑ (S) On sign-out, delete `name_<uid>.mp3` and its cache entry, so a user's name recording is not left on a shared phone.

### 3.8 Match audio by id, not by title words (M)

`activity_audio.dart` and `AudioAssets.breathForLabel` choose a clip by checking whether the step title contains words such as `arm`, `hear`, `leg`, `see`, `feel`, or `in`. "Warm up" matches `arm` and plays the hands and arms clip, "Heart rate" matches `hear`, and `in` sits inside many labels. The activities come from your database.

- ☑ Add an optional `audio` key (for example `hands_arms`) to each step in the database JSON and read it in `ActivityStep.fromJson`. The code reads it for steps and breath phases (ids are in `AudioAssets.byKey`). Adding the key to the rows in the `activities` table is still to do.
- ☑ Map that key to the asset with an exact lookup. Keep the title matching only as a fallback, and make it match whole words.
- ☑ Add tests: "Warm up", "Heart rate", and "Pause" must return no clip.

### 3.9 Audio file names (S)

- ☑ Rename the audio files to lowercase snake\_case with no spaces or commas (for example `mornig.mp3` to `morning_greeting.mp3`) and update `audio_assets.dart`.
- ☑ Delete the 8 unused audio files listed in Phase 4 first, so you rename fewer files.

### 3.10 Fix the baseline test and lint results (S)

These come from the Phase 0 run. The app code is correct; the tests are out of date.

- ☑ Replace `test/activity_audio_test.dart` with the corrected file. It used `faceChest`, `feetLegs`, and `hearing`, which were renamed to `faceandJaw`, `feetandLegs`, and `hear` when the voice clips changed. It also adds the two "Warm up" and "Heart rate" cases from 3.8, marked `skip` until that bug is fixed. Since 3.8 is fixed, they run without `skip`.
- ☑ Replace `test/streak_popup_test.dart` with the corrected file. The popup now says "day streak" or "week streak" instead of DAY or WEEK, and a 7-day streak shows as "1" with "7 days in a row" underneath.
- ☑ Run `dart fix --apply`, then `flutter analyze` again. It should fix the 7 `withOpacity` calls, the 3 unnecessary underscores, and the missing braces. Check any `withOpacity` it leaves and change it by hand to `withValues(alpha: ...)`. `dart fix` fixed only the underscores and braces; all 7 `withOpacity` calls were changed by hand. `flutter analyze` now reports no issues.
- ☑ Run `flutter test` again. Expected result: all tests pass, with 1 skipped. Result on Nov 28: 90 passed, 0 skipped (`flutter test -j 1`; the parallel run stalls on this machine).

**Done when:** each item is fixed, the smoke test still passes, and the new cases are covered by tests where listed.

## Phase 4 · Delete dead code (branch: `chore/dead-code`)

**Goal:** remove what nothing uses, so later phases touch less code.

- ☑ (S) Delete `lib/features/home/data/favorite_places.dart`.
- ☑ (S) Delete `lib/features/home/presentation/streak_banner.dart`.
- ☑ (S) Delete `lib/shared/widgets/google_sign_in_button.dart`.
- ☑ (S) Delete `lib/shared/widgets/placeholder_screen.dart`.
- ☑ (S) Remove the unused classes `HomeSkeleton`, `LocationDetailSkeleton`, and `EcoWellLogo` (and their files if they become empty). The unused methods `JsonCache.updatedAt`, `Responsive.topPadding`, `Responsive.bottomNavClearance`, `ActivitySupport.playFile` and `OrsRoutingService.walkingRoute` were removed too.
- ☑ (S) Before each delete, run `grep -rn "<ClassName>" lib test` to confirm nothing references it.
- ☑ (S) Run `flutter analyze` to find newly unused imports and remove them.
- ☑ (M) Remove unused assets: list files in `assets/` and search the code and `pubspec.yaml` for each name. Delete the ones with no match. Done: the 4 unused images (`Cheerful Leaf Sprite Mascot.png`, `logo.png`, `streak fire.png`, `streak.png`) were deleted.
- ☑ (S) Remove unused packages from `pubspec.yaml` (check each dependency is imported somewhere) and run `flutter pub get`. Checked: every package is used. `cupertino_icons` looked unused but is needed by Flutter's own Cupertino widgets (the release build warned without it), so it stays, with a comment in pubspec.yaml.

* ☑ (S) Delete the 8 audio files that nothing references (2.8 MB): `Breathing Excercise_Complate.mp3`, `Full greetings.mp3`, `completed.mp3`, `face,chesst.mp3`, `feet legs.mp3`, `hands, shoulders.mp3`, `hearing.mp3`, and `hips,stomach.mp3`. Check each one with `grep -rF "<file name>" lib` before deleting. Done in 3.9.
* ☑ (S) The voice update already removed `flutter_tts`. Confirm that both new packages, `audioplayers` and `path_provider`, are used.

**Done when:** the app builds, analyze is clean of unused-code warnings, and the smoke test passes.

## Phase 5 · Merge duplicated code (branch: `refactor/dedupe`)

**Goal:** one implementation per behavior. Do the items in this order, because each is safer than the next.

1. ☑ (M to L) **Comments sheets.** Merge `comments_sheet.dart` and `place_comments_sheet.dart` into one `CommentsSheet` that takes a data source (load, add, delete callbacks) as parameters. Replace both usages. Done: one sheet in `comments_sheet.dart` with a `CommentsSource`; post and place comments share it (`CommentData` interface).
2. ☑ (M) **Post rendering.** Move the repeated post layout from `explore_screen.dart`, `post_detail_screen.dart`, and `user_profile_screen.dart` into `post_card.dart` (or a small set of widgets it uses). Done differently: the layout was already shared (`PostCard`); the repeated part was the like/comment/share/delete/report logic, now one `PostActions` mixin in `post_actions.dart`.
3. ☑ (M) **Auth screens.** Extract shared widgets for `login_screen.dart` and `register_screen.dart` (form fields, Google button, layout, error banner) into `features/auth/presentation/widgets/`. Done: `authInputDecoration`, `AuthGradientButton` and the birthdate picker in `auth/presentation/widgets/auth_form_widgets.dart`.
4. ☑ (S) **Code entry screens.** Share the code input and resend timer between `verify_email_screen.dart` and `reset_code_screen.dart`. Done: both screens are thin wrappers around `EmailCodeView`.
5. ☑ (M) **SQLite queue stores.** Pull the common queue logic of `run_store.dart` and `offline_visit_store.dart` into a base class or helper. Done: shared `OfflineTable` helper in `core/offline/offline_table.dart`.
6. ☑ (S) **Model repeats.** Tidy the repeated blocks inside `community_models.dart` (shared `fromJson` helpers). Done: `_displayName`, `_str`, `_int`, `_intOrNull`, `_localTime` helpers.

For each item: move the code, keep behavior identical, run tests, and check the screens on your phone.

**Done when:** re-running a duplicate scan (or just a manual diff of the files above) shows the shared code lives in one place.

## Phase 6 · Structure and quality (branch: `refactor/structure`)

**Goal:** smaller files, one state system, one theme.

### 6.1 Replace global mutable state (M to L)

- ☑ Convert `shellTabIndex`, `pendingDeepLink`, and `passwordRecoveryActive` to Riverpod providers (or `Notifier`s). Done: `shellTabProvider`, `pendingDeepLinkProvider`, `passwordRecoveryProvider`. (`homeSearchQuery` in home_search_bar.dart is still a global ValueNotifier.)
- ☑ Make the router a provider (`final routerProvider = Provider<GoRouter>(...)`) that reads auth state, instead of a top-level global. Done: `routerProvider`; `main.dart` creates the ProviderContainer so the link listener uses the same providers.

### 6.2 Split the large files (L, do one per sitting)

- ☑ `streak_popup.dart` (2,042 lines) into the popup, the flame painter, and the week widgets, each in its own file. Done: 391-line main file plus `streak_flame.dart`, `streak_week.dart`, `streak_start_lost_popups.dart`, `streak_celebration.dart` (`part` files).
- ◐ `home_screen.dart` (1,547 lines) into section widgets (greeting, streak, weather, recommendations). Partly: header and places moved to `home_header.dart` and `home_places.dart`; `home_screen.dart` is still 683 lines because `_HomeScreenState` itself is ~625.
- ◐ `navigation_screen.dart` (1,158 lines) into map layer, route logic, and arrival UI. Partly: panels moved to `navigation_panels.dart`; the state class keeps the file at ~930 lines.
- ◐ `announcement_bell.dart` (1,063 lines): find out why a bell needs this much code and split or simplify it. Partly: the list sheet moved to `announcement_list.dart`; 603 lines remain.
- ◐ `user_profile_screen.dart` (921 lines) into header, tabs, and post grid. Partly: small widgets moved out and post actions shared; ~720 lines remain. Splitting the four big State classes needs mixins and a phone check, so it is left for a later pass.
- Target: no screen file over about 400 lines.

### 6.3 Logging (S)

- ☑ Create `lib/core/logger.dart` with a function that prints only when `kDebugMode` is true.
- ☑ Replace the 130 `print` and `debugPrint` calls with it. Done: `logDebug` everywhere (it prints only in debug builds; `debugPrint` also printed in release).

### 6.4 Theme cleanup (M)

- ☐ Move the 177 hardcoded `Color(0x...)` values outside `core/theme` into `app_colors.dart` (or the `ThemeData`), and reference them by name. Not done: each colour needs a name and a visual check on the phone.
- ☑ Replace the 7 `withOpacity(...)` calls with `withValues(alpha: ...)`. Done in 3.10.

### 6.5 Stricter lints (S)

- ☑ In `analysis_options.yaml`, add rules such as `unawaited_futures`, `avoid_catches_without_on_clauses`, and `directives_ordering`. Done: `unawaited_futures` and `directives_ordering` on; `avoid_catches_without_on_clauses` off with the reason written in the file (128 deliberate catch-all blocks).
- ☑ Fix what they report, or turn a rule off with a reason if it is too noisy. `flutter analyze`: no issues. One real bug found: Profile log out did not wait for sign-out.

**Done when:** no screen file is over the target size, there are no global notifiers, and `flutter analyze` reports zero issues.

## Phase 7 · Battery and performance (branch: `perf/battery-lists`)

**Goal:** the geofence stops draining the battery, and long lists stay smooth.

### 7.1 Adaptive geofence (L)

In `geofence_service.dart`:

- ☑ When the user is far (for example over 500 m) from every green space, use balanced accuracy, a distance filter of 25 to 50 m, and a longer interval. Done: medium accuracy, 50 m filter, 30 s interval beyond 600 m from every place.
- ☑ Switch to high accuracy and the 5-second interval only when within a set distance of a place or while a visit is open. Done: within 500 m, during a visit, on the directions screen and during a Quick Run (they share one GPS stream on Android, so they hold precise mode).
- ☑ Refresh the green spaces list periodically or when `greenSpacesProvider` changes, instead of loading it once in `start()`. Done: hourly, and whenever `greenSpacesProvider` loads a new list.
- ☑ Keep the foreground notification wording clear for the user.
- ☐ Test: leave the app running 30 minutes while walking, then check the battery stats in Android settings against the old behavior.

### 7.2 Lists (M)

- ☑ Review the 20 `ListView(` usages and the 6 `shrinkWrap: true` usages. Convert anything that can grow (feed, comments, history, notifications) to `ListView.builder` or `ListView.separated`. Done: the Explore feed builds post cards lazily; chat, comments, run history and announcements already used builders; the dashboard lists are capped.
- ☑ Remove `shrinkWrap: true` inside scroll views where a sliver (`CustomScrollView`) fits better. Reviewed: the 6 remaining are short lists in bottom sheets and skeletons, where shrinkWrap is right.

### 7.3 Provider refresh and caching (S to M)

- ◐ Review the 47 `ref.invalidate` calls. Make sure each one refreshes only what changed. Partly: not reviewed one by one.
- ☑ Add `autoDispose` to providers tied to one screen (only 9 use it today). Done for `runHistoryProvider` (it also kept the previous account's runs in memory after sign-out). The other keep-alive providers are shared on purpose.

**Done when:** battery use during a 30-minute walk is clearly lower than before, and the feed scrolls smoothly with many posts.

## Phase 8 · Tests (branch: `test/core-logic`)

**Goal:** the riskiest logic is protected before the final defense. You can start the simplest tests in Phase 3 while fixing each bug.

- ☑ **GeofenceService:** enter, exit after the dwell time, hysteresis near the edge, re-arming after leaving. Use fake `Position` values and call `_onPosition` through a test-only entry point (or expose a small method). `test/geofence_service_test.dart`, `test/geofence_power_test.dart`.
- ☑ **Router redirect rules:** logged out, logged in, password recovery, pending deep link, `/location/:id` with and without a place loaded. Rules moved into `redirectFor()`; `test/router_redirect_test.dart`.
- ☑ **VisitSyncService:** failure then retry, duplicate-key (23505) handled, crash between insert and attach (from 3.2). Use a fake store and a fake client. `test/visit_sync_service_test.dart` (fake HTTP client).
- ◐ **RunRecorder:** outlier point ignored (from 3.4), pause and resume, resume after restart. Outlier filter tested (`test/run_recorder_test.dart`); pause/resume needs the GPS plugin and is not tested.
- ◐ **AI Edge Function:** quota refund on failure and crisis-message handling (use Deno's test runner in `supabase/functions/ai/`). Input checks (crisis words, visit validation) moved to `ai/input.ts` and tested with `deno test supabase/functions`; the quota refund path is not tested.
- ☑ **Widget tests** for the merged comments sheet and the auth screens. `test/comments_sheet_test.dart`, `test/email_code_view_test.dart`.

* ☑ **Name clip:** `NameClip` with a fake client: unusable response, timeout, cache hit, and first-name extraction. `test/name_clip_test.dart` (cache hit is not covered: it needs path_provider).
* ☑ **Audio mapping:** extend the existing `test/activity_audio_test.dart` and `test/audio_assets_test.dart` with the false-positive cases from 3.8. Done in 3.8.
* ◐ **greeting-clip function:** a Deno test for an invalid name (400), missing secrets (503), and the rate limit from 1.5. Name check tested (`greeting-clip/name_test.ts`); the rate limit from 1.5 does not exist yet.

**Done when:** `flutter test` passes and each item above has at least one test.

## Phase 9 · Repo hygiene and release (branch: `chore/release-prep`)

- ☑ (S) Move `EcoWell_V9docx.docx` out of the repo root (keep it in Google Drive or `docs/` if you must). Done: no longer tracked by Git and ignored; the file is still on disk.
- ◐ (M) Compress images in `assets/` (images about 22 MB; the new audio adds 8.1 MB, so re-encode the voice clips as mono at 64 kbps). Use WebP or smaller sizes. Images: 20 MB to 2.3 MB (photos 1600 px wide, AI icons 512 px). Audio not re-encoded: needs ffmpeg.
- ☑ (S) Update `pubspec.yaml`: real description, version bump, remove boilerplate comments. Version 1.1.0+6.
- ☐ (S) Update `README.md`: how to run, how secrets are supplied, how to apply the Supabase migrations, and the architecture in a short diagram.
- ☐ (S) Update `PLAN.md` and `RELEASE_NOTES.md` to reflect what changed.
- ◐ (M) Build the release: `flutter build apk --release --obfuscate --split-debug-info=build/symbols`. Install it on a clean phone and run the whole smoke test. Keep the `build/symbols` folder safe (outside Git) so you can read crash reports. Built on Nov 28 (66.8 MB, no warnings); `build/symbols` is ignored by Git. Still to do: install on a clean phone and run the smoke test.
- ☐ (S) Tag the release: `git tag v1.0.0` and attach the APK to a GitHub release.

**Done when:** the release APK passes the full smoke test on a phone that never had a debug build installed.

## Phase 10 · Close the gaps against Chapter 3 (branch: `feat/paper-gaps`)

**Goal:** every objective, scope item, and requirement in the paper (EcoWell\_V9) is either built or honestly written as a limitation. This list comes from comparing the app with FR-01 to FR-17 and NFR-01 to NFR-08. Do Phases 0 to 4 first, then this phase.

**Decision on an admin side:** the paper defines no admin role in its requirements, so no admin portal is planned. State in Chapter 3 that the developers register and verify green spaces and review reports directly in Supabase (Table Editor or SQL). If you want a portal after the defense, build it as a separate small web app.

### Status of each requirement

| ID | Status | What is missing or to check |
| --- | --- | --- |
| FR-01 Register and log in | Built | None. |
| FR-02 GIS navigation | Built | The paper says Google Maps API. The app shows the map with Google Maps and routes with OpenRouteService. Update the paper. |
| FR-03 Geofencing | Built | Battery fix in 7.1. |
| FR-04 PSS-4 and score | Built | `finish_visit` is now in the repo (`supabase/visit_times.sql`, which also takes the real arrival and departure times). |
| FR-05 Dashboard | Built (Nov 28) | Weekly and monthly trends added (TrendsCard). Average by place type is still missing. |
| FR-06 Streak | Built | None. |
| FR-07 Quiet Score | Built | None. |
| FR-08 Weather suggestions | Built | None. |
| FR-09 Smart notifications | Built (Nov 28) | Daily, streak and follow-up reminders with quiet hours (10.5). Test on a phone. |
| FR-10 Breathing and grounding | Partly | Animations and audio exist, but no videos (10.7). |
| FR-11 AI wellness coach | Built (Nov 28) | Post-visit summaries and visit, streak and weather context (10.1). |
| FR-12 Community feed | Built | None. |
| FR-13 PDF export | Built (Nov 28) | Dashboard > Export summary (10.3). |
| FR-14 Quick Run | Built | None. |
| FR-15 Location privacy | Built | Test that tracking stops on logout, on permission off, and when the app is closed. |
| FR-16 Crisis contacts | Built (Nov 28) | Result screen, Settings and Profile (10.4). Agree the threshold with the adviser. |
| FR-17 AI consent and deleting posts | Built (Nov 28) | Optional Consent B at sign-up and in Settings (10.2). |
| NFR-04 AES-256 and Data Privacy Act | Built (Nov 28) | On-phone AES-256-GCM (10.6) and account deletion (10.9). |

### 10.1 AI post-visit summary and context-aware suggestions (L)

This is part of your general objective and scope, and it is not built. The `ai` function only sees the chat history and nearby places.

- ☑ After a visit finishes, send the visit's before and after PSS-4 scores, Stress Reduction Score, quiet rating, and weather to the `ai` function and get back a short summary. Show it on the result screen (`visit_result_view.dart`) and save it with the visit. Done: `mode: "visit_summary"` in the `ai` function, saved in `visits.ai_summary`, shown on the result screen.
- ☑ Add the user's last 5 visits (scores and places), current streak, and current weather to the chat context on the server, so suggestions use them.
- ◐ Turn suggestions into buttons that open the matching activity (breathing, grounding, body check) or a nearby place. Breathing and grounding buttons already existed; body check and nearby-place buttons are not added.
- ☑ Keep the safety rules: general guidance only, no diagnosis, no medication advice.

### 10.2 Optional Consent B for the AI service (M)

- ☑ Add a separate, unticked checkbox at sign-up and a switch in Settings for sending chat data to the AI service. Store `ai_consent_at` on the profile. Needs `supabase/privacy_ai.sql`.
- ☑ In the `ai` function, refuse requests (403) when the user has not given consent. In the app, show a card that explains and offers to turn it on.
- ☑ Make withdrawing consent stop all AI calls immediately. The server checks consent on every request.

### 10.3 PDF export of assessments and visits (M)

- ☑ Add the `pdf` package. Build the document on the phone only, when the user taps "Export summary" on the Dashboard. `image` is held below 4.6 (see pubspec.yaml).
- ☑ Contents: date range, each visit (place, date, duration), before and after PSS-4 scores, Stress Reduction Score with its Table 2 label, quiet rating, and streak.
- ☑ Share through the Android share sheet (`share_plus`), so the user chooses where it goes (for example to a healthcare provider).
- ☑ Test with 0 visits, 1 visit, and 200 visits. `test/visit_summary_pdf_test.dart`.

### 10.4 Crisis and support contacts when stress is high (S to M)

- ◐ On the visit result screen, show the same contacts card the AI chat uses (`AiSafety.crisisResources`) when the stress score is high. Agree the threshold with your adviser and write it in Chapter 3. Done with a threshold of PSS-4 after-score 12 or more, or a reduction of -4 or less (`stress_band.dart`). Still to do: agree it with the adviser and write it in Chapter 3.
- ☑ Add a permanent "Need help now" entry in Settings and on the Profile screen.
- ☑ Make the numbers tap-to-call.

### 10.5 Smart notifications (L)

- ☑ Add scheduled notifications with `flutter_local_notifications` (`zonedSchedule`) and the `timezone` package, using Asia/Manila.
- ☑ Rules based on visit history: a daily reminder around the user's usual visit time, a "your streak ends tonight" reminder when the last visit was about 20 hours ago, and a gentle suggestion the day after a visit where stress went up. `reminder_rules.dart`, tested in `test/reminder_rules_test.dart`.
- ☑ Add on/off switches and a quiet-hours setting in Settings. Cancel all reminders on logout.
- ☐ Test on a real phone with Android 13 or newer (notification permission) and with battery saver on.

### 10.6 Encryption (NFR-04) (M to L)

- ☐ Server: write in the paper that data is encrypted in transit (TLS) and at rest by the platform, and cite Supabase's security documentation for the at-rest claim.
- ☑ Phone: encrypt the local SQLite database (offline visits, run paths, cache) with `sqflite_sqlcipher`, keeping the key in `flutter_secure_storage`. If that is too heavy, encrypt only the sensitive columns with AES-256-GCM. Done with the lighter option: AES-256-GCM on the cache, PSS-4 answers and run paths (`core/offline/local_cipher.dart`).
- ☑ Update the privacy text in `lib/core/constants/legal.dart`, which says only "encrypted in transit", to match what is really done.

### 10.7 Instructional videos (FR-10) (S)

- ☐ The app uses animations and audio guidance. Either add a short video per exercise, or change FR-10 and the scope bullet in the paper to "animations and audio-guided step-by-step instructions". Changing the wording is the cheaper choice.

### 10.8 Settings screen (M)

- ☑ Add a `/settings` route reachable from the Home top bar. Include: change password, notification switches, AI consent, privacy policy and terms, Need help now, app version, log out, and delete account.

### 10.9 Delete account and data (M to L)

Your privacy text promises this, and the Data Privacy Act gives users the right to erasure.

- ☑ Create an Edge Function `delete-account`: verify the user, delete their rows (visits, assessments, runs, posts, comments, follows, stories), delete their storage files (avatar, cover, post photos), then delete the auth user with the admin API. Rows are removed by ON DELETE CASCADE from auth.users (checked in schema.json).
- ☑ In the app, show a confirmation that requires typing DELETE, then clear the local database and caches, stop the geofence, and return to the login screen. Only this account's rows are removed from the phone, so other accounts on a shared phone keep theirs.
- ☐ Test with an account that has posts, runs, and visits, and check that no rows are left.

### 10.10 Should-add items

- ☐ Block or mute a user, and report comments and profiles (only posts can be reported now).
- ◐ Evaluation support: show the app version in Settings and add a link or screen to your ISO/IEC 25010 questionnaire, so evaluators can open it from the app. Version shown; set `kEvaluationFormUrl` in `lib/core/config.dart` to show the questionnaire link.
- ◐ Dashboard trends: weekly and monthly averages and the average reduction by place type (FR-05). Weekly and monthly averages done (`TrendsCard`); by place type not done.
- ☐ Optional daily mood check-in, for days a user cannot reach a green space.

### 10.11 Fix Table 2 in the paper

- ◐ The interpretation table has rows for "-1 to -3" and "<-4", so a score of exactly -4 has no label. Change the last row to "-4 or less", and make sure the scoring function and the app use the same ranges. App done (`StressBand`: 8 or more, ..., -4 or less). Also fix in the paper: the first row says ">8" but the text says "8 or greater", and the sentence under the table describes the score as post minus pre; it is pre minus post.

**Done when:** every row in the status table above is Built, or is written in Chapter 1 as a limitation, and each Built row has a screen you can show and at least one test.

**Suggested order inside this phase:** 10.8 and 10.9 (settings and delete account), then 10.4 (crisis contacts), 10.2 and 10.1 (consent, then AI summary), 10.3 (PDF), 10.5 (notifications), 10.6 (encryption), then the rest.

## Phase 11 · Appearance and dark mode (branch: `fix/bugs`)

**Goal:** a consistent dark theme across the main app. The app follows the system setting by default, and Settings → Appearance lets the user choose System default, Light or Dark. The choice is saved on the device and survives a restart.

**Rule for all new UI:** read colours from `Theme.of(context).colorScheme` or `context.eco` (`core/theme/eco_colors.dart`). Use `AppColors` constants only for brand and accent colours that work in both modes (primaryGreen, mintGreen, forestDark, streakOrange, score colours, gradients, textOnDark). Never use a fixed light colour for a page, card, border or body text.

### 11.1 Foundation (S) ☑

- ☑ `core/theme.dart`: `buildLightTheme()` and `buildDarkTheme()` share one `_buildTheme()` (same seed, input and button styles). The light theme looks the same as before. The dark theme uses deep forest greens (`#0F1A14` background) instead of pure black.
- ☑ `core/theme/eco_colors.dart`: `EcoColors` `ThemeExtension` with light and dark values for background, surface, surfaceMuted, cardBorder, inputFill, inputBorder, the three text colours, mintLight, mintSoft, orangeLight, and a `cardShadow`. Read with `context.eco`; `context.isDarkMode` is also there. The light values are the existing `AppColors` constants.
- ☑ `core/theme/theme_mode.dart`: `ThemeModeStorage` (shared_preferences key `appearance.themeMode`; unknown or missing means system) and `themeModeProvider` (`ThemeModeController.set()` applies the mode at once, then saves). `main.dart` loads the saved mode before `runApp` and passes it in through `initialThemeModeProvider`, so the app never opens in the wrong theme. It is a device preference, so sign-out keeps it.
- ☑ `MaterialApp.router` sets `theme`, `darkTheme` and `themeMode`.
- ☑ Settings: an **Appearance** section with a Theme tile; tapping it opens a bottom sheet with System default, Light and Dark.
- ☑ Tests: `test/theme_mode_test.dart` (default, parsing, save and load, provider start value, set and persist, both themes carry the right `EcoColors`, `context.eco` follows the mode).

### 11.2 Theme-aware palette migration (L) ☑

- ☑ Replace `AppColors.{background, surface, surfaceMuted, cardBorder, inputFill, inputBorder, textPrimary, textSecondary, textTertiary, mintLight, mintSoft, orangeLight}` with `context.eco.<same>`. Done: 295 uses in 41 files. 82 enclosing `const`s removed (a bracket-matching script at each `invalid_constant` the analyzer reported); `_statusLine` (record run panels) and `_avatar` (My Day row) now take a `BuildContext`; `SkeletonStyle`, `AppLinearProgress.backgroundColor` and the share sheet's `_inputBorder` take nullable colours that fall back to `context.eco`; the weather screen's top-level colour constants are gone. Light mode looks the same, since `EcoColors.light` holds the old values.
- ☑ Remove those constants from `AppColors` (only brand and accent colours are left), so a fixed light colour no longer compiles. Their values now live only in `EcoColors.light`.
- ☑ `AppShadows.card` on cards (post card, dashboard card, skeletons) replaced with `context.eco.cardShadow` (same 6% black in light, 30% in dark).
- ☑ `AppColors.heroCardGradient` (location hero fallback) uses a mintSoft to mintLight gradient in dark mode.

### 11.3 Hard-coded colours, screen by screen (L) ◐

Rule used: keep a fixed colour when it sits on a photo, a gradient or a dark brand card (white text on the green header, weather card, active visit card, bottom nav; My Day create/picker/viewer, which are dark by design; streak flame and confetti; the white buttons on the green onboarding card). Switch to `context.eco` when it is a page or card background, a tint, or text on one.

New `EcoColors` entries (each with a light and a dark value) so screens do not branch on the mode: `greenInk`/`greenInkSoft` (the old forestDark/forestMid as text and icons), `infoLight`/`infoText`, `errorLight`/`errorText`, `warningText`, `pinkLight`.

- ☑ Shell and bottom nav: only white on the dark nav gradient; nothing to change.
- ☑ Home: header, search bar, weather card and active visit card are white on dark green, kept. Comment icon on place cards uses `greenInk`.
- ☑ Dashboard: card shadow; the ring is white on the dark score card, kept.
- ☑ Community: avatar rings, the My Day "+" ring and the round camera buttons use `surface`; chips and composer icons use `greenInkSoft`.
- ☑ Streak popups: the week card was white with theme text (unreadable in dark); now `surface`, with `surfaceMuted`/`mintLight` day circles, `inputBorder`, `cardBorder` divider and `textSecondary`.
- ☑ Activities: the lungs icon circle uses `pinkLight`.
- ☑ Auth and onboarding: page and app bar use `surface`; text, input fill and borders use the theme; the mint background circles have a dimmer dark version (light keeps the original pastel). Green titles and the Google red are kept.
- ☑ Announcements (filter chips, unread rows, icons), release dialog (titles, error box), AI chat (error banner, consent card), location details and weather titles, run status line (GPS info, weak-signal and location-off pills).
- ☑ PDF export stays light: it does not read `Theme.of` or `context.eco`.
- ☑ Green text and icons: new `EcoColors.accent` (primaryGreen in light, mintGreen in dark, so about 5.8:1 on dark cards instead of 3:1). Used for green text and icons in AI chat, announcements, share preview and sheet, dashboard (Quick Runs link, reduction values, trends), home place pins and the weather screen. Filled green buttons keep `AppColors.primaryGreen` with white text. ☐ Still to do: `map/` and `runs/` (left alone while those screens are being reworked; `map_place_views.dart` already switches green by mode).
- ☑ Status bar icons: `core/theme/status_bar.dart` (`statusBarStyle()`, `StatusBarStyle`). `MaterialApp.builder` sets a default that follows the app theme, since the Android window theme follows the phone, not the Appearance choice. Fixed light icons on Home and Dashboard (green header), My Day create and viewer, and the image viewer; fixed dark icons on the Map (the map stays light until 11.5). The run recorder uses light icons on its save screen in dark mode. AppBars set their own. Check on the phone with smoke-test step 13.

### 11.4 Checks (S) ◐

- ☑ `test/dark_mode_screens_test.dart`: onboarding, offline strip, visit result and three skeletons build in light and dark on a phone-sized screen; onboarding uses the dark surface.
- ☑ `flutter analyze` clean and `flutter test -j 1` green (192 tests; status bar and accent checks in `theme_mode_test.dart`).
- ☑ `docs/smoke-test.md` steps 11 to 13: switch and restart, follow the phone on System, and a dark-mode walk through every main screen.
- ☐ Walk every main screen in dark mode on a real phone.

### 11.5 Later (deferred)

- ☐ Dark Google Maps style (`assets/map/dark_style.json`, applied in `onMapCreated` on the map and navigation screens).
- ☐ Dark Android launch background (`res/values-night/styles.xml`) so the splash does not flash white.

**Done when:** every main screen reads well in both modes on a real phone, no page or card uses a fixed light colour, and the theme choice survives a restart.

## Suggested schedule

| When | Phases | Why this order |
| --- | --- | --- |
| Day 1 | 0, 1 | Baseline first, then close the security risks. |
| Day 2 | 2, 3 | Reproducible database, then the real bugs. |
| Day 3 | 4, 5 | Delete first so you merge less code. |
| Days 4 to 5 | 6 | The largest structural work, one file at a time. |
| Day 6 | 7 | Battery and list performance, test on the phone. |
| Day 7 | 8, 9 | Tests, hygiene, and the release build. |

If time is tight before the defense, the minimum set is Phases 0, 1, 2, 3, and 4. Those remove the risks and the dead code. Phases 5 to 9 improve quality and can be shown as "planned improvements" if needed.

## Progress tracker

- ☐ Phase 0 Baseline
- ☐ Phase 1 Security
- ☐ Phase 2 Schema export
- ☐ Phase 3 Bugs
- ☐ Phase 4 Dead code
- ☐ Phase 5 Duplicates
- ☐ Phase 6 Structure
- ☐ Phase 7 Battery and performance
- ☐ Phase 8 Tests
- ☐ Phase 9 Release

* ☐ Phase 10 Chapter 3 gaps
* ◐ Phase 11 Appearance and dark mode (11.1 to 11.3 done in code, accent for map and runs left; 11.4 phone walk-through open; maps and splash deferred)

## Things to send me

I can write the code for any task above. The most useful things you can send:

- The output of `flutter analyze` and `flutter test` from Phase 0.
- The exported schema from Phase 2, so I can check RLS on the tables I could not see.
- Any task you want drafted first, for example the `route` Edge Function, the adaptive geofence, or the merged comments sheet.

* The "Name clip not created" line from the `flutter run` console and the greeting-clip log from the Supabase dashboard, so I can name the exact cause of the silent name.
