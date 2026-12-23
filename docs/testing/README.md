# Testing

Môi trường test chạy hoàn toàn trên máy local, dùng database riêng `dacn_test`, không đụng tới `dacn_dev` hay server production.

## Dựng môi trường

```bash
# 1. Postgres (container trong compose.yaml; cổng lấy từ backend/.env)
docker compose --env-file backend/.env up -d

# 2. Database test sạch (chạy lại lúc nào cũng được)
docker compose exec -T postgres psql -U postgres -c 'DROP DATABASE IF EXISTS dacn_test' -c 'CREATE DATABASE dacn_test'

# 3. Backend :3000. Migration tự chạy khi khởi động (migrationsRun: true), admin được bootstrap từ backend/.env
cd backend && DB_NAME=dacn_test SEPAY_API_KEY=local-e2e-sepay-key \
  PAYMENT_BANK_BIN=970422 PAYMENT_ACCOUNT_NO=0123456789 PAYMENT_ACCOUNT_NAME="E2E CLINIC" PAYMENT_BANK_NAME="E2E Bank" \
  npm run start:dev

# 4. AI service :8000 (chạy từ gốc repo). Cần ai_service/skin_disease_swinv2_best.pth (đã gitignore) và GEMINI_API_KEY trong ai_service/.env
ai_service/.venv/bin/python -m pip install -r ai_service/requirements.txt pytest httpx
ai_service/.venv/bin/uvicorn ai_service.app:app --host 0.0.0.0 --port 8000
```

`SEPAY_API_KEY` để trống thì webhook từ chối mọi request (503); khi test, BE và bộ e2e dùng chung một key giả. Tương tự, thiếu `PAYMENT_BANK_BIN` hoặc `PAYMENT_ACCOUNT_NO` thì thanh toán QR trả 503; lúc test dùng tài khoản giả như trên.

Kiểm tra: `curl localhost:3000/` trả `401`, `curl localhost:8000/health` trả `{"status":"ok",...}`.

## Chạy test

```bash
cd backend && npm run lint && npm test          # unit BE
cd backend && npm run test:routes  # đối chiếu: mọi route trong controller đều có test e2e chức năng
cd backend && SEPAY_API_KEY=local-e2e-sepay-key npm run test:e2e  # API e2e, cần BE và AI ở trên đang chạy; thêm AI_LIVE=1 để chạy cả test gọi Gemini (tốn quota)
ai_service/.venv/bin/python -m pytest ai_service/test_service.py
flutter analyze && flutter test                  # unit + widget FE
# FE integration test trên iOS Simulator (cần BE ở trên đang chạy). Lấy id simulator bằng `xcrun simctl list devices available`.
# Tài khoản admin lấy từ backend/.env, truyền qua --dart-define nên không nằm trong repo.
xcrun simctl boot <simulator-id>; open -a Simulator
set -a; . backend/.env; set +a
flutter test integration_test -d <simulator-id> \
  --dart-define=E2E_ADMIN_EMAIL="$BOOTSTRAP_ADMIN_EMAIL" --dart-define=E2E_ADMIN_PASSWORD="$BOOTSTRAP_ADMIN_PASSWORD" \
  --dart-define=E2E_SEPAY_KEY=local-e2e-sepay-key   # cùng key giả với BE
cd backend && npm run test:cov                   # unit BE + coverage (báo cáo HTML ở backend/coverage/)
```

## APK để test thủ công trên máy thật

Điện thoại và Mac phải chung một mạng Wi-Fi. Chỉ bản **debug** được gọi HTTP thường tới máy dev (`android/app/src/debug/AndroidManifest.xml`); bản release vẫn chỉ dùng HTTPS.

```bash
ifconfig en0 | awk '/inet /{print $2}'                           # IP LAN của Mac
flutter build apk --debug --dart-define=API_BASE=http://<IP của Mac>:3000
adb install -r build/app/outputs/flutter-apk/app-debug.apk       # hoặc copy APK sang máy rồi mở
flutter build apk --release && tool/android/check-apk-permissions.sh   # FIX-13: APK release có INTERNET, CAMERA
```

Các test case cần chạy tay nằm trong [`test-cases.md`](test-cases.md).

## Coverage baseline (unit BE, 2026-12-23)

Đo bằng `@vitest/coverage-v8` trước khi viết thêm test. Chỉ tính các file mà unit test có import tới. Controller và module chưa có unit test nên không nằm trong số này; phần đó được phủ bằng test API e2e.

