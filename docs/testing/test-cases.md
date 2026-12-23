# Test case thủ công trên máy Android thật

Các test case dưới đây là những phần mà bộ test tự động không làm được: camera, thư viện ảnh native, điều hướng hệ thống, mạng thật, theme trên máy thật, và Gemini. Phần còn lại đã có test tự động; xem `docs/testing/README.md`.

## Chuẩn bị

1. Trên Mac, chạy DB, BE và AI service theo `docs/testing/README.md`. Muốn có dữ liệu sạch thì tạo lại `dacn_test`. Muốn test thanh toán VietQR thì thêm các biến `PAYMENT_*` giả. Muốn test chat triệu chứng thì `GEMINI_API_KEY` phải có trong `backend/.env` hoặc `ai_service/.env`.
2. Cho điện thoại và Mac vào **cùng một mạng Wi-Fi**. Nếu dùng hotspot thì Mac bắt hotspot của điện thoại. Lấy IP của Mac bằng `ifconfig en0 | awk '/inet /{print $2}'`.
3. Build và cài APK **debug**. Chỉ bản debug được phép gọi HTTP thường tới máy dev; bản release chỉ dùng HTTPS:

   ```bash
   flutter build apk --debug --dart-define=API_BASE=http://<IP của Mac>:3000
   adb install -r build/app/outputs/flutter-apk/app-debug.apk   # hoặc copy file APK sang máy rồi mở
   ```

   Bản debug chạy chậm hơn release, nhất là camera và phần nhận diện da offline. Lượt này chỉ kiểm tra chức năng, không đánh giá tốc độ.
4. Tài khoản admin lấy từ `BOOTSTRAP_ADMIN_*` trong `backend/.env`. Bác sĩ thì tạo qua admin (CAMERA và ADMINUI đều cần).
5. Điền vào bảng **Thông tin lượt chạy** bên dưới. Ở cột **Kết quả** của từng case, ghi ✅, ❌ (kèm mô tả lỗi) hoặc ⏭ (bỏ qua, kèm lý do).

### Thông tin lượt chạy

| Mục | Giá trị |
|---|---|
| Ngày chạy | |
| Người chạy | |
| Model máy | |
| Phiên bản Android | |
| Kiểu điều hướng | 3 nút / cử chỉ |
| Commit của APK | `git rev-parse --short HEAD` |

Mức độ: **P0** là luồng chính (lỗi thì app không dùng được), **P1** là chức năng quan trọng, **P2** là trường hợp biên hoặc chỉ ảnh hưởng giao diện.

## FIX – Ba bản sửa trên máy thật

