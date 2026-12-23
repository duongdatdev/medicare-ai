# DACN Clinic

A clinic appointment, examination, insurance billing, and payment app. The repository contains a NestJS API, a Flutter client, and a separate FastAPI image and symptom service.

## Requirements

- Node.js 24 and npm
- PostgreSQL 16 or later
- Flutter 3.47 or later
- Python 3.10 or later
- The original Swin V2 checkpoint for image inference and a Gemini API key for symptom analysis

## Start locally

1. Start the local PostgreSQL container with `docker compose up -d postgres`. Set `DB_USER`, `DB_PASSWORD`, `DB_NAME`, or `DB_PORT` in the repository-root environment when you need different local credentials.
2. In `backend/`, copy `.env.example` to `.env`, set the database connection, `JWT_SECRET`, and bootstrap admin credentials. Bootstrap credentials must be at least 12 characters. The first API startup creates the admin only when both bootstrap values are configured.
3. Install and start the API from `backend/` with `npm ci` and `npm run start:dev`. TypeORM runs checked-in migrations at startup. Database synchronization is disabled.
4. In `ai_service/`, create a virtual environment, install `requirements.txt`, and copy `.env.example` to `.env`. Set `MODEL_PTH` to the supplied Swin V2 checkpoint and configure `GEMINI_API_KEY` for symptom chat. Start the service with `uvicorn ai_service.app:app --host 0.0.0.0 --port 8000` from the repository root.
5. In the repository root, run `flutter pub get` and `flutter run`. Android defaults to `http://10.0.2.2:3000` and other platforms default to `http://localhost:3000`. For a hosted API, create an ignored `api.local.json` at the project root containing `{"API_BASE":"https://api.example.com"}`. Run `flutter run --dart-define-from-file=api.local.json` or `flutter build apk --release --dart-define-from-file=api.local.json`. Only put the public API URL in that file.

The bank demo tools read SSH settings from the ignored `tool/clinic.local.json`, for example `{"HostName":"user@server.example.com","KeyPath":"C:/Users/example/.ssh/id_ed25519","SandboxAccountNo":"0123456789"}`. Keep tokens and private keys out of source control.

The API serves Swagger UI at `http://localhost:3000/api`, health at `/`, and image uploads under `/uploads/`. Configure SePay and VietQR receiving details using the backend environment variables before using real payments. The webhook can be exercised with a simulated request during development.

## Android release builds

For a hosted API, create the ignored local `api.local.json` with an HTTPS `API_BASE`,
then run the release helper from the repository root:

```powershell
pwsh -NoProfile -File tool/android/build-release.ps1
```

The helper builds the release APK and prints its SHA-256. The equivalent direct
command is `flutter build apk --release --dart-define-from-file=api.local.json`.
**Do not add `--no-pub` to the release build** after running `flutter pub get`
or tests: Flutter must regenerate Android plugin tooling in release mode to
exclude dev-only plugins such as `integration_test`. Otherwise the generated
registrant can reference an Android class missing from the release classpath.
Do not remove integration tests or manually edit the generated registrant.

Output: `build/app/outputs/flutter-apk/app-release.apk`.
## iOS build (GitHub Actions)

Open the **Actions → Build iOS IPA** workflow and choose **Run workflow** on the
`main` branch, or push a change to the Flutter/iOS app on `main`. The workflow
builds the release for physical arm64 iPhones on a hosted macOS runner using
Flutter 3.47.5 and the public HTTPS clinic API.

Download the `Clinic-iOS-unsigned` artifact from the successful workflow run.
It contains `Clinic-unsigned.ipa` and its SHA-256 checksum. This is an **unsigned**
IPA, not an App Store/TestFlight release. It must be signed with a valid Apple
development/distribution identity before installing on an iPhone. No Apple
certificates, provisioning profiles, or API credentials are embedded in CI.

The equivalent local macOS release build is:

```bash
flutter build ios --release --no-codesign --dart-define=API_BASE=https://clinic-api.duongdatdev.click
```

## Checks

```powershell
cd backend
npm ci
npm run build
npm test
npm run test:smoke
cd ..
flutter analyze
flutter test
python -m pytest ai_service/test_service.py -q
```

The AI route tests run without model weights or a Gemini key. Those files are local runtime assets and must not be committed. Keep all credentials in ignored `.env` files.

## Reconstructed history

The commit dates in this rewrite are reconstructed sequencing dates from October 20 through November 10, 2026. They record the staged rewrite timeline and do not claim to be the original timestamps of the DACN source changes. Commit messages follow Conventional Commits, and the history stays attributable to the current repository author.

## Offline appointments and cloud synchronization

- Sign in online once and allow the initial lists (appointments, doctors, news) to load.
- The app stores encrypted list data and booking requests in SQLite, with an account-scoped key held in Android Keystore / iOS Keychain.
- With connectivity unavailable, previously loaded data remains viewable. A booking can be queued for a desired time; **Chờ đồng bộ** is not a confirmed appointment.
- Restart the app while offline to verify the request persists. Reconnect while the app is open (or reopen it); it retries the queue using the same request UUID. The API checks current availability and records a booking at most once. A rejected slot requires choosing another time.
- Account switching does not expose or sync another account's queue. Payment, clinical report submission and other server-only actions still require network access.
- The backend uses the existing PostgreSQL deployment and migration `1761000000000-AddAppointmentClientRequest`. No Firebase or Supabase service is required by this implementation.