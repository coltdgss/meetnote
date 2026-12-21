# Khai báo "An toàn dữ liệu" (Data safety) trên Google Play – MeetNote

Bản nháp ngày 21/12/2026, khớp với mã trên `main` và flavor `play` (`com.meetnote.play`) tại thời điểm này. Người phát hành: CÔNG TY TNHH GLOBAL SOLUTION SERVICE (G-SS CO.,LTD). Văn bản do AI soạn, cần người phát hành (và tốt nhất là luật sư) kiểm tra trước khi nộp.

**Phải khai lại** khi app thêm bất kỳ thứ nào sau: máy chủ riêng hoặc tài khoản người dùng (bản thương mại không cần API key), thanh toán/gói thuê bao, quảng cáo (AdMob), thống kê hoặc báo lỗi từ xa (Firebase, Sentry...), hoặc nhà cung cấp AI mới.

Trang công khai: https://coltdgss.github.io/meetnote/ (sau khi bật GitHub Pages, xem cuối tài liệu). Dự phòng luôn có: https://github.com/coltdgss/meetnote/blob/main/assets/legal/privacy_vi.md

## 1. Sự thật về app dùng để trả lời

| Việc app làm | Dữ liệu có rời máy không |
|---|---|
| Ghi âm, lưu cuộc họp, người, mẫu giọng, dấu vân giọng | Không. Lưu trong thư mục riêng của app. Dấu vân giọng tính trên máy |
| Nhận dạng giọng nói trên máy (gói ngôn ngữ sherpa-onnx) | Không. Âm thanh không rời máy |
| Chép lời trực tuyến (AssemblyAI, Soniox, Gemini) và chép lời trực tiếp khi đang ghi | Có: âm thanh gửi thẳng từ máy tới nhà cung cấp người dùng chọn, bằng API key của người dùng, qua HTTPS. Nhà phát triển không nhận |
| Phân tích, tóm tắt, dịch, hỏi đáp (Gemini, Claude, OpenAI, OpenRouter) | Có: lời chép, tiêu đề, ghi chú chuẩn bị (tên, chức vụ, đơn vị người dự), tên sự kiện lịch và người được mời, thuật ngữ. Gửi thẳng tới nhà cung cấp người dùng chọn. Nhà phát triển không nhận |
| Đọc lịch (READ_CALENDAR, chỉ đọc) | Tên sự kiện và người được mời có thể nằm trong yêu cầu gửi AI (như trên). Không gửi đi nơi khác |
| Sao lưu Google Drive (mặc định tắt) | Có khi bật: cuộc họp, lời chép, báo cáo, bản ghi âm (tuỳ chọn) tới Drive của chính người dùng, quyền `drive.file` và `drive.appdata`. Nhà phát triển không xem được |
| API key | Lưu trong kho mã hoá của máy. Chỉ gửi tới chính nhà cung cấp đó để xác thực. Không có trong sao lưu, báo lỗi |
| Tải gói ngôn ngữ, mô hình người nói (GitHub) | Chỉ tải xuống, không gửi dữ liệu người dùng |
| Báo lỗi, chia sẻ tệp, "Phân tích trong ứng dụng Claude/Gemini/ChatGPT" | Người dùng tự bấm và tự chọn nơi nhận qua bảng chia sẻ của Android. App không tự gửi |
| Quảng cáo, thống kê, báo lỗi từ xa, tài khoản, vị trí, danh bạ | Không có |
| Tự cập nhật từ GitHub, dịch vụ trợ năng "ghi khi gọi", quyền miễn tối ưu pin | Không có trong bản Play |

## 2. Câu trả lời đề xuất (cách khai thận trọng)

Theo Google, "thu thập" là dữ liệu được truyền ra khỏi thiết bị, kể cả tới bên thứ ba. Việc gửi tới nhà cung cấp AI do người dùng chọn và bấm được miễn khai "chia sẻ" (truyền theo hành động của người dùng mà họ có thể lường trước), nhưng vẫn nên khai "thu thập".

**App có thu thập hoặc chia sẻ loại dữ liệu người dùng bắt buộc phải khai không?** Có.

**Toàn bộ dữ liệu người dùng được mã hoá khi truyền?** Có (mọi kết nối dùng HTTPS).

**Người dùng có thể yêu cầu xoá dữ liệu?** Có. Người dùng tự xoá cuộc họp, người, mẫu giọng trong app; gỡ app là xoá hết trên máy; dữ liệu trên Drive người dùng tự xoá. Câu hỏi khác gửi tới email liên hệ.

**Tài khoản:** app không cho tạo tài khoản, nên không cần đường dẫn xoá tài khoản.

