<p align="center">
  <img src="branding/logo.png" alt="Taxi Logbuch logo" width="120">
</p>

<h1 align="center">Taxi Logbuch</h1>

<p align="center">
  A simple Flutter web app for taxi drivers: enter fares in seconds and always know what you really earn.<br>
  <b>Flutter · Dart · Firebase Auth · Cloud Firestore · Firebase Hosting · GitHub Actions</b>
</p>

<p align="center">
  👉 <a href="https://taxi-logbook-d1104.web.app">taxi-logbook-d1104.web.app</a> · free · German, English, فارسی, Türkçe, العربية
</p>

---

## What it does

Taxi drivers in Germany often work for several platforms at once (regular fares, Uber, Bolt, FREENOW)
and are paid in cash, by card, by invoice or through the platform. Taxi Logbuch answers:
*How much did I earn today, this week and this month? How much of it is cash? Which days pay best?*

## Features

**Fares (Fahrten)**
- Amount typed in cents (`2270` → `22,70 €`), so there are no rounding errors
- One-tap type: Bar, Uber, Uber Bar, Karte, Rechnung, Bolt, FREENOW (source and payment are stored separately)
- Fares without a platform are shown as **"Normal"**
- Optional tip; kilometers can be switched on in the settings
- **Car**: set Konzession + licence plate once in Profil (a known Konzession fills in its plate); every new fare is saved with it and each day shows which car was used
- Edit and soft-delete with a change history; deleted fares don't count as revenue
- Tiles for today: revenue, cash ("Davon bar"), **Uber total incl. Uber Bar**, tips

**Shifts (automatic)**
- The first fare starts a shift; a compact bar on Fahrten shows "Schicht seit … · Ende bis …"
- Fares after midnight count for the day the shift started
- After **12 h** a dialog asks the driver to stop; without OK the shift closes after 1 more hour (end = last fare)
- **11 h rest** after a shift: no automatic new shift and a warning if a fare is entered earlier
- Working hours are intentionally **not** shown

**Month & Extras**
- Monthly revenue, **working days**, average per working day, cash, Uber (incl. Uber Bar)
- List of all working days with fares, revenue and car; tap a day (or a bar in the chart) to open it
- This week vs. last week, **daily and weekly goals** with a streak
- "Deine Tipps": best weekday and best time of day from the last 90 days
- Extras: cash count (Kassensturz), costs (fuel, wash, parking, repair, other), tips per source, statistics
- Monthly PDF report

**Account & app**
- Email/password, password reset and change, account deletion, privacy policy and imprint
- Each driver sees only their own data (Firestore security rules)
- Light/dark theme, 5 languages incl. right-to-left
- Installable as a web app on iPhone and Android (in-app install guide, QR code card in `branding/`)
- Repair tool for fares that were filed under an old date

## Using the app

1. Open the link or scan the QR code (`branding/taxi-logbuch-qr-karte.png`).
2. Register with email and password.
3. Tap **"App aufs Handy holen"** to put the icon on the home screen.
4. Tap **"Fahrt erfassen"**, type the amount, choose the type, save. The shift starts automatically.

## Tech stack

| Area | Technology |
|---|---|
| UI | Flutter (Material 3), own palette (`lib/palette.dart`), translations (`lib/l10n.dart`) |
| State | `ChangeNotifier` stores: `LogbookStore` (local) and `CloudLogbookStore` (Firestore) |
| Backend | Firebase Authentication, Cloud Firestore with validating rules (`firestore.rules`) |
| Rules | Shift rules in `lib/shift_rules.dart`, revenue logic in `lib/logbook.dart` |
| CI/CD | GitHub Actions: analyze, tests, live Firebase check, web build, deploy to Firebase Hosting |

## Development

Flutter **3.35.7**:

```bash
bash tool/bootstrap.sh
flutter analyze
flutter test
flutter run -d chrome
```

Every push to `codex/initial-logbook` runs the workflow in `.github/workflows/flutter.yml`.
When all checks pass, the web build and `firestore.rules` are published to Firebase Hosting with
the repository secret `FIREBASE_SERVICE_ACCOUNT` (`tool/deploy-firebase.mjs`).
The web build uses `--pwa-strategy=none` and no-cache headers, so phones always load the newest version.

Before a public launch the operator's name, postal address and email must be filled in
`LegalConfig` in `lib/legal_screen.dart` (Impressum).

## Ideas for next steps

Kept short on purpose; the app should stay simple.

- **Quick amounts**: buttons for amounts the driver enters often (e.g. 15 €, 25 €).
- **Undo** after saving or deleting a fare.
- **Translate the help guide** into all five languages.
- **Platform commission** (Uber/Bolt %) to show what really stays.
- **Reminder** to end the shift (needs a native app for push notifications).
- **Store release** (Google Play 25 $ once, Apple 99 $/year): needs the Impressum, an Android
  Firebase app and a signing key.
- **Paid plan later** (e.g. 1.99 €/month) via Stripe on the web, if enough drivers use it.

> Personal logbook only. It does not replace a taxi meter (Fiskaltaxameter) or official records.
