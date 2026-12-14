# Dữ liệu và quảng cáo trong MeetNote Lite

Mục tiêu: bản ghi âm và lời chép không bao giờ đến được mã quảng cáo, thống kê hay theo dõi, kể cả khi sau này app có quảng cáo.

## Bảo đảm trong code hiện tại

| Bảo đảm | Ở đâu |
|---|---|
| Không có thư viện quảng cáo, thống kê, báo lỗi từ xa | `test/privacy_test.dart` làm hỏng bản dựng nếu thêm một trong các gói bị cấm |
| Chỉ một cửa ra mạng, chỉ tải xuống (GET), chỉ 2 máy chủ: github.com và fonts.gstatic.com, không gửi tham số | `lib/net.dart`; bài test chặn mọi file khác gọi mạng trực tiếp |
| Không có mã quảng cáo Android (AD_ID bị gỡ khỏi manifest kể cả khi thư viện khác thêm vào) | `AndroidManifest.xml`, có test |
| Tắt sao lưu đám mây và chuyển máy tự động của Android | `allowBackup="false"`, `data_extraction_rules.xml`, có test |
| Dữ liệu nằm trong thư mục riêng của app, app khác không đọc được | `Store` dùng thư mục tài liệu riêng của app |
| Chia sẻ ra ngoài chỉ khi người dùng bấm, chỉ file xuất tạm trong `cache/export` | `FileProvider` chỉ mở thư mục `export/` |
| Đặc điểm giọng nói để tách người nói chỉ nằm trong bộ nhớ, không lưu | `transcriber.dart`: chỉ lưu số thứ tự người nói |
| Chép lời bằng bộ của Google chạy chế độ trên máy | `createOnDeviceSpeechRecognizer`, `EXTRA_PREFER_OFFLINE` |
| Thống kê chất lượng: mặc định tắt, chỉ số đếm theo tên cố định (ngôn ngữ, bộ chép lời, loại lỗi), chỉ lưu trên máy, không có máy chủ; báo cáo chỉ rời máy khi người dùng xem toàn bộ thư và người nhận (support@wtemple.app), rồi tự bấm Gửi trong ứng dụng email của mình (app chỉ mở ứng dụng email bằng mailto, không gọi mạng) hoặc tự chia sẻ cách khác; tắt là xoá | `lib/stats.dart`, `test/stats_test.dart` (báo cáo không chứa chữ, kể cả khi dữ liệu lưu bị sửa) |

## Quy tắc khi thêm quảng cáo sau này

1. Quảng cáo nằm trong một module riêng (ví dụ `lib/ads/`) chỉ nhận một thứ: chỗ đặt banner. Không truyền `Meeting`, `Segment`, đường dẫn file hay chuỗi lời chép vào module này. Thêm test kiểm tra `lib/ads/` không import `models.dart`, `store.dart`, `transcriber.dart`, `export.dart`.
2. Chỉ hiện quảng cáo ở màn danh sách và màn gói ngôn ngữ, không ở màn cuộc họp, màn ghi âm hay màn Gửi cho AI.
3. Không dùng quảng cáo theo nội dung (không gửi từ khoá lấy từ lời chép).
4. Bật quảng cáo không cá nhân hoá mặc định; chỉ cá nhân hoá khi người dùng đồng ý qua hộp đồng ý (UMP của Google cho người dùng ở EU/UK; Nhật và Việt Nam cũng nên hỏi).
5. Sửa danh sách gói bị cấm trong `privacy_test.dart` một cách có chủ đích, cập nhật chính sách quyền riêng tư (mục 8), mục An toàn dữ liệu trên Google Play và tăng `legalVersion` để app hỏi lại người dùng.
6. Tắt các quyền thư viện quảng cáo tự thêm mà không cần (vị trí, danh bạ…).