| Loại dữ liệu (Google Play) | Thu thập | Chia sẻ | Bắt buộc/Tuỳ chọn | Mục đích | Xử lý tạm thời |
|---|---|---|---|---|---|
| Âm thanh > Bản ghi giọng nói hoặc âm thanh | Có | Không | Tuỳ chọn (có thể chép lời trên máy, không bật Drive) | Chức năng ứng dụng | Không (tuỳ nhà cung cấp AI; khai "Không" cho an toàn) |
| Tệp và tài liệu | Có (sao lưu Drive) | Không | Tuỳ chọn | Chức năng ứng dụng | Không |
| Hoạt động trong ứng dụng > Nội dung khác do người dùng tạo (lời chép, ghi chú, báo cáo) | Có | Không | Tuỳ chọn | Chức năng ứng dụng | Không |
| Thông tin cá nhân > Tên (tên người dự trong ghi chú chuẩn bị, gửi kèm yêu cầu AI) | Có | Không | Tuỳ chọn | Chức năng ứng dụng | Không |
| Lịch > Sự kiện lịch (tên sự kiện, người được mời gửi kèm yêu cầu AI) | Có | Không | Tuỳ chọn | Chức năng ứng dụng | Không |
| Vị trí, Danh bạ, Tin nhắn, Ảnh/Video, Sức khỏe, Tài chính, Duyệt web, Mã thiết bị, Chẩn đoán | Không | Không | – | – | – |

Dấu vân giọng (sinh trắc) không rời máy nên không khai trong Data safety, nhưng có nêu trong chính sách quyền riêng tư.

## 3. Các khai báo khác trên Play Console

- **Chính sách quyền riêng tư:** URL trang công khai ở trên (bản tiếng Anh `privacy-en.html` nếu Console yêu cầu một URL duy nhất cho mọi nước; trang có nút đổi ngôn ngữ).
- **Đối tượng mục tiêu:** 18+ (văn bản cho phép từ 16 tuổi, nhưng khai 18+ để không vào diện Families). Không hướng tới trẻ em.
- **Quảng cáo:** "Không chứa quảng cáo".
- **Quyền micro và dịch vụ nền loại `microphone`, `mediaProjection`, `dataSync`:** kèm video ngắn; ghi âm cuộc họp do người dùng bấm, ghi tiếng cuộc họp trực tuyến đang phát, sao lưu.
- **Miễn tối ưu pin:** bản Play đã bỏ quyền REQUEST_IGNORE_BATTERY_OPTIMIZATIONS (chỉ mở trang cài đặt pin của hệ thống), nên không phải khai.
- **READ_CALENDAR:** đặt tên cuộc họp và gợi ý người dự.
- **Màn hình xin quyền Google (OAuth consent):** trang chủ, URL chính sách, lý do dùng `drive.file`, `drive.appdata` (và `calendar.readonly` trên Windows). Chính sách đã có câu Limited Use.
- **Thông tin nhà phát triển trên cửa hàng:** tên G-SS CO.,LTD, địa chỉ Hà Nội, email liên hệ. Tài khoản tổ chức trên Play cần mã số D-U-N-S.

## 4. Bật trang công khai (một lần, làm trên GitHub)

GitHub → repo `coltdgss/meetnote` → Settings → Pages → Build and deployment → Source: **GitHub Actions**. Sau đó workflow `.github/workflows/pages.yml` tự dựng trang từ `assets/legal/*.md` mỗi khi văn bản trên `main` thay đổi.

---

# Google Play Data safety form – MeetNote (English summary)

Draft of 21 December 2026 for the `play` flavor on `main`. Publisher: GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD). Redo it when a backend, accounts, payments, ads, analytics or a new AI provider is added.

- Collects or shares required data types: **Yes**. Encrypted in transit: **Yes**. Users can request deletion: **Yes** (in-app delete, uninstall, own Drive; email for anything else). No account creation.
- **Collected, not shared, optional, purpose App functionality:** Audio > Voice or sound recordings (sent to the user's chosen speech provider with the user's own API key; Drive backup); Files and docs (Drive backup); App activity > Other user-generated content (transcripts, notes, reports sent to the chosen AI provider); Personal info > Name (attendee names in meeting prep); Calendar > Calendar events (event title and invitees included in AI requests).
- Transfers to AI providers and to the user's own Drive happen on the user's action with their own credentials, so they are declared as collection, not sharing.
- **Not collected:** location, contacts, messages, photos/videos, health, financial, browsing, device IDs, diagnostics. No ads, no analytics, no crash reporting SDKs. Voice prints are computed and kept on the device.
- Ads: none. Target audience: 18+.