| Module | Statements | Branches | Functions | Lines |
|---|---|---|---|---|
| **Tổng** | **61.36%** | **43.76%** | **50.46%** | **67.59%** |
| ai | 28.57% | 20% | 30% | 30.95% |
| auth | 59.03% | 42.22% | 58.33% | 67.6% |
| billing | 82.6% | 65% | 86.66% | 90.19% |
| disease | 57.14% | 20% | 50% | 57.89% |
| doctor | 64.39% | 49.09% | 50% | 71% |
| news | 38.46% | 18.18% | 50% | 40% |
| patient | 73.58% | 57.14% | 31.25% | 79.78% |
| payment | 53.08% | 37.03% | 40% | 60.6% |

## Nhật ký checkpoint

| Checkpoint | Ngày | Kết quả |
|---|---|---|
| 0 – Chuẩn bị | 2026-12-23 | BE lint sạch (chỉ có warning `no-misused-spread`), unit BE 41/41, pytest 12/12, `flutter analyze` sạch, `flutter test` 144/144. BE và AI service đang chạy trên `dacn_test` (8 migration, admin bootstrap đăng nhập được). |
| 1 – Hồi quy 3 bản sửa | 2026-12-23 | Đủ bản sửa: unit BE 44/44, e2e 7/7, pytest 12/12, `flutter test` 146/146. Gỡ từng bản sửa: (1) `auth.dto.ts` trước `3a8ca15` thì FIX-05/06 fail 3/7; (2) `ResponsiveCenter` và `main.dart` trước `5dacbe9` thì FIX-08/09 fail 2/3 (FIX-10 vẫn pass, đúng vì đó là chốt chống chừa khoảng hai lần); (3) manifest trước `035a641` thì `check-apk-permissions.sh` báo `MISSING android.permission.INTERNET` (exit 1). |
| 2 – API e2e (auth, RBAC, booking, doctor) | 2026-12-23 | DB `dacn_test` tạo lại từ đầu (9 migration): `npm run test:e2e` 319/319, chạy liền 3 lần trên cùng DB đều 319/319 (đã sửa `futureDate()` sinh trùng ngày giữa các process, vốn làm test "tối đa 4 bác sĩ" fail ngẫu nhiên), unit BE 48/48, lint sạch. Lỗi tìm được và đã sửa: BUG-02 đến BUG-07. |
| 3 – API e2e đủ module (thêm billing, thanh toán, admin, tin tức, AI) | 2026-12-23 | DB `dacn_test` tạo lại từ đầu: `npm run test:e2e` 338 pass, 0 fail, 1 skip (chat Gemini, cần `AI_LIVE=1`), chạy liền 2 lần đều vậy; unit BE 73/73; lint sạch; `npm run test:routes` 52/52 route có test chức năng; pytest 12/12; `flutter analyze` sạch; `flutter test` 146/146. Lỗi tìm được và đã sửa: BUG-08 đến BUG-12. |
| 4 – Luồng FE tự động (iOS Simulator iPhone 17 Pro, iOS 26) | 2026-12-23 | `flutter test integration_test` 5/5 (smoke 2, bệnh nhân 1, bác sĩ 1, admin 1), chạy cùng lúc 4 file mất khoảng 2 phút; `flutter analyze` sạch; `flutter test` 147/147. Không tự động được: thêm bác sĩ và đăng tin (cần thư viện ảnh native), camera, nên các phần này nằm trong test thủ công. Lỗi tìm được và đã sửa: BUG-13, BUG-14. |
| Cuối | 2026-12-23 | DB `dacn_test` tạo lại từ đầu (9 migration): lint sạch; unit BE 73/73; `api-smoke.mjs` pass; `npm run test:e2e` 339 pass, 1 skip (Gemini); `npm run test:routes` 52/52; pytest 12/12; `flutter analyze` sạch; `flutter test` 147/147; `flutter test integration_test` 5/5 trên iOS Simulator. Tiêu chí 1–4 và 6 của spec đạt; tiêu chí 5 (chạy `test-cases.md` trên máy Android thật) còn chờ. Báo cáo: [`report-2026-12-23.md`](report-2026-12-23.md). |

## Lỗi tìm được