| ID | Tiêu đề | Điều kiện trước | Các bước | Kết quả mong đợi | Mức độ | Kết quả |
|---|---|---|---|---|---|---|
| FIX-07a | Đăng ký với tuổi hợp lệ, không có avatar | Đang ở màn đăng nhập, email chưa tồn tại | 1. Nhấn "Tạo tài khoản bệnh nhân" 2. Nhập đủ thông tin, Tuổi = `30`, không chọn ảnh 3. Nhấn "Tạo tài khoản" | Báo "Đăng ký thành công! Vui lòng đăng nhập.", không có lỗi `age` | P0 | |
| FIX-07b | Đăng ký với tuổi hợp lệ, có avatar | Như trên | Như FIX-07a, có thêm bước chọn ảnh avatar từ thư viện | Đăng ký thành công; đăng nhập xong thấy avatar ở tab Hồ sơ | P0 | |
| FIX-07c | Tuổi để trống bị từ chối | Như trên | Bỏ trống Tuổi rồi nhấn "Tạo tài khoản" | Form báo lỗi ở ô Tuổi, không tạo tài khoản | P1 | |
| FIX-11 | Nút cuối của mỗi màn nằm trên thanh điều hướng | Đăng nhập đúng vai trò của từng màn | Mở lần lượt: Đăng ký, Đặt lịch khám, Chi tiết lịch hẹn, Thanh toán hóa đơn, Báo cáo AI, Form bác sĩ (admin), Đặt lịch tái khám (bác sĩ), Hồ sơ. Cuộn tới cuối mỗi màn | Nút cuối cùng (ví dụ "Tạo tài khoản", "Xác nhận đặt lịch", "Lưu hồ sơ") nằm hẳn trên thanh điều hướng của hệ thống và bấm được | P0 | |
| FIX-12a | FIX-11 với điều hướng 3 nút, màn hình dọc | Cài đặt → Hệ thống → Cử chỉ → Điều hướng 3 nút | Lặp lại FIX-11 | Như FIX-11 | P1 | |
| FIX-12b | FIX-11 với điều hướng cử chỉ, màn hình dọc | Bật điều hướng bằng cử chỉ | Lặp lại FIX-11 | Như FIX-11; vuốt về (back) không bấm nhầm nút của app | P1 | |
| FIX-12c | FIX-11 khi xoay ngang | Bật tự xoay | Xoay ngang rồi lặp lại FIX-11 với cả hai kiểu điều hướng | Không có nút nào bị thanh hệ thống hay "tai thỏ" che | P2 | |
| FIX-14a | Đăng nhập qua Wi-Fi | APK debug trỏ về IP của Mac, chung Wi-Fi | Đăng nhập bằng tài khoản admin | Vào được tab "Quản trị" | P0 | |
| FIX-14b | Đăng nhập qua 4G | APK **release** trỏ về server HTTPS (`clinic-api.duongdatdev.click`), tắt Wi-Fi | Đăng nhập | Vào được app. Chỉ chạy khi server đã deploy bản sửa, và dùng tài khoản test, không đụng dữ liệu thật | P1 | |

## CAMERA – Chụp và chẩn đoán da

| ID | Tiêu đề | Điều kiện trước | Các bước | Kết quả mong đợi | Mức độ | Kết quả |
|---|---|---|---|---|---|---|
| CAMERA-01 | Xin quyền camera lần đầu | App mới cài, đăng nhập bệnh nhân | Mở màn chụp vùng da ("Chụp vùng da") | Hệ thống hỏi quyền camera; cho phép thì thấy khung xem trước | P0 | |
| CAMERA-02 | Từ chối quyền camera | Như trên, chọn "Không cho phép" | Mở lại màn chụp | App báo không có quyền, có nút "Thử lại camera" và "Chọn từ Thư viện"; app không crash | P1 | |
| CAMERA-03 | Hướng dẫn chụp | Đã cấp quyền | Nhấn nút "Hướng dẫn chụp chuẩn" | Hiện hướng dẫn; đóng được bằng nút "Đóng" | P2 | |
| CAMERA-04 | Phát hiện da offline | Bật chế độ máy bay, đã cấp quyền | Hướng camera vào vùng da, rồi vào một bức tường trơn | Gợi ý khung thay đổi theo việc có hay không có vùng da (chạy offline, không cần mạng) | P1 | |
| CAMERA-05 | Chụp và xem lại | Đã cấp quyền | Nhấn "Chụp ảnh" → màn xem lại; thử "Căn lại khung 1:1" rồi xác nhận | Ảnh hiện đúng vùng đã chọn; "Quay lại" thì chụp lại được | P0 | |
| CAMERA-06 | Chọn ảnh từ thư viện | Có sẵn ảnh da trong máy | Nhấn "Chọn từ Thư viện", chọn một ảnh | Ảnh hiện ở màn xem lại | P0 | |
| CAMERA-07 | Ảnh hỏng hoặc không phải ảnh | Có một file ảnh lỗi trong thư viện | Chọn file đó | Báo "Không thể mở ảnh. Hãy thử lại hoặc chọn ảnh khác.", không crash | P2 | |
| CAMERA-08 | Chẩn đoán ảnh bằng AI | AI service đang chạy trên Mac | Từ ảnh đã chụp, gửi chẩn đoán | Hiện 3 bệnh kèm phần trăm, giảm dần | P0 | |
| CAMERA-09 | AI service tắt | Tắt uvicorn trên Mac | Gửi chẩn đoán | Báo lỗi dễ hiểu (dịch vụ AI không khả dụng), không crash; bật lại thì chạy | P1 | |
| CAMERA-10 | Ảnh chụp đúng chiều | Đã cấp quyền | Chụp khi cầm máy dọc, rồi chụp khi xoay ngang; xem lại ở màn xem lại và trong PDF báo cáo | Ảnh không bị xoay hay lật. (Phần xóa GPS và thông tin thiết bị khỏi EXIF đã có unit test `test/lesion_review_fixes_test.dart`) | P2 | |
| CAMERA-11 | Lưu báo cáo AI vào lịch khám | Bệnh nhân có lịch đã xác nhận | Mở lịch → "Báo cáo AI" → chụp hoặc chọn ảnh, nhập triệu chứng → gửi → "Mở báo cáo PDF" | Mở được PDF có kết quả ảnh (và triệu chứng, nếu có Gemini) | P1 | |
| CAMERA-12 | Bác sĩ mở báo cáo AI | Có báo cáo từ CAMERA-11 | Đăng nhập bác sĩ phụ trách → chi tiết lịch → "Mở báo cáo AI của bệnh nhân" | Mở được PDF. Bác sĩ khác thì không mở được (BUG-10) | P1 | |

