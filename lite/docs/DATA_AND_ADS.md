# Dữ liệu và quảng cáo trong MeetNote Lite

Mục tiêu: bản ghi âm và lời chép không bao giờ đến được mã quảng cáo, thống kê hay theo dõi, kể cả khi sau này app có quảng cáo.

## Bảo đảm trong code hiện tại

| Bảo đảm | Ở đâu |
|---|---|
| Không có thư viện thống kê, báo lỗi từ xa; thư viện quảng cáo duy nhất là Google Mobile Ads, chỉ được dùng trong `lib/ads/` | `test/privacy_test.dart`, `test/ads_test.dart` |
| Tải gói và phông: chỉ tải xuống (GET), chỉ 2 máy chủ: github.com và fonts.gstatic.com, không gửi tham số | `lib/net.dart` |
| Sao lưu Drive (mặc định tắt): chỉ máy chủ www.googleapis.com, chỉ đường dẫn /drive/v3/ và /upload/drive/v3/, chỉ quyền drive.file (app chỉ thấy file nó tạo), chỉ khi người dùng bật | `lib/drive_net.dart`, `lib/drive_backup.dart`; test cho phép đúng 2 file gọi mạng (`net.dart`, `drive_net.dart`) và chỉ `drive_backup.dart` dùng `drive_net.dart` |
| Không có mã quảng cáo Android (AD_ID bị gỡ khỏi manifest kể cả khi thư viện khác thêm vào) | `AndroidManifest.xml`, có test |
| Tắt sao lưu đám mây và chuyển máy tự động của Android | `allowBackup="false"`, `data_extraction_rules.xml`, có test |
| Dữ liệu nằm trong thư mục riêng của app, app khác không đọc được | `Store` dùng thư mục tài liệu riêng của app |
| Chia sẻ ra ngoài chỉ khi người dùng bấm, chỉ file xuất tạm trong `cache/export` | `FileProvider` chỉ mở thư mục `export/` |
| Đặc điểm giọng nói để tách người nói chỉ nằm trong bộ nhớ, không lưu | `transcriber.dart`: chỉ lưu số thứ tự người nói |
| Chép lời bằng bộ của Google chạy chế độ trên máy | `createOnDeviceSpeechRecognizer`, `EXTRA_PREFER_OFFLINE` |
| Thống kê chất lượng: mặc định tắt, chỉ số đếm theo tên cố định (ngôn ngữ, bộ chép lời, loại lỗi), chỉ lưu trên máy, không có máy chủ; báo cáo chỉ rời máy khi người dùng xem toàn bộ thư và người nhận (support@wtemple.app), rồi tự bấm Gửi trong ứng dụng email của mình (app chỉ mở ứng dụng email bằng mailto, không gọi mạng) hoặc tự chia sẻ cách khác; tắt là xoá | `lib/stats.dart`, `test/stats_test.dart` (báo cáo không chứa chữ, kể cả khi dữ liệu lưu bị sửa) |

## Quảng cáo đã làm (15/12/2026, khung với ID thử)

| Quy tắc | Ở đâu, test nào giữ |
|---|---|
| Quảng cáo nằm riêng trong `lib/ads/`, chỉ import danh sách cho phép (không `models.dart`, `store.dart`, `transcriber.dart`, `export.dart`…) | `test/ads_test.dart` |
| Thư viện quảng cáo và mua hàng chỉ được dùng trong `lib/ads/` | `test/ads_test.dart` |
| Banner chỉ ở màn danh sách cuộc họp và màn gói ngôn ngữ; không ở màn cuộc họp, ghi âm, Gửi cho AI | `test/ads_test.dart` |
| Ẩn và huỷ banner khi đang ghi âm | `lib/ads/ad_banner.dart` theo `recordingNow`; máy ảo kiểm tra `adWhileRecording = 0` |
| Quảng cáo không cá nhân hoá, không từ khoá, không đường dẫn nội dung | `Ads.request`, test |
| Hỏi đồng ý qua UMP của Google trước khi tải quảng cáo; có mục "Tuỳ chọn quyền riêng tư quảng cáo" trong Cài đặt khi UMP yêu cầu | `lib/ads/ads.dart` |
| Nội dung phù hợp mọi lứa tuổi (giới hạn PG) | `RequestConfiguration` |
| Mã quảng cáo Android (AD_ID) vẫn bị gỡ: ít doanh thu hơn nhưng khai báo đơn giản hơn | `AndroidManifest.xml` |
| Gói bỏ quảng cáo trả một lần qua Google Play; trạng thái lưu trên máy; có Khôi phục giao dịch | `lib/ads/remove_ads.dart` |

### Đổi sang ID thật khi phát hành

Mặc định trong mã là ID thử công khai của Google (không tính tiền, không bị khoá tài khoản). Khi có tài khoản thật:

```
flutter build apk --release -PadmobAppId=ca-app-pub-XXXX~YYYY \
  --dart-define=ADMOB_BANNER_ID=ca-app-pub-XXXX/ZZZZ \
  --dart-define=REMOVE_ADS_PRODUCT=remove_ads \
  --dart-define=GOOGLE_WEB_CLIENT_ID=...apps.googleusercontent.com
```

`--dart-define=ADS=off` tạo bản không quảng cáo. Mọi thay đổi về quảng cáo phải cập nhật chính sách quyền riêng tư (mục 9), khai báo Play (`PLAY_DATA_SAFETY.md`) và tăng `legalVersion`.