| ID | Mô tả | Cách tái hiện | Mức độ | Commit sửa |
|---|---|---|---|---|
| BUG-01 (FIX-04) | Tuổi để trống hoặc toàn khoảng trắng bị `@Type(() => Number)` đổi thành `0`, qua được `@IsInt()` | Đăng ký với `age=""` qua multipart: trả 201 với tuổi 0 | P1 | `b73f37a` |
| BUG-02 | Body của `register-shift`, `confirm-appointment`, `cancel-appointment`, `reschedule-appointment`, `re-examination` (doctor) không có DTO: body rỗng gây 500; hủy lịch không có `reason` vẫn trả 201 nhưng lịch không bị hủy | `POST /doctor/register-shift` với `{}` trả 500 | P1 | `97108d4` |
| BUG-03 | `PUT /patient/me` chỉ lọc tên trường, không kiểm tra kiểu: `age: "abc"` hoặc `age: null` (app gửi `null` khi ô tuổi nhập sai) gây 500; `gender`/`name` nhận giá trị bất kỳ. Trường `avatar` cũng bị bỏ khỏi danh sách được sửa, vì app không dùng và nó cho phép đặt đường dẫn ảnh tùy ý | `PUT /patient/me` với `{"age":"abc"}` trả 500 | P1 | `242d42a` |
| BUG-04 | `POST /patient/create-appointment` không kiểm tra khung giờ: đặt được lúc nửa đêm (ngoài ca trực), thời điểm đã qua, hay giờ lệch (07:10) | Đặt lịch với `apTime` 00:00 giờ VN trả 201 | P0 | `25e1c0b` |
| BUG-06 | Bệnh nhân đổi lịch luôn bị 409 "Khung giờ không còn trống" khi server không chạy múi giờ UTC: SQL so chuỗi ISO (UTC) với cột `timestamp` lưu giờ local | Trên Mac (Asia/Saigon), đổi sang một khung đang trống vẫn trả 409 | P0 | `25e1c0b` |
| BUG-05 | Lịch đã hủy vẫn chiếm khung giờ: `availability` báo còn trống nhưng đặt lại bị 409, vì ràng buộc `UNIQUE(doctorId, apTime)` tính cả lịch đã hủy. Sửa bằng migration mới, **cần chạy migration khi deploy** | Đặt, hủy, rồi đặt lại cùng khung giờ: trả 409 | P1 | `f65ebe9` |
| BUG-07 | `POST /doctor/re-examination` vào khung giờ đã có người đặt trả 500 (lỗi trùng unique không được bắt); đặt tái khám ngoài ca trực vẫn được | Tái khám vào một khung đã có lịch: trả 500 | P1 | `cb667e9` |
| BUG-08 | `POST /auth/bhyt-lookup` chỉ so `validTo`: thẻ chưa tới ngày hiệu lực vẫn báo `valid` lúc đăng ký, trong khi hồ sơ báo `not_yet_valid` | Tra cứu thẻ có `validFrom` ở tương lai: trả `status: valid` | P2 | `7473b2a` |
| BUG-09 | `PUT /doctor/update/:id` và `PATCH /diseases/:id` nhận `null` (vì `@IsOptional` bỏ qua cả `null`) rồi ghi vào cột NOT NULL, trả 500; sửa bác sĩ còn nhận tên rỗng và tuổi âm | Admin gửi `{"name": null}` khi sửa bác sĩ hoặc bệnh: trả 500 | P2 | `8233214` |
| BUG-10 | `GET /doctor/report/:appointmentId` (route FE dùng) không kiểm tra bác sĩ phụ trách lịch: bác sĩ nào cũng tải được báo cáo AI (PDF) của bệnh nhân khác | Bác sĩ B gọi `/doctor/report/<id lịch của bác sĩ A>`: trả 200 kèm PDF | P1 (bảo mật) | `b3b138a` |
| BUG-11 | `POST /ai/chat` không validate `symptoms`: thiếu hoặc rỗng thì BE gọi AI service rồi trả nguyên lỗi 422 của FastAPI dạng chuỗi JSON | Gửi `{}` hoặc `{"symptoms": ""}`: trả 422, `message` là chuỗi JSON của FastAPI | P2 | `0a1e59b` |
| BUG-12 | Route cũ `DELETE /doctor/delete-shift/:shiftId` nhận id *mẫu ca* nên xóa mọi ngày bác sĩ trực ca đó, mất cả lịch sử tính lương; `POST /doctor/cancel-shift` hủy một ngày bất kỳ của mẫu ca. FE không dùng hai route này | Bác sĩ đăng ký ca sáng 2 ngày rồi gọi `delete-shift/<id ca sáng>`: cả 2 ngày biến mất | P2 | `d4b1dca` |
| BUG-13 | Ô chọn bác sĩ ở màn đặt lịch tràn ngang khi tên bác sĩ dài (RenderFlex overflowed, hiện vạch vàng đen trên bản debug, bị cắt trên bản release) | Mở "Đặt lịch khám" trên máy rộng 360px với bác sĩ tên "BS. CKII Nguyễn Thị Thanh Hương Phạm Ngọc Diễm" | P2 | `4b71b3b` |
| BUG-14 | Form sửa bác sĩ gửi `gender`, `dateOfBirth`, `email` nhưng `UpdateDoctorDto` không nhận nên BE lặng lẽ bỏ qua, app vẫn báo đã lưu. Nay BE nhận giới tính và ngày sinh; ô email bị khóa khi sửa (đổi email đăng nhập cần sửa bảng tài khoản) | Admin sửa giới tính hoặc ngày sinh của bác sĩ, bấm Lưu, mở lại: vẫn giá trị cũ | P2 | `b955455` |