## AI – Chat triệu chứng (Gemini)

| ID | Tiêu đề | Điều kiện trước | Các bước | Kết quả mong đợi | Mức độ | Kết quả |
|---|---|---|---|---|---|---|
| AI-01 | Phân tích triệu chứng | Có `GEMINI_API_KEY`, còn quota | Ở màn báo cáo AI, nhập "Ngứa, nổi mẩn đỏ ở cánh tay 3 ngày" rồi gửi | Hiện danh sách bệnh nghi ngờ kèm lý do | P1 | |
| AI-02 | Bỏ trống triệu chứng, không có ảnh | Như trên | Gửi khi chưa nhập gì và chưa có ảnh | App báo "Chọn ảnh triệu chứng trước" (hoặc báo thiếu triệu chứng), không gọi Gemini | P2 | |
| AI-03 | Thiếu Gemini key | Bỏ key, khởi động lại AI service | Gửi triệu chứng | Báo lỗi dễ hiểu, không crash | P2 | |

Có thể chạy tự động phần này bằng `AI_LIVE=1 npm run test:e2e` (tốn quota).

## ADMINUI – Phần admin cần thư viện ảnh

| ID | Tiêu đề | Điều kiện trước | Các bước | Kết quả mong đợi | Mức độ | Kết quả |
|---|---|---|---|---|---|---|
| ADMINUI-01 | Thêm bác sĩ có ảnh đại diện | Đăng nhập admin | "Thêm bác sĩ" → chọn ảnh → nhập đủ thông tin → "Lưu" | Bác sĩ mới có trong "Đội ngũ bác sĩ", hiện đúng ảnh; đăng nhập được bằng tài khoản đó | P0 | |
| ADMINUI-02 | Thêm bác sĩ thiếu ảnh | Như trên | Không chọn ảnh, nhấn "Lưu" | Báo "Vui lòng chọn ảnh đại diện bác sĩ" | P2 | |
| ADMINUI-03 | Sửa bác sĩ | Có bác sĩ | Nhấn "Sửa bác sĩ", đổi giới tính, ngày sinh, địa chỉ → "Lưu", mở lại | Giá trị mới được lưu (BUG-14); ô Email bị khóa | P1 | |
| ADMINUI-04 | Đăng tin có ảnh | Đăng nhập admin | "Quản lý tin tức" → "Thêm tin" → tiêu đề, liên kết HTTPS, chọn ảnh ≤ 2 MB → "Đăng tin" | Tin hiện ở danh sách; bệnh nhân thấy tin và ảnh ở tab Tin tức | P1 | |
| ADMINUI-05 | Đăng tin với ảnh lớn hơn 2 MB | Có ảnh > 2 MB | Chọn ảnh đó rồi đăng | Báo lỗi ảnh quá lớn, không tạo tin | P2 | |

