# Koach · Be the best version of you

Koach is an AI gym coach for people who train without an in-person coach. It plans each workout from
your history, muscle recovery and goals using a science-based planner skill, lets you refine the plan in
conversation, guides you set by set (warm-ups, supersets, rest timers, cool-down), reviews every session,
and carries what it learned into the next plan. All data stays on your phone; only AI calls go out, to the
provider you choose, with your own API key.

Plan and roadmap: https://claude.ai/artifact/NS3ZBqTfr44HUZaBtnbPLm

## Coach skills

The planner's knowledge lives in [`docs/skills`](docs/skills):

- `workout-planner.md`: volume, frequency, effort, tempo, rest, techniques, progression, blocks and deloads, recovery.
- `exercise-library.md`: about 105 exercises with primary and secondary muscle tags across 33 regions, plus joint-safety rules.

The app compiles them into `Koach/Skills/PlannerSkill.swift` and `Koach/Models/ExerciseCatalogData.swift`.
After editing either markdown file, regenerate with:

```
python3 docs/skills/gen_skill.py Koach/Skills/PlannerSkill.swift
python3 docs/skills/gen_catalog.py Koach/Models/ExerciseCatalogData.swift
```

## Run it

1. Open `Koach.xcodeproj` in Xcode 26 or newer (minimum iOS 26).
2. Select the **Koach** target → **Signing & Capabilities** → pick your Team. If Xcode says the bundle
   ID is taken, change `app.koach.ios` to something like `com.<yourname>.koach`.
3. Plug in your iPhone (or pick a simulator) and press Run.
4. In the app: Today → gear icon → choose a provider, paste your API key, tap **Connect and load models**
   and pick a vision-capable model.

## Install with TestFlight (no Mac needed)

The `TestFlight` GitHub workflow signs the app on GitHub's Macs with Apple's cloud signing and uploads
it to App Store Connect. One-time setup, about 15 minutes:

1. **Register the bundle ID.** [developer.apple.com/account](https://developer.apple.com/account) →
   Certificates, IDs & Profiles → Identifiers → **+** → App IDs → App. Choose an explicit Bundle ID such as
   `com.yourname.koach`. Leave capabilities as they are.
2. **Create the app.** [App Store Connect](https://appstoreconnect.apple.com) → Apps → **+** → New App.
   Platform iOS, name `Koach` (if taken, try `Koach: AI Gym Coach`), pick the bundle ID from step 1,
   any SKU (e.g. `koach-1`), Full Access.
3. **Create an API key.** App Store Connect → Users and Access → Integrations → App Store Connect API →
   Team Keys → **+**. Name it `GitHub`, access **Admin** (needed for cloud signing). Download the `.p8`
   file (you can only download it once) and note the **Key ID** and the **Issuer ID** shown above the list.
4. **Find your Team ID.** developer.apple.com/account → Membership details → Team ID (10 characters).
5. **Add them to GitHub.** This repo → Settings → Secrets and variables → Actions.
   - Secrets tab, **New repository secret** for each: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`,
     and `ASC_KEY_P8` (open the `.p8` in a text editor and paste everything, including the BEGIN and END lines).
   - Variables tab, **New repository variable**: `BUNDLE_ID` = your bundle ID from step 1.
6. **Run it.** Actions → TestFlight → Run workflow (it also runs on every push to `main`). The build shows
   up in App Store Connect → TestFlight after Apple processes it, usually 5 to 20 minutes.
7. **Install.** App Store Connect → your app → TestFlight → Internal Testing → **+** to create a group,
   add yourself. Install the TestFlight app on your iPhone and tap Install on Koach.

Never paste the `.p8` key or its contents into chats or issues; it only belongs in GitHub Secrets.

## What's in the app (from the Setmate MVP, extended for Koach Phase 1)

| Tab | What it does |
| --- | --- |
| Today | Today's locked session, week streak, macros left, body check-in with optional photo, AI weekly report to share |
| Plan | 8-day strip; the planner skill builds the day from your history, per-muscle weekly sets and readiness, carry-forward notes, block week and check-ins; every plan is checked (library ids, max 10% load jump, no fatigued muscles, fits your time) and sent back to the AI once to fix problems; refine it in chat, then accept it with a date (reminder an hour before). Offline template fallback |
| Muscles (Me tab) | Koach's own front and back muscle map and rotatable 3D body, coloured by weekly sets, recovery or 4-week share; tap a muscle for its sets, last trained and best exercises; 4-week balance with most and least trained muscles. The map also shows on each plan, live during the workout and in the summary. See [`docs/anatomy`](docs/anatomy) |
| Muscle balance | Weekly sets per muscle (primary 1, secondary 0.5) against the target band, with ready / recovering / fatigued status |
| Train | Live session: warm-up and working sets with suggested weights you accept or override, supersets that alternate exercises and rest after the round, auto-scroll to the next set, progress ring, failure flag, tempo strip (e.g. 3-1-1-0), last-time numbers, rest timer with notification, superset-aware rest, rotating motivation, form cues and safety notes, AI tip per set, Ask coach chat |
| Cool down | Guided stretches for the muscles you trained: steps, posture checks, hold timer, demo video link, AI session review (summary, PRs and carry-forward notes for the next plan) |
| Food | Log by text or photo (AI estimates calories and macros), manual entry, daily rings, AI meal plan for the rest of the day, 14-day eating insights |
| Me · Progress | e1RM per lift, weekly volume, hard sets per muscle vs the 10-set line, personal bests, history with share as text or image card |
| Me · Body | Regular checks (daily check-in, weekly measurements, monthly photos) with due status, latest stats with change vs last and since start, trends, start-vs-now photo compare, recovery chart, AI body assessment that also updates the coach's notes about you |
| Me · Profile | Everything a coach knows: about you, goal and target date, schedule, training background and current lifts, favourite and avoided exercises, injuries and medical notes, sleep and stress, diet, allergies, supplements, check schedule, nutrition targets, and the coach's running notes |

Reminders: 30 minutes before each training session, a 9 PM "plan tomorrow" nudge, a daily morning check-in, weekly measurements and monthly progress photos.

## AI providers

All AI calls go through the `AIProvider` protocol (`Koach/AI/AIProvider.swift`):

- **OpenAI** (default): Chat Completions with JSON mode and image input.
- **Anthropic (Claude)**: Messages API.
- **OpenAI-compatible**: any service with an OpenAI-style `/chat/completions`, e.g. Gemini
  (`https://generativelanguage.googleapis.com/v1beta/openai`), OpenRouter, or a local Ollama server.

The key lives in the Keychain on the device. Nothing goes to any server other than the provider you pick.
Photos are downscaled to 1024 px before they are stored or sent.

## Code map

```
Koach/
  App/        KoachApp.swift   tabs, onboarding, SwiftData container
  Models/     Models.swift       WorkoutSession, ExerciseEntry, SetEntry, BodyCheckIn, BodyMeasurement, FoodEntry, UserProfile
  AI/         AIProvider.swift   provider protocol, OpenAI-compatible + Anthropic, settings
              CoachService.swift prompts and structured JSON replies (plan, food, summaries)
              Keychain.swift
  Features/   Today, Plan, Train, Stretch, Food, Me (Progress, Body, Profile), CheckIn, Settings views
  Shared/     Theme.swift (Liquid Glass cards on iOS 26+), Library.swift (offline templates, stretches),
              Sharing.swift (WhatsApp text, image card, notifications)
```

## Next (phase 2)

HealthKit sync, Apple Watch companion, Live Activity rest timer, progress photo compare, muscle recovery
map, warm-up and plate calculators, widgets.
