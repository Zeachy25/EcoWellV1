# EcoWell scan report

Read-only scan of commit `7bf7b9f` ("voice change") on `main`, Nov 28, 2026. Nothing in the repo was changed during the scan. `docs/FIX_PLAN.md` does not exist; the plan checked in section 11 is `EcoWell Fix Plan.md` at the repo root.

## 1. Repo state

- Branch `main`, 17 commits. HEAD is `7bf7b9f voice change` (Nov 28 12:22 +0800). No commits after it.
- Last 10 commits: 7bf7b9f voice change, de32c6b UI enhancement/loading screen/streak, 8fda7fc UI enhancement/function, ddab76e Update sql/api, ee53ee3 Share, d41bcd9 AI icon/image viewer/fix top bar, 6e542b8 AI Ass., f21e1be myday screen, ff4adce pub, 6f6da63 Weather/location enhance.
- No tracked file is modified. Untracked at scan time, and the only things newer than 7bf7b9f: `CLAUDE.md`, `EcoWell Fix Plan.md`, `supabase/schema.sql` (0 bytes).

## 2. Structure

| Folder | Files | Lines |
|---|---|---|
| core | 21 | 1,285 |
| features/activities | 11 | 2,210 |
| features/ai | 7 | 1,570 |
| features/announcements | 4 | 1,763 |
| features/auth | 10 | 1,587 |
| features/community | 24 | 7,410 |
| features/dashboard | 4 | 1,034 |
| features/explore | 1 | 541 |
| features/geofence | 2 | 218 |
| features/home | 10 | 2,388 |
| features/map | 9 | 1,647 |
| features/navigation | 5 | 1,755 |
| features/onboarding | 2 | 417 |
| features/runs | 9 | 2,007 |
| features/shell | 1 | 698 |
| features/visit | 11 | 3,453 |
| features/weather | 5 | 1,338 |
| shared | 13 | 1,661 |

**15 largest Dart files:**

| File | Lines |
|---|---|
| features/visit/presentation/streak_popup.dart | 2,042 |
| features/home/presentation/home_screen.dart | 1,547 |
| features/navigation/presentation/navigation_screen.dart | 1,158 |
| features/announcements/presentation/announcement_bell.dart | 1,063 |
| features/community/presentation/user_profile_screen.dart | 921 |
| features/dashboard/presentation/dashboard_screen.dart | 799 |
| features/map/presentation/location_details_view.dart | 763 |
| features/runs/presentation/record_run_screen.dart | 757 |
| features/weather/presentation/weather_forecast_screen.dart | 699 |
| features/shell/presentation/main_shell.dart | 698 |
| features/ai/presentation/ai_chat_screen.dart | 697 |
| features/community/presentation/my_day_media_picker_screen.dart | 641 |
| shared/widgets/async_ui/app_skeletons.dart | 640 |
| features/community/data/community_repository.dart | 558 |
| features/community/presentation/post_card.dart | 551 |

**Routes in `lib/core/router.dart`:** /splash, /onboarding, /login, /register, /forgot-password, /verify-email, /reset-code, /reset-password, /legal, /complete-profile, /home, /ai, /weather, /location/:id, /post/new, /post/:id, /u/:id, /run, /runs, /activities/:type, /activity, /navigate, /visit

## 3. Dependencies

- 22 direct dependencies. All are imported somewhere except `cupertino_icons` (pubspec.yaml:33): there is no `CupertinoIcons` or `cupertino.dart` import in lib/.
- Behind by a major version:
  - share_plus 11.1.0 → 13.3.1
  - package_info_plus 9.0.1 → 10.2.2
  - connectivity_plus 6.1.5 → 7.3.2
  - go_router 17.5.0 → 18.1.4
  - cached_network_image 3.4.1 → 4.0.7
  - flutter_local_notifications 22.2.0 → 23.0.4 (pinned to an exact version at pubspec.yaml:43)
- Behind by a minor version: flutter_riverpod 3.3.2 → 3.5.0, geolocator 14.0.2 → 14.1.2, app_links 7.0.0 → 7.2.2.

## 4. Dead code