## THEME – Giao diện sáng và tối

| ID | Tiêu đề | Điều kiện trước | Các bước | Kết quả mong đợi | Mức độ | Kết quả |
|---|---|---|---|---|---|---|
| THEME-01 | Đổi Sáng / Tối / Theo hệ thống | Màn đăng nhập | Mở menu giao diện, lần lượt chọn từng chế độ | Giao diện đổi ngay, không nháy trắng | P1 | |
| THEME-02 | Nhớ lựa chọn | Đã chọn Tối | Tắt hẳn app rồi mở lại | Vẫn ở chế độ Tối | P1 | |
| THEME-03 | Theo hệ thống | Chọn "Theo hệ thống" | Đổi dark mode trong cài đặt Android | App đổi theo | P2 | |
| THEME-04 | Đọc được ở chế độ tối | Chế độ Tối | Xem qua mọi tab của cả ba vai trò, thanh toán, chi tiết lịch | Không có chữ tối trên nền tối hay nhãn trạng thái khó đọc | P2 | |

## PLATFORM – Hệ thống và mạng

| ID | Tiêu đề | Điều kiện trước | Các bước | Kết quả mong đợi | Mức độ | Kết quả |
|---|---|---|---|---|---|---|
| PLATFORM-01 | Server tắt | Đang đăng nhập | Tắt BE trên Mac, kéo để làm mới danh sách lịch | Báo lỗi kết nối dễ hiểu, không crash; bật BE lại thì làm mới được | P1 | |
| PLATFORM-02 | Mất mạng | Đang đăng nhập | Bật chế độ máy bay, thao tác đặt lịch | Báo lỗi, không mất dữ liệu đã nhập trong form | P1 | |
| PLATFORM-03 | Cỡ chữ lớn | Cài đặt → Cỡ chữ lớn nhất, thu phóng màn hình lớn nhất | Đi qua đăng nhập, đặt lịch, thanh toán, hồ sơ | Không có chữ bị cắt mất hay vạch tràn; nút vẫn bấm được | P2 | |
| PLATFORM-04 | Xoay màn hình giữa chừng | Đang nhập form đăng ký | Xoay ngang rồi xoay dọc lại | Dữ liệu đã nhập vẫn còn | P2 | |
| PLATFORM-05 | Giữ phiên đăng nhập | Đã đăng nhập | Tắt hẳn app rồi mở lại | Vẫn đăng nhập, đúng vai trò | P0 | |
| PLATFORM-06 | Đăng xuất | Đã đăng nhập | Nhấn "Đăng xuất" → xác nhận | Về màn đăng nhập; mở lại app vẫn ở màn đăng nhập | P0 | |
| PLATFORM-07 | Nút back của hệ thống | Ở một màn push (ví dụ Đặt lịch khám) | Nhấn hoặc vuốt back | Về màn trước, không thoát app; ở tab chính thì back thoát app như bình thường | P2 | |

## PAYMENT – Hiển thị VietQR

| ID | Tiêu đề | Điều kiện trước | Các bước | Kết quả mong đợi | Mức độ | Kết quả |
|---|---|---|---|---|---|---|
| PAYMENT-01 | Hiện mã VietQR | BE chạy với `PAYMENT_*` giả; bệnh nhân có hóa đơn | "Xem hóa đơn / thanh toán" → "Chuyển khoản VietQR" | Hiện QR, ngân hàng, số tài khoản, số tiền, nội dung `DACN<id>`; nút "Sao chép nội dung" chép đúng | P1 | |
| PAYMENT-02 | App ngân hàng đọc được mã QR | Như trên | Quét QR bằng app ngân hàng **nhưng không chuyển tiền** | App ngân hàng điền đúng số tiền và nội dung | P2 | |
