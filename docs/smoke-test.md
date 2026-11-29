# EcoWell smoke test

Run this on a real Android phone before merging any phase branch into `main`. GPS, the geofence, the foreground notification and offline mode do not behave the same on an emulator.

Build: `flutter build apk --debug` (or `flutter run -d <device-id>`). Write the date, branch and commit at the top of each run, then mark every step Pass or Fail. For each Fail, write one line saying what happened.

| # | Step | Expected result | Pass / Fail |
|---|---|---|---|
| 1 | Sign up with a new email address. Enter the code from the verification email. | The account is created, the code is accepted, and the app opens Complete Profile or Home. | |
| 2 | Log out, then log in with the same account. | Home opens with your name in the greeting and your streak shown. | |
| 3 | Open the Map tab. Allow location when asked. | Green spaces appear as markers, and your position is shown. | |
| 4 | Open a place and start a check-in. If you are not at the place, use the walking directions. | The PSS-4 "before" questions open. If you are away from the place, a walking route is shown instead. | |
| 5 | Finish the visit: answer the "after" questions and the quiet rating. | The result screen shows the Stress Reduction Score. The streak on Home updates. | |
| 6 | Start a Quick Run and walk about 100 m. Lock the screen for a minute, then stop the run. | The distance and time keep counting while the screen is locked. The run appears in run history. | |
| 7 | Create a post in Explore with a photo and a caption. | The post appears in the feed with the photo. | |
| 8 | Open the AI coach bubble and send "Hi". | A short reply arrives within a few seconds. | |
| 9 | Turn on airplane mode. Start and finish a visit. | The offline strip is shown. The result screen says the visit will sync when you are back online. | |
| 10 | Turn airplane mode off and wait about 30 seconds. | The offline visit appears in your visit history and on the dashboard. | |
| 11 | Settings → Appearance → Theme: pick Dark, then Light. Close the app fully and open it again after each choice. | The theme changes at once. After a restart the app opens straight in the chosen theme, with no flash of the other one. | |
| 12 | Pick System default. Switch the phone's dark mode on and off in Android settings. | The app follows the phone each time without a restart. | |
| 13 | In Dark mode, open Home, Dashboard, a place's details, a visit result, the streak popup, Explore (feed, a profile, My Day), the AI coach, Announcements, Weather, a Quick Run and Settings. Log out and look at Login and Register. | Every card, text and icon is readable. No white card shows dark-mode text on it. Green text and icons are easy to read. The status bar icons are visible. | |

## Results

| Date | Branch | Commit | Failed steps |
|---|---|---|---|
| | | | |