Files that `lib/main.dart` can't reach (all four suspects confirmed):

- lib/features/home/data/favorite_places.dart:7: `FavoritePlaces` has no references.
- lib/features/home/presentation/streak_banner.dart:13: `StreakBanner` has no references.
- lib/shared/widgets/google_sign_in_button.dart:6: `GoogleSignInButton` has no references.
- lib/shared/widgets/placeholder_screen.dart:4: `PlaceholderScreen` has no references.

Unused classes:

- lib/shared/widgets/async_ui/app_skeletons.dart:8: `HomeSkeleton`.
- lib/shared/widgets/async_ui/app_skeletons.dart:564: `LocationDetailSkeleton`.
- lib/shared/widgets/ecowell_logo.dart:66: `EcoWellLogo`. The file is still imported by splash_screen.dart:9 and home_screen.dart:13 for its other widget, so keep the file.

Unused methods:

- lib/core/offline/json_cache.dart:49: `updatedAt`
- lib/core/utils/responsive.dart:25: `topPadding`
- lib/core/utils/responsive.dart:72: `bottomNavClearance`
- lib/features/activities/presentation/activity_support.dart:40: `playFile`
- lib/features/navigation/data/ors_routing_service.dart:45: `walkingRoute`

## 5. Duplicate code

The requested pairs:

- comments_sheet.dart (275 lines) vs place_comments_sheet.dart (279): 85% of lines match. Same widget, different repository.
- reset_code_screen.dart vs verify_email_screen.dart: 74% match.
- login_screen.dart vs register_screen.dart: 59% match (89 lines).
- run_store.dart (115) vs offline_visit_store.dart (166): 31 shared lines. They share the `active` and `remove` pattern but have different APIs. Low payoff.

Other near-duplicates:

- post_detail_screen.dart ↔ explore_screen.dart: 61%.
- post_detail_screen.dart ↔ user_profile_screen.dart: 54%.
- user_profile_screen.dart ↔ explore_screen.dart: 111 shared lines.
- complete_profile_screen.dart ↔ register_screen.dart: 50%. Both contain the same birthdate picker (complete_profile_screen.dart:37, register_screen.dart:42).
- home_screen.dart ↔ streak_banner.dart: 44%. The dead banner's code was copied into Home.

## 6. Secrets and security

Key values are not reproduced in this report.

- lib/core/ors_config.dart:6: OpenRouteService API key, hardcoded and tracked. In history for 10 commits; the remote is github.com/Zeachy25/EcoWellV1.
- android/app/src/main/AndroidManifest.xml:33: Google Maps Android API key, tracked. This key always ships in the APK, so the fix is restricting it, not hiding it.
- lib/core/config.dart:10: Supabase publishable key. It is meant to be in the client.
- supabase/config.toml:102 and others: `env(...)` references only, no literal secrets.
- No service-role keys, JWTs, `sb_secret_` keys, GitHub tokens, private keys or password literals in lib/, android/, supabase/, docs/ or the root .md files.
- `android/key.properties` and the keystore are not tracked. android/.gitignore ignores `key.properties`, `*.jks` and `*.keystore`, and the keystore is stored outside the repo.
- android/build/reports/problems/problems-report.html: build output is tracked. The root `/build/` ignore rule does not cover `android/build`.

## 7. Code health counts

- `print(`: 0. `debugPrint(`: 130.
- `catch (_)`: 21. Most in community_repository.dart (4), activity_support.dart (3), home_screen.dart (2), suggested_users_section.dart (2).
- `Color(0x…)` outside core/theme: 177. Most in streak_popup.dart (70), login_screen.dart (22), register_screen.dart (14).
- `withOpacity`: 7, all in features/activities/presentation.

`setState` after `await` with no `mounted` check (each confirmed by hand):

- lib/features/visit/presentation/visit_flow_screen.dart:141 (the `await` at :135 comes after the mounted check at :132)
- lib/features/community/presentation/comments_sheet.dart:105
- lib/features/community/presentation/place_comments_sheet.dart:109
- lib/features/community/presentation/edit_profile_sheet.dart:96
- lib/features/announcements/presentation/release_update_dialog.dart:114
- lib/features/auth/presentation/register_screen.dart:49
- lib/features/auth/presentation/complete_profile_screen.dart:44
- lib/features/community/presentation/my_day_media_picker_screen.dart:196

