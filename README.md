<p align="center">
  <img src="assets/images/clinic_logo.png" alt="Medicare AI logo" width="104">
</p>

# Medicare AI

**Cross-platform mobile clinic management and AI-assisted skin assessment.**

Medicare AI is a student capstone project connecting patients, doctors and clinic administrators in one Flutter application. It supports appointment scheduling, examination workflows, insurance-aware billing and preliminary AI health reports, with offline-first appointment access and cloud synchronization.

[![Flutter](https://img.shields.io/badge/Flutter-3.47.5-02569B?logo=flutter)](https://flutter.dev/)
[![NestJS](https://img.shields.io/badge/NestJS-11-E0234E?logo=nestjs)](https://nestjs.com/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-4169E1?logo=postgresql)](https://www.postgresql.org/)
[![FastAPI](https://img.shields.io/badge/FastAPI-Python-009688?logo=fastapi)](https://fastapi.tiangolo.com/)
[![Beta release](https://img.shields.io/badge/Release-v1.0.1--beta.1-orange)](https://github.com/duongdatdev/medicare-ai/releases/tag/v1.0.1-beta.1)
[![iOS build](https://github.com/duongdatdev/medicare-ai/actions/workflows/ios.yml/badge.svg?branch=main)](https://github.com/duongdatdev/medicare-ai/actions/workflows/ios.yml)

> **Beta / educational prototype.** AI suggestions are informational, not a medical diagnosis or substitute for professional care. Use only synthetic test data in the public demo.

[Download](#download) • [Screenshots](#screenshots) • [Features](#features) • [Architecture](#architecture) • [Local setup](#local-development) • [Offline demo](#demo-the-offline-feature) • [Build](#build-and-delivery) • [Testing](#testing)

## Download

Latest test build: **[v1.0.1-beta.1](https://github.com/duongdatdev/medicare-ai/releases/tag/v1.0.1-beta.1)**. Both packages connect to the deployed HTTPS API.

| Platform | Download | Notes |
| --- | --- | --- |
| Android | [Clinic-1.0.1.apk](https://github.com/duongdatdev/medicare-ai/releases/download/v1.0.1-beta.1/Clinic-1.0.1.apk) | Android 7.0+ (API 24); release-mode, test-signed APK |
| iOS | [Clinic-unsigned.ipa](https://github.com/duongdatdev/medicare-ai/releases/download/v1.0.1-beta.1/Clinic-unsigned.ipa) | Physical arm64 build, **unsigned**; requires signing and compatible provisioning |

The release notes include SHA-256 checksums. Android has been tested on an emulator. iOS CI built and packaged the IPA, but installation and runtime testing on a physical iPhone remain pending.

## Screenshots

Actual Android emulator captures from version 1.0.1, using synthetic demonstration accounts. Contact details and record identifiers are masked where applicable. The offline pair shows the same QA appointment before and after synchronization, not a real patient record.

| Sign in | Patient home | Book an appointment |
| :---: | :---: | :---: |
| <img src="docs/screenshots/sign-in.png" alt="Sign-in screen" width="230"> | <img src="docs/screenshots/patient-home.png" alt="Patient home and news" width="230"> | <img src="docs/screenshots/booking.png" alt="Appointment booking" width="230"> |

| Doctor | Administrator | Dark mode |
| :---: | :---: | :---: |
| <img src="docs/screenshots/doctor.png" alt="Doctor shift management" width="230"> | <img src="docs/screenshots/admin.png" alt="Admin overview" width="230"> | <img src="docs/screenshots/dark-mode.png" alt="Dark theme" width="230"> |

| AI report and photo guidance | Offline: waiting to sync | Online: received by server |
| :---: | :---: | :---: |
| <img src="docs/screenshots/ai-camera.png" alt="AI report form with photo-framing guidance" width="230"> | <img src="docs/screenshots/offline-pending.png" alt="Offline request retained after app restart" width="230"> | <img src="docs/screenshots/offline-synced.png" alt="Appointment created once after reconnect" width="230"> |

## Features

| Role | Main capabilities |
| --- | --- |
| Patient | Registration and profile, clinic news, doctor availability, appointment booking/rescheduling/cancellation, insurance information, bill and payment status, AI-assisted preliminary report |
| Doctor | Shift registration, appointment review/confirmation, examination completion, disease selection, follow-up appointment, patient AI report access |
| Administrator | Doctor management, shift and salary summaries, disease catalog and insurance pricing, news management, payment review and in-app payment notifications |

### AI and camera

- **On-device AI:** bundled TensorFlow Lite INT8 skin segmentation checks the camera frame locally, combined with brightness, sharpness and alignment guidance. It works without calling Gemini.
- Automatic capture after five seconds of continuously stable alignment, with manual capture and image review also supported.
- **Server-side AI:** the FastAPI service uses a separately supplied Swin V2 image classifier checkpoint and Gemini API for symptom-based suggestions.
- Preliminary PDF reports embed a Unicode font for Vietnamese text. Clinical findings require professional review.

### Offline-first appointment workflow

- SQLite stores previously loaded appointments, doctors, availability and clinic news with AES-GCM-encrypted payloads and an account-scoped key protected by Android Keystore/iOS Keychain.
- Patients can save an appointment request offline, close/reopen the app, and retain it in a durable queue. A local request is **not a confirmed reservation**.
- On reconnection while the app is open or reopened, the queue retries with the same UUID. The backend checks current slot availability and deduplicates requests per patient.
- A rejected slot requires choosing another time. Account switching does not reveal or synchronize another account's queue.
- Payment, clinical report submission and other server-only operations still require connectivity. Automatic background sync while the app remains completely closed and push notifications are not implemented.

### UX

- Flutter Material 3, light/dark/system themes, responsive layout and separate role navigation.
- Native Android and iOS builds; dark-mode contrast and small-screen layout regression tests.
- 60 FPS has not been independently benchmarked on physical devices.

## Architecture

```mermaid
flowchart LR
    subgraph Mobile["Flutter mobile app"]
        UI["Screens & theme"]
        Services["Models / services"]
        Local[("Encrypted SQLite cache & outbox")]
        Camera["Camera + TFLite"]
        UI --> Services
        UI --> Camera
        Services <--> Local
    end
    Services <-->|"REST / JWT / HTTPS"| API["NestJS API"]
    API <--> DB[("PostgreSQL")]
    API --> AI["FastAPI AI service"]
    AI --> Swin["Swin V2 checkpoint"]
    AI --> Gemini["Gemini API"]
    API -->|Optional configuration| Pay["VietQR / SePay"]
```

The Flutter client separates screens, models and services; the offline data store centralizes local persistence and synchronization. The backend is modular NestJS with TypeORM migrations, JWT authentication and role-based authorization. The hosted API and PostgreSQL on the VPS provide cloud synchronization; Firebase and Supabase are not required by this implementation.

### API overview

The full request schemas and authentication requirements are available in the local Swagger UI.

| Area | Representative routes |
| --- | --- |
| Authentication | POST /auth/login, POST /auth/register |
| Doctor scheduling | GET /doctor/list, GET /doctor/availability, POST /doctor/register-shift |
| Appointments | GET /patient/list-appointment, POST /patient/create-appointment, PUT /patient/reschedule-appointment/:id |
| AI reports | POST /ai/diagnose-image, POST /ai/chat, POST /ai/report |
| Administration | GET /admin/doctor-salaries, GET /admin/payments, GET /admin/notifications |
| News and payments | GET /news, POST /patient/appointment/:id/pay |

For offline booking, the client sends an optional UUID called clientRequestId. Replaying the same request returns the existing appointment; unavailable slots return HTTP 409. Older clients without that field remain compatible.

### Repository layout

```text
medicare-ai/
├── lib/                   # Flutter screens, models, API/services and theme
├── assets/                # Logo, on-device model, animations and audio
├── android/               # Native Android host and configuration
├── ios/                   # Native iOS host and configuration
├── backend/               # NestJS API, migrations, business logic and tests
├── ai_service/            # FastAPI image and symptom analysis
├── test/                  # Flutter unit and widget tests
├── integration_test/      # Mobile end-to-end tests
├── docs/screenshots/      # Synthetic Android UI captures
├── tool/                  # Build and development helpers
├── .github/workflows/     # GitHub Actions iOS build
└── compose.yaml           # Local PostgreSQL service
```

## Local development

### 1. Prerequisites

- Git, Docker Desktop with Docker Compose (or a local PostgreSQL instance).
- Flutter **3.47.5** recommended (Dart 3.13.4); Android SDK/emulator or USB-debuggable Android device. Native iOS development requires macOS with Xcode and CocoaPods.
- Node.js 24 and npm; PostgreSQL 16 or newer (Compose uses PostgreSQL 18).
- Python 3.10+ for the optional AI service; Swin V2 checkpoint supplied separately. A Gemini API key is needed for symptom analysis.

```bash
git clone https://github.com/duongdatdev/medicare-ai.git
cd medicare-ai
flutter doctor
```

### 2. Start PostgreSQL

From the repository root:

```bash
docker compose up -d postgres
docker compose ps
```

The default local DB is `dacn_dev` on port 5432. Configure `DB_USER`, `DB_PASSWORD`, `DB_NAME`, or `DB_PORT` in a root `.env` before initialization if needed. The named volume persists across normal restarts. Do not use production credentials or remove volumes with important data.

### 3. Configure and start the NestJS API

Windows PowerShell:

```powershell
cd backend
if (!(Test-Path .env)) { Copy-Item .env.example .env }
notepad .env
npm ci
npm run start:dev
```

On macOS/Linux, use `cp .env.example .env` the first time, then edit it and use the same npm commands.

Set these local values to match your database and your chosen credentials:

```dotenv
PORT=3000
DB_HOST=localhost
DB_PORT=5432
DB_NAME=dacn_dev
DB_USER=postgres
DB_PASSWORD=YOUR_LOCAL_DATABASE_PASSWORD
JWT_SECRET=YOUR_LONG_RANDOM_LOCAL_SECRET
BOOTSTRAP_ADMIN_EMAIL=admin@example.test
BOOTSTRAP_ADMIN_PASSWORD=YOUR_OWN_PASSWORD_AT_LEAST_12_CHARACTERS
AI_SERVICE_URL=http://localhost:8000
```

Replace the placeholders. Use the actual password of the Compose database, or configure a matching password before its initialization. On first startup, checked-in TypeORM migrations create the schema, and the admin account is created only when both bootstrap credentials are configured. Database auto-synchronization is disabled. No production database dump or live credentials are committed.

- Local health endpoint: `http://localhost:3000/`.
- Local API docs (Swagger): `http://localhost:3000/api`.
- Uploaded files: `/uploads/`.

### 4. Start the optional AI service

Open a second terminal in the repository root. Use the virtual environment's Python directly so activating PowerShell scripts is not required.

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r ai_service\requirements.txt
if (!(Test-Path ai_service\.env)) { Copy-Item ai_service\.env.example ai_service\.env }
notepad ai_service\.env
.\.venv\Scripts\python.exe -m uvicorn ai_service.app:app --host 127.0.0.1 --port 8000
```

On macOS/Linux, use `.venv/bin/python` and forward slashes. In `ai_service/.env`, configure:

```dotenv
MODEL_PTH=/path/to/skin_disease_swinv2_best.pth
IMAGE_SIZE=256
GEMINI_API_KEY=YOUR_OWN_GEMINI_KEY
GEMINI_MODEL=gemini-2.5-flash
```

The checkpoint and key are not bundled in the public repo. The app's local TensorFlow Lite camera model is bundled separately and works without this service. `http://localhost:8000/health` is available before the optional classifier loads. See [AI service details](ai_service/README.md).

### 5. Run the Flutter application

Open a third terminal at the repository root:

```bash
flutter pub get
flutter devices
flutter run
```

The default API base is `http://10.0.2.2:3000` on Android emulator and `http://localhost:3000` on other platforms. On a physical Android device attached with USB debugging, a development-only route to the local API is:

```bash
adb reverse tcp:3000 tcp:3000
flutter run --dart-define=API_BASE=http://127.0.0.1:3000
```

For the deployed beta backend:

```bash
flutter run --dart-define=API_BASE=https://clinic-api.duongdatdev.click
```

Alternatively, create an ignored `api.local.json` in the root with a public HTTPS API URL only:

```json
{"API_BASE":"https://clinic-api.duongdatdev.click"}
```

Then use `flutter run --dart-define-from-file=api.local.json`. Android release builds require HTTPS; use local HTTP only for development. The deployed beta API is for synthetic demonstration accounts, not real patient data.

### 6. Prepare local demonstration accounts

| Role | How to obtain an account on a fresh local database |
| --- | --- |
| Admin | Use the `BOOTSTRAP_ADMIN_EMAIL` and `BOOTSTRAP_ADMIN_PASSWORD` you configured in step 3 |
| Doctor | Sign in as admin, open Quản trị → Thêm bác sĩ, create a synthetic doctor with an avatar and assigned credentials; sign in as that doctor and register a future shift under Ca trực |
| Patient | Choose Tạo tài khoản bệnh nhân on the sign-in screen, register a synthetic test identity, then sign in |

A doctor must have an active future shift before the booking screen returns available 30-minute slots. Admin can also populate clinic news and the disease catalog. Use the local or isolated test database for write-heavy demonstrations.

For payment testing, configure SePay/VietQR receiving details in the backend environment only if needed. The bank demo helper reads private SSH settings from ignored `tool/clinic.local.json` (HostName, KeyPath, SandboxAccountNo). Keep keys, tokens and real funds out of a demo.

## Demo the offline feature

1. Sign in as a patient **while online**. Wait for the news and appointment lists to load.
2. Open Đặt lịch khám; choose a doctor, date and available slot to cache availability. Return to the appointment list.
3. Disable Wi-Fi and mobile data. Open Lịch hẹn and Đặt lịch again. Previously stored data appears with an offline warning.
4. Fill the address and optional note, choose the time, and tap **Lưu yêu cầu đặt lịch**. The request appears as **Chờ đồng bộ**.
5. Force-stop and reopen the app while still offline. The queued request remains.
6. Restore connectivity with the app open. On successful synchronization, the request is replaced by a server appointment in **Chờ xác nhận** (waiting for the doctor). Reopening does not create another booking.

If the selected slot is no longer available, the app displays a rejection and the patient must choose a new time.

## Build and delivery

### Android

From the repo root, using the beta HTTPS backend:

```bash
flutter build apk --release --dart-define=API_BASE=https://clinic-api.duongdatdev.click
```

Output: `build/app/outputs/flutter-apk/app-release.apk`.

Or use the ignored API configuration file and Windows helper:

```powershell
pwsh -NoProfile -File tool/android/build-release.ps1
```

The helper verifies the API URL, builds the APK and prints its SHA-256. **Do not add `--no-pub`** to a release build after running tests: Flutter must regenerate native plugin registrations without the dev-only `integration_test` plugin. Do not manually edit the generated registrant. The project currently uses a test signing key for Android release-mode builds; configure your own signing before production distribution.

### iOS (GitHub Actions)

The [Build iOS IPA workflow](https://github.com/duongdatdev/medicare-ai/actions/workflows/ios.yml) runs on a hosted macOS runner using pinned Flutter 3.47.5. Push app changes to main or manually choose **Run workflow**. It builds, checks arm64/Info.plist, packages an unsigned IPA, and uploads it with a SHA-256 file. The artifact is temporary; the public [beta release](https://github.com/duongdatdev/medicare-ai/releases/tag/v1.0.1-beta.1) keeps downloadable packages.

Equivalent macOS build:

```bash
flutter build ios --release --no-codesign --dart-define=API_BASE=https://clinic-api.duongdatdev.click
```

An unsigned IPA cannot be installed normally; signing and compatible provisioning are required. No Apple signing credentials are in the CI workflow.

## Testing

Run tests against local or disposable test data, never against real patients or the deployed beta API.

```bash
flutter analyze
flutter test
cd backend
npm ci
npm run build
npm test
cd ..
```

For API smoke and E2E tests, start a local API on a **separate** PostgreSQL database (such as `dacn_test`). Configure `DB_NAME=dacn_test`, `E2E_DB_NAME=dacn_test`, `API_BASE_URL=http://localhost:3000` and test admin credentials in the backend environment. Smoke/E2E scripts create synthetic records; direct DB helpers reject database names without a `_test` suffix.

```bash
cd backend
npm run test:smoke
npm run test:e2e
npm run test:routes
```

For the AI tests, install `pytest` and `httpx` into the virtual environment if needed and run from the root:

```powershell
.\.venv\Scripts\python.exe -m pip install pytest httpx
.\.venv\Scripts\python.exe -m pytest ai_service/test_service.py ai_service/test_gemini_retry.py -q
```

The AI route/retry tests use mock dependencies and do not need live Gemini calls or model weights.

### Beta verification

- Backend build and 97 unit tests passed; 14 isolated HTTP booking checks covered slot conflicts, simultaneous retries, UUID replay and account isolation.
- Flutter full run: 165 passed; the remaining camera test passed on an isolated rerun. Nine SQLite tests covered persistence, encryption, retry and account isolation.
- Actual Android emulator QA: networking disabled, cached screens still readable, request saved, process restarted offline, connection restored, exactly one appointment inserted and no duplicates on another reopen. QA data and app were removed after verification.
- iOS CI [completed successfully](https://github.com/duongdatdev/medicare-ai/actions/runs/51409956587); signing and physical-device runtime remain pending.

## Capstone criteria and current limits

| Criterion | Current implementation |
| --- | --- |
| Cross-platform framework | Flutter with separated UI, models and services; formal Clean Architecture can be refined further |
| On-device AI | Bundled TFLite skin segmentation, exposure/sharpness guidance |
| Backend & offline | Encrypted local SQLite cache/outbox + cloud-hosted NestJS/PostgreSQL sync |
| UI/UX | Material 3, dark/light/system themes; 60 FPS profiling is still pending |
| Milestone reports | Submitted separately as academic deliverables |

Limitations: no push notifications, no background sync while completely closed, local cache contains only previously fetched data, server-side Swin V2/Gemini analysis requires connectivity and configured services, and physical iOS validation remains pending. This is a beta project, not a production clinical service.

## Development history

The initial reconstructed commit dates (October 20 to November 10, 2026) document staged rewrite sequencing, not necessarily the original timestamps of DACN source changes. Commit messages use Conventional Commits.
