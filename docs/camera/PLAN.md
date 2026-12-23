# Kế hoạch cải tiến màn hình Chụp vùng da

Mục tiêu là giúp người chụp biết cần điều chỉnh gì khi nhìn vào màn hình và nhận ra lúc có thể bấm chụp. Dùng hai trạng thái dưới đây làm chuẩn đối chiếu khi duyệt giao diện.

![Bên trái cần đưa máy lại gần. Bên phải đã khớp khung.](reference-teal.png)

## 1. Bố cục theo ảnh mẫu

- Camera chiếm khoảng 2/3 chiều cao. Đặt nút đóng, tiêu đề “Chụp vùng da” và flash trên ảnh, bên trong SafeArea. Giữ thao tác chạm để lấy nét.
- Vòng ngoài nét liền có đường kính khoảng 70% chiều rộng vùng xem trước. Vòng trắng nét đứt đồng tâm rộng khoảng 16–22% đường kính vòng ngoài. Giữ khoảng giữa trống. Vòng nhỏ là mốc căn tâm, không biểu thị ranh giới tổn thương. Bỏ khung vuông trên màn hình chụp trực tiếp.
- Bảng dưới bo hai góc trên, nền teal đậm. Dùng màu trong app_colors.dart làm chuẩn khi dựng Flutter, ưu tiên primaryDark cho nền, primaryLight cho nút, chữ trắng. Kiểm tra độ tương phản trên nền da sáng và tối.
- Hàng trên có hình điện thoại và đường cong tượng trưng cho bề mặt da, vạch chia, một chỉ dẫn chính và một câu phụ. Hàng dưới giữ đúng thứ tự Thư viện, nút chụp, Trợ giúp. Cho bảng tăng chiều cao khi cỡ chữ lớn.
- Chỉ đổi nội dung hướng dẫn, biểu tượng và màu vòng khi trạng thái thay đổi. Giữ vị trí nút chụp cố định. Không thêm thẻ che ảnh. Mặc định chụp thủ công.

## 2. Quy tắc phản hồi

Đọc bảng từ trên xuống, chỉ hiện một chỉ dẫn tại một thời điểm. Vòng nhỏ luôn trắng. Màu sắc đi kèm chữ và biểu tượng.

| Điều kiện | Vòng ngoài và ký hiệu | Hướng dẫn chính | Dòng phụ |
|---|---|---|---|
| Đang khởi tạo | Trắng | Đang mở camera | Chờ trong giây lát |
| Luồng phân tích không khả dụng | Trắng, không mũi tên | Căn khung thủ công | Đặt vùng cần chụp vào giữa |
| Quá tối hoặc quá sáng | Cam, biểu tượng ánh sáng | Tìm nơi sáng hơn / Tránh ánh sáng trực tiếp | Giữ vùng da không bị che bóng / Đổi góc để giảm lóa |
| Chưa xác định được vị trí hoặc lệch tâm | Cam, mốc tâm | Căn vùng da vào giữa | Đặt vùng cần chụp vào vòng nét đứt |
| Ảnh mờ | Cam, biểu tượng lấy nét | Giữ yên điện thoại | Chạm vào vùng da để lấy nét |
| Có tín hiệu đáng tin cậy cho thấy vùng cần chụp quá nhỏ | Cam, bốn mũi tên hướng ra như ảnh trái | Đưa máy lại gần | Giữ vùng da ở giữa vòng tròn |
| Đủ sáng, nét, cân giữa và ổn định | Xanh, dấu tích ở đáy vòng, ẩn mũi tên như ảnh phải | Đã khớp khung | Giữ yên để chụp |

Đề xuất chờ 3 lần phân tích liên tiếp đạt yêu cầu trước khi chuyển xanh. Với chu kỳ hiện tại 350 ms, từ lần đầu đến lần thứ ba khoảng 700 ms. Xóa kết quả cũ khi dừng camera, mở thư viện, chụp lại hoặc mất luồng. Trạng thái xanh chỉ báo chất lượng khung hình.