Resources that aren't disposed:

- lib/core/offline/connectivity_service.dart:31: the `onConnectivityChanged.listen` subscription is never stored or cancelled. After `dispose()` (:55) closes the controller, `refresh()` can still call `_controller.add` and throw.
- Every controller, timer and subscription in a StatefulWidget is disposed or cancelled. The timers in map_screen.dart:59/61 and record_run_screen.dart:68 are short one-shots that are guarded by a mounted check or only complete a completer.

## 8. Supabase

**Files:** ai.sql, announcements.sql, place_social.sql, post_shares.sql, replace_green_spaces.sql, runs.sql, user_posts.sql, user_profile.sql, schema.sql (empty), config.toml, .gitignore, functions/ai/index.ts, functions/greeting-clip/{index.ts, deno.json, .npmrc}.

**Tables created (6), all with RLS enabled:**

- chat_messages, ai_usage (ai.sql:15, :38)
- announcements (announcements.sql:4)
- place_likes, place_comments (place_social.sql:9, :39)
- runs (runs.sql:11)

**Functions:**

- consume_ai_quota, refund_ai_quota (ai.sql:67, :97): granted to service_role only, revoked from public, anon and authenticated.
- get_place_social (place_social.sql:75).
- feed_post_json, get_feed, get_user_posts, share_post_to_feed, share_place_to_feed (post_shares.sql:18, :99, :133, :153, :195). feed_post_json is revoked from all client roles.
- get_green_spaces (replace_green_spaces.sql:9): granted to anon and authenticated (:42).
- get_following_profiles, get_user_posts (user_posts.sql:12, :31).
- get_profile (user_profile.sql:63).

**RLS policies:**

- chat_messages, ai_usage: select own (ai.sql:51, :56).
- announcements: read published (announcements.sql:24).
- place_likes, place_comments: select / insert own / delete own (place_social.sql:19–65).
- runs: select / insert / delete own (runs.sql:30–42). No update policy, which is fine because sync only inserts.
- storage.objects for the avatars and covers buckets: read / insert own / update own / delete own (user_profile.sql:28–49).

**Grants:** select on chat_messages and ai_usage (ai.sql:60–61) and announcements (announcements.sql:21). Execute grants as listed above.

**Used by Dart but not created in any SQL file:**

- Tables and views: profiles (only altered), green_spaces, visits, assessments, posts, post_likes, post_comments, post_reports, follows, my_days, my_day_views, activities, activity_logs, public_profiles, visit_summaries.
- RPCs: finish_visit, get_dashboard, get_post, get_my_day_items, create_post, get_comments, get_suggested_users.
- Storage: the `post-media` bucket (community_repository.dart:16) and its policies.

**Checks:**

- `get_user_posts` is defined twice: user_posts.sql:31 (invoker rights) and post_shares.sql:133 (`security definer`, different JSON shape). Whichever script runs last wins.
- Every `security definer` function sets `search_path = public`. get_green_spaces uses invoker rights and sets no search_path, which is acceptable.
- post_shares.sql:129: `get_feed` has a lower bound on `p_limit` but no upper cap.

## 9. Edge functions

**ai**

- Auth: JWT checked in code (index.ts:304–317), and `verify_jwt = true` (config.toml:425).
- Input validation: `message` is type-checked, trimmed and capped at 2,000 characters (:326–336). `nearby` is capped at 5 items of 100 characters (:130).
- Timeout: 25 s abort on the Gemini call (:242).
- Per-user limit: `consume_ai_quota` (:368), refunded on failure (:432).
- Response: JSON with CORS headers (:122).
- Gap: the crisis branch (:343) stores messages before the quota check, so crisis-keyword messages bypass the daily limit.

**greeting-clip**

