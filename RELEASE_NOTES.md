# EcoWell 1.1.0 (Build 6)

## What's new

- **Settings:** A new Settings page (Home top bar > Settings) lets you change your password, choose reminders and quiet hours, turn AI features on or off, read the privacy policy, find help lines, see the app version, log out, and delete your account.
- **Reminders:** EcoWell can remind you around the time you usually visit, tell you when your streak would end tonight, and check in gently the day after a visit where your stress went up. No reminders arrive during your quiet hours.
- **Visit notes from the AI coach:** After a visit, the coach writes a short note about how it went and one idea for next time. The coach also knows your recent visits, streak and weather when you chat.
- **AI is your choice:** Sending chat and visit data to the AI service is now optional. You can allow it when you sign up or later in Settings, and turning it off stops all AI requests.
- **Export your summary:** Dashboard > Export summary (PDF) creates a summary of your visits, stress scores and quiet ratings that you can share, for example with a healthcare provider.
- **Help when stress is high:** If your stress score is high after a visit, the result screen shows free, confidential help lines. Tap a number to call it. The same list is in Settings and the Profile menu ("Need help now").
- **What your score means:** The result screen now names your Stress Reduction Score, from "Substantial improvement" to "Notable decline".
- **Trends:** The Dashboard shows your average stress reduction this week and this month, compared with the week and month before.
- **Delete your account:** Settings > Delete account removes your account and everything linked to it: visits, scores, runs, posts, comments, stories and photos.

## Improvements

- Better battery life: location tracking relaxes when you are far from every green space and becomes precise again as you get close, during a visit, a Quick Run or directions.
- Quick Run ignores GPS jumps, so distances are more accurate.
- Your saved stress answers, run routes and offline data are encrypted on your phone.
- Activity voice guidance now matches the right step ("Warm up" no longer plays the arms clip).
- The spoken name in the Home greeting is retried if it could not be created, and it is removed from the phone when you log out.
- Requests that hang on a poor connection now stop and show a message instead of loading forever.
- Visits recorded offline can no longer be uploaded twice.
- Opening a place from a link works even without loading the map first.
- Smaller app download: images were compressed.

## Before installing (for the developers)

Run `supabase/privacy_ai.sql` and deploy the `ai`, `greeting-clip` and `delete-account` Edge Functions first (see `supabase/README.md`). Without them, Settings cannot save AI consent, visit notes do not appear, and account deletion fails.

# EcoWell 1.0.0 (Build 5)

## What's new

- **AI wellness coach:** A draggable floating bubble on every main tab opens a full chat with an AI companion for stress, sleep, motivation, and green-space suggestions. Replies are brief by default, and breathing or grounding suggestions can launch the existing animated activities. It includes saved history, offline fallback replies, daily usage limits, and crisis hotline guidance.
- **Explore location details:** Tap a location card to view its photo, address, category, description, Quiet Score, and recent community comments.
- **Check in at the right place:** Starting a check-in now checks your location. If you have arrived, you can begin the assessment; otherwise, EcoWell opens walking directions and lets you start check-in when you arrive.
- **Live weather and forecasts:** The Home weather card uses current weather data and opens a screen with hourly conditions, a 7-day forecast, and nearby green spaces.
- **Offline place counts:** Home can show saved location likes and comment counts without a connection. Likes and comments still require internet access.
- **Improved notifications:** Updated the announcement list and detail views, added a mark-all-as-read action, and kept read status separate for each account on a shared device.

## Notes

- Location access is needed to check whether you have arrived and to provide walking directions.
- Weather, community comments, and social actions may need an internet connection to refresh or update.
- The AI coach requires the `ai` Edge Function, the `supabase/ai.sql` schema, and a `GEMINI_API_KEY` secret. Local fallback suggestions appear when the service is unavailable. AI replies are wellness guidance, not medical care.
