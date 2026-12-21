# LOGD: Defect log (TSPi)

TutorIQ · TMA3084 Group 25 iPapaya

**Type codes (TSPi):** 10 Documentation · 20 Syntax · 30 Build/Package · 40 Assignment ·
50 Interface · 60 Checking · 70 Data · 80 Function · 90 System · 100 Environment

**Phases:** REQ Requirements · DES Design · CODE Code · UT Unit test (automated tests) ·
ST System test (on the phone) · AT Acceptance test (client)

| No. | Date | Type | Injected | Removed | Fix time | Fix ref | Found by |
|-----|------|------|----------|---------|----------|---------|----------|
| D-01 | 2026-12-22 | 50 Interface | CODE | ST | ~20 min | `b9e87f6`, branch `fix/profile-buttons` | Iqbal, on Xiaomi 14T |
| D-02 | 2026-12-22 | 50 Interface | CODE | ST | ~10 min | branch `feature/chatbot` (`functions/src/index.ts`) | Iqbal, on Xiaomi 14T |
| D-03 | 2026-12-22 | 90 System | DES | ST | ~70 min | branch `feature/chatbot` (`functions/src/gemini.ts`) | Iqbal, on Xiaomi 14T |

## D-01: Upload and Add entry buttons missing; "Files" and "Progress" titles vertical

- **Requirement:** FR-13 (learning materials), FR-15 (progress notes), on the student profile.
- **What happened:** On the student profile, the Materials tab showed no **Upload** button,
  so the tutor could not add materials. The **Add entry** button on the Progress tab was
  also missing. The section titles "Files" and "Progress" were drawn one letter per line
  (vertical).
- **Steps to reproduce:** Log in as tutor → Students → open any student → tap the
  **Materials** tab (or **Progress**).
- **Expected:** "Files" on the left and an **Upload** pill button on the right
  (same for "Progress" and **Add entry**).
- **Root cause:** The app theme (`app_theme.dart`) gives every filled button a full-width
  minimum size (`Size.fromHeight(52)`), which is right for buttons like "Call" or
  "Sign in". These two buttons sit in a Row next to a title, so each tried to be as wide
  as the screen. The button was pushed off the right edge and the title was squeezed to
  one letter wide.
- **Why the tests missed it:** The widget tests built the screens with Flutter's default
  theme, not the app theme, so the layout looked fine in tests.
- **Fix:** Added `AppTheme.compactPill` (a small pill style) and used it for the Upload and
  Add entry buttons. The materials and progress tests now use the real app theme
  (`AppTheme.light`), and a new check makes sure Upload sits beside "Files" and the title
  is horizontal.
- **Status:** Fixed. Automated tests pass (204). Re-test on the phone pending.
- **AI assistance:** Fixed with Claude Code; reviewed and tested by Iqbal (also record in LOGAI).

## D-02: Chatbot always says "not available right now"

- **Requirement:** FR-AI-01, FR-AI-02 (AI chatbot), first test after deploying `aiProxy`.
- **What happened:** Every question in the Chatbot tab showed "The assistant is not available
  right now. Please try again."
- **Steps to reproduce:** Log in as tutor → Chatbot → tap "Who hasn't paid this month?".
- **Expected:** An answer listing the unpaid students.
- **Root cause:** The function log showed Gemini refusing every request with HTTP 400:
  "Thinking level MINIMAL is not supported for this model". `aiProxy` asked
  `gemini-3.8-flash` for the `MINIMAL` thinking level (chosen for speed), which this
  model does not accept. Login, the tutor check and the Gemini key all worked.
- **Why the tests missed it:** The function tests fake Gemini (no key in CI), so the real
  model's settings are only checked after deploying.
- **Fix:** Changed the thinking level to `LOW`, the fastest level the model accepts, and
  redeployed.
- **Status:** Fixed and re-tested on the phone (22 Dec 2026): the chatbot answers.
- **AI assistance:** Found from the function logs and fixed with Claude Code; tested by Iqbal
  (also record in LOGAI).

## D-03: Chatbot still "not available" after D-02 was fixed

- **Requirement:** FR-AI-01, FR-AI-02, NFR-AI-02 (answer time).
- **What happened:** After the D-02 fix was deployed, questions still showed "The assistant
  is not available right now".
- **Root cause:** The function log showed Gemini answering HTTP 503: "This model is
  currently experiencing high demand". `gemini-3.8-flash` was overloaded on Google's side,
  and the design used a single model with no backup, so any Google outage became an app
  error. (A first guess, that thinking used up the answer length limit, was wrong: the log
  tool had crashed before showing the 503 lines.)
- **Why the tests missed it:** The tests fake Gemini; overload only happens on the real service.
- **Investigation:** A first fix added backup models, but the app then said "took too long":
  the busy model took up to 7 s to answer 503, and the backup never answered within the
  8-second limit. A timing test with a dummy question (no student data) showed
  `gemini-3.8-flash` and `gemini-3.6-flash` both busy (503), `gemini-3.5-flash-lite`
  answering correctly in about 1.8 s, and `gemini-2.5-flash-lite` retired (404).
- **Fix:** `aiProxy` now uses `gemini-3.5-flash-lite` as the main model, with
  `gemini-3.6-flash` and `gemini-3.8-flash` as backups when a model answers 503, 429 or 404,
  all within the 8-second limit. The custom thinking level was removed (the default was
  faster for Flash-Lite: 1.8 s vs 4 s). If every model is busy, the app shows "The assistant
  is busy" instead of "not available". Each reply is logged with model, time and finish
  reason (no question or answer text). New unit tests cover the fallback.
- **Status:** Fixed and re-tested on the phone (22 Dec 2026): the chatbot answers.
- **AI assistance:** Found from the function logs and fixed with Claude Code; tested by Iqbal
  (also record in LOGAI).