- Auth: checked in code, but `getUser()` is called without the token (index.ts:13), and `verify_jwt = false` (config.toml:429).
- Input validation: letters only, at most 30 characters (:17–19).
- Timeout: none on the ElevenLabs fetch (:30).
- Per-user limit: none, and every call is billed.
- Method check: none.
- Response: `application/octet-stream` (:47). Errors are plain text.
- deno.json:3–4 imports `functions-js` and `@supabase/server`, which are unused. index.ts:1 imports `jsr:@supabase/supabase-js` directly.

## 10. Tests and analyzer

**`flutter analyze`: 14 issues.**

- 3 errors, all in test/activity_audio_test.dart (:23, :29, :42). The test uses `faceChest`, `feetLegs` and `hearing`, which no longer exist.
- 11 infos: 7 `withOpacity`, 3 unnecessary underscores, 1 missing braces (breathing_step_view.dart:110).

**`flutter test`: 69 passed, 3 failed.**

- test/activity_audio_test.dart does not compile.
- test/streak_popup_test.dart:44 "a full week switches the unit to WEEK".
- test/streak_popup_test.dart "shows the streak count and day unit".

**No tests:** router, GeofenceService, VisitSyncService, RunSyncService, RunRecorder, NameClip, OfflineVisitStore, ConnectivityService, deep_links. JsonCache is covered only by test/following_cache_test.dart.

## 11. Plan check (`EcoWell Fix Plan.md`)

| Item | Status | Evidence |
|---|---|---|
| Phase 0 baseline | Still needed | No docs/baseline-*.txt or docs/smoke-test.md. Results match the recorded baseline (14 issues; 69 pass, 3 fail). |
| 1.1 ORS key server-side | Still needed | ors_config.dart:6. Used at destination_geocoder.dart:57 and ors_routing_service.dart:132. No `functions/route`. |
| 1.2 Restrict Maps key | Can't check from the repo | Cloud Console setting. Key at AndroidManifest.xml:33. |
| 1.3 Clean Git history | Still needed | Still 17 commits. ors_config.dart is in 10 of them. No `.env.example`. |
| 1.4 One get_user_posts, anon grant, RLS | Still needed | user_posts.sql:31 and post_shares.sql:133. anon grant at replace_green_spaces.sql:42. |
| 1.5 greeting-clip limit and cache | Still needed | No counter or Storage cache in index.ts. verify_jwt false at config.toml:429. |
| Phase 2 schema export | Still needed | schema.sql is 0 bytes. No `supabase/migrations/`. |
| 3.1 visit_flow mounted check | Still needed (lines changed) | Now visit_flow_screen.dart:135–141, not 132–139. |
| 3.2 Duplicate visit on crash | Still needed | Insert without a client id at visit_sync_service.dart:68; attach at :74. |
| 3.3 Router `extra` and consume in redirect | Still needed | Consume at router.dart:84. `/location/:id` needs `extra` (:137). |
| 3.4 Run outlier filter | Still needed | Only an accuracy filter at run_recorder.dart:202. No max-speed check. |
| 3.5 Network timeouts | Still needed (partly done) | Timeouts exist at activity_repository.dart:23, ai_repository.dart:44/77, announcement_repository.dart:172. None on ORS or the other RPCs. |
| 3.6 21 `catch (_)` | Still needed | Count is still 21. |
| 3.7 Spoken name | Still needed | Silent `data is! Uint8List` return at name_clip.dart:60. `_ensuredKey` set before success at home_screen.dart:403. 5 s wait at :161. clearPersonal (json_cache.dart:66) does not delete `name_<uid>.mp3`. |
| 3.8 Audio match by id | Still needed | activity_audio.dart:49 (`arm`), :79 (`hear`); audio_assets.dart:43 (`in`). No `audio` key in activity_models.dart. |
| 3.9 Audio file names | Still needed | Names still contain spaces and commas, e.g. `assets/audio/face,chesst.mp3`. |
| 3.10 Fix tests, dart fix | Still needed | See section 10. |
| Phase 4: 4 files, 3 classes | Still needed | See section 4. All confirmed unreferenced. |
| Phase 4: 8 unused audio files | Still needed | All 8 confirmed unreferenced in lib/. |
| Phase 4: unused packages | Still needed | `cupertino_icons` (pubspec.yaml:33). |
| Phase 4: audioplayers and path_provider used | Already done | Imported in activity_support.dart and name_clip.dart. |
| Phase 5 items 1–5 | Still needed | See section 5. |
| Phase 5 item 6 (community_models) | Not checked | — |
| 6.1 Global mutable state | Still needed | main_shell.dart:33, deep_links.dart:3, auth_flags.dart:4. Global `appRouter` at router.dart:68. |
| 6.2 Split large files | Still needed | Line counts match the plan exactly. |
| 6.3 Logging (130 calls) | Still needed | Still 130 `debugPrint`. |
| 6.4 Theme (177 colours, 7 `withOpacity`) | Still needed | Counts match. |
| 6.5 Stricter lints | Still needed | analysis_options.yaml has no extra rules. |
| 7.1 Adaptive geofence | Still needed | geofence_service.dart:65–67 uses high accuracy, distance filter 0, 5 s interval. Spaces loaded once at :57. |
| 7.2, 7.3 Lists and providers | Still needed | 20 `ListView(`, 6 `shrinkWrap: true`, 47 `ref.invalidate`, 9 `autoDispose`. All match the plan. |
| Phase 8 tests | Still needed | See section 10. |
| Phase 9 hygiene | Still needed | EcoWell_V9docx.docx (5.8 MB) is tracked. Images 22 MB, audio 8.1 MB. pubspec.yaml:2 still says "A new Flutter project." |
| Phase 10 | Still needed | No `pdf` package, /settings route, `zonedSchedule`, ai_consent, sqlcipher or delete-account function. `crisisResources` used only in AI chat. legal.dart:59 says "encrypted in transit". |