**Giới hạn cần xử lý trước khi bật hướng dẫn khoảng cách.** Bộ phân tích hiện dùng độ sáng, độ nét và độ lệch tâm của vùng tương phản. Một đốm nhỏ ở gần và một vùng lớn ở xa có thể trông giống nhau. Dựng trạng thái bên trái bằng dữ liệu mô phỏng để duyệt UI. Trên máy thật, khi thiếu căn cứ thì dùng hướng dẫn căn giữa. Không suy khoảng cách từ độ mờ hoặc kích thước đốm đơn lẻ.

## 3. Thứ tự triển khai Flutter

### Bước 1 — Dựng và duyệt giao diện

- [ ] Tách phần vẽ vòng tròn, nét đứt, mũi tên và dấu tích thành CircularGuidePainter. Giữ painter vuông cho nơi khác còn dùng.
- [ ] Tách bảng điều khiển thành widget nhận trạng thái và callback. Gắn vào _buildLiveScanner và _buildCameraViewport trong lib/screens/lesion_camera_screen.dart.
- [ ] Dựng hai trạng thái mẫu bằng dữ liệu giả. So sánh ảnh chụp màn hình với mẫu ở trên trước khi nối camera thật.

### Bước 2 — Nối dữ liệu và giữ đúng vùng ảnh

- [ ] Ánh xạ LesionFrameAnalysis trong lib/utils/lesion_frame_analyzer.dart sang trạng thái bảng trên. Tách logic ổn định trạng thái để kiểm thử độc lập.
- [ ] Dùng chung phép tính tâm và đường kính cho lớp vẽ, vùng lấy mẫu và _normalizedGuideCropRect. Tính theo phần preview thực sự nhìn thấy sau BoxFit.cover, có xét xoay cảm biến. Loại các góc ngoài vòng khỏi phép đánh giá vị trí nếu chúng làm lệch tâm.
- [ ] Giữ đầu ra ảnh vuông 1:1 bao quanh vòng lớn như luồng hiện có. Không ghi hướng dẫn, mũi tên hoặc mặt nạ tròn vào ảnh. Kiểm tra ảnh xem lại so với camera.
- [ ] Nối Thư viện với luồng ImageSource.gallery và LesionFrameReviewScreen đang dùng trong ai_report_screen.dart. Khi hủy chọn ảnh, khởi động lại preview. Trợ giúp mở hướng dẫn, đóng lại vẫn ở camera.
- [ ] Giữ xử lý thiếu quyền, camera hệ thống dự phòng, chụp lại và dùng ảnh. Kiểm tra vòng đời khi ứng dụng quay lại từ nền, tránh khởi động camera hai lần.

### Bước 3 — Kiểm chứng hướng dẫn tiến gần

- [ ] Thử theo dõi vùng người dùng chọn bằng thao tác chạm và đánh giá tín hiệu kích thước tương đối qua nhiều khung hình. Kiểm tra riêng trường hợp vùng lan rộng, tóc, bóng, nhiều đốm và vùng ít tương phản.
- [ ] Đối chiếu gợi ý với thao tác thật trên Android và iOS. Nếu không phân biệt được trường hợp cần tiến gần, giữ lời nhắc trung tính và chỉ đưa minh họa tiến gần vào Trợ giúp. Chưa bật tự chụp.

## 4. Điều kiện nghiệm thu

- [ ] Hai ảnh kiểm thử giao diện khớp bố cục mẫu. Không tràn chữ ở màn hình 360 × 640 và 390 × 844, kể cả khi tăng cỡ chữ lên 130%. Nút chạm tối thiểu 48 × 48 dp.
- [ ] Kiểm thử thứ tự ưu tiên, chuyển màu ổn định, mất dữ liệu và trường hợp không đủ căn cứ để chỉ khoảng cách. Kiểm tra trên vùng má, tay, vai và vùng da không có đốm rõ.
- [ ] Trên máy thật, chụp bảng có dấu tâm và bốn điểm sát vòng. Kiểm tra đủ các điểm khi xem lại, đúng hướng và không có lớp vẽ trên ảnh. Thử flash, chạm lấy nét, hủy thư viện, chụp lại, từ chối quyền và quay lại từ nền.
- [ ] Chạy flutter analyze và flutter test test/lesion_frame_analyzer_test.dart test/lesion_capture_flow_test.dart cùng các bài kiểm thử mới. Ghi rõ thiết bị và các trạng thái chưa kiểm chứng.