## Things the fix plan missed

- lib/core/offline/connectivity_service.dart:31: the connectivity subscription is never cancelled, so `_controller.add` can run after `dispose()` closes the controller (:55).
- Seven unguarded `setState` calls after `await` that 3.1 doesn't cover: comments_sheet.dart:105, place_comments_sheet.dart:109, edit_profile_sheet.dart:96, release_update_dialog.dart:114, register_screen.dart:49, complete_profile_screen.dart:44, my_day_media_picker_screen.dart:196.
- supabase/functions/ai/index.ts:343: crisis messages are stored before the quota check, so they bypass the daily limit.
- supabase/post_shares.sql:129: `get_feed` has no upper cap on `p_limit`.
- Phase 2's missing-object list leaves out these RPCs: get_dashboard, get_post, get_my_day_items, create_post, get_comments, get_suggested_users.
- Phase 2 also leaves out the `post-media` storage bucket and its policies (community_repository.dart:16).
- Phase 2's missing-table list leaves out post_likes, post_comments, post_reports, my_day_views, activities, activity_logs, public_profiles, visit_summaries.
- supabase/functions/greeting-clip/deno.json:3–4 imports unused packages, while index.ts:1 imports a different supabase-js. The function has no HTTP method check.
- Four unused images in assets/images/: `Cheerful Leaf Sprite Mascot.png`, `logo.png`, `streak fire.png`, `streak.png`. Phase 4 lists only audio files by name.
- Five unused methods: json_cache.dart:49 `updatedAt`, responsive.dart:25 `topPadding`, responsive.dart:72 `bottomNavClearance`, activity_support.dart:40 `playFile`, ors_routing_service.dart:45 `walkingRoute`.
- android/build/reports/problems/problems-report.html: build output is tracked. `.gitignore` only covers `/build/`.
- Packages behind by a major version: share_plus, package_info_plus, connectivity_plus, go_router, cached_network_image, flutter_local_notifications (exact pin at pubspec.yaml:43). The plan has no dependency-update step.
- More near-duplicates: register_screen.dart and complete_profile_screen.dart share the birthdate picker (complete_profile_screen.dart:37, register_screen.dart:42), and home_screen.dart contains a copy of the dead streak_banner.dart.
- The plan refers to `docs/FIX_PLAN.md`, but the file is `EcoWell Fix Plan.md` at the root and is not committed. CLAUDE.md and the empty schema.sql were not committed at scan time either.
