# MeetNote

> © G-SS CO.,LTD. Bảo lưu mọi quyền. All rights reserved. 無断複製を禁じます。 Scraping this repository, or using it with AI to train a model, copy the app or build a competing product, is not permitted. See [LICENSE](LICENSE).

App ghi âm cuộc họp cho điện thoại Android và máy tính Windows. App nhận diện giọng nói tiếng Việt, tiếng Nhật và cả hai thứ tiếng trộn lẫn, và tách người nói. Sau đó app tổng hợp nội dung, đánh giá logic và dựng timeline. Người dùng nhập **API key của chính mình**. App không cần máy chủ riêng, và dữ liệu được lưu trên điện thoại.

会議を録音し、ベトナム語・日本語（混在も可）を話者分離付きで文字起こしし、要約・論理評価・タイムラインを作成する Android / Windows アプリです。各自の API キーを使います。

## Hai bản

- **Bản đầy đủ** (`com.meetnote.app`, Windows): dùng API key của chính bạn, không có máy chủ. Phần dưới đây mô tả bản này.
- **Bản thương mại** (`com.gsslabs.meetnote`, chưa phát hành, có bán ở Việt Nam): không cần API key, có máy chủ và gói thuê bao. Xem [server/README.md](server/README.md) và [docs/PLAY_STORE_COMMERCIAL.md](docs/PLAY_STORE_COMMERCIAL.md). Phép thử riêng: `flutter test --dart-define=MEETNOTE_PLAY=true test/play`.

## Tính năng

- **Ghi âm chạy nền:** app vẫn ghi khi tắt màn hình nhờ thông báo thường trực. Có tạm dừng, tiếp tục và huỷ.
- **Nhập file ghi âm có sẵn:** hỗ trợ m4a, mp3, wav, ogg…
- **Nhận diện giọng nói và tách người nói**, chọn một trong hai dịch vụ:
  - **AssemblyAI** (mặc định): dùng model `assemblyai-stt-3-7`, tự dự phòng sang `universal-2`. Hỗ trợ tiếng Việt, tiếng Nhật và trộn lẫn.
  - **Google Gemini**: một key dùng được cho cả nhận diện lẫn tổng hợp.
- **Dịch song ngữ trực tiếp (Android, miễn phí):** bản dịch hiện dưới từng câu gốc khi đang ghi âm, có bảng thuật ngữ riêng cho từng dự án. Bật tắt ở màn đang ghi hoặc trong *Gói ngôn ngữ*. Phần dịch này do **Google Translate** cung cấp (powered by [Google Translate](https://translate.google.com), xem thêm [Cloud Translation](https://cloud.google.com/translate)) và chạy trên điện thoại bằng ML Kit: lời nói không gửi cho Google, nhưng ML Kit gửi cho Google số liệu kỹ thuật về hiệu năng và mức sử dụng. Bản dịch tự động có thể sai hoặc thiếu; hãy đối chiếu với câu gốc.
- **Tổng hợp**, chọn một trong ba dịch vụ: **Claude**, **Gemini** hoặc **OpenAI**. Kết quả gồm:
  - Tóm tắt, ý chính, quyết định, việc cần làm (người phụ trách, hạn).
  - **Đánh giá logic**: điểm 0 đến 10, từng luận điểm được chấm Vững / Yếu / Thiếu căn cứ kèm căn cứ, các mâu thuẫn, lỗi lập luận, thiếu sót và rủi ro, câu hỏi còn bỏ ngỏ.
  - **Timeline**: các chủ đề theo thứ tự thời gian.
- **3 chế độ phân tích** chọn trong Cài đặt hoặc khi bấm *Phân tích lại*:
  - **Nhanh:** tóm tắt ngắn, vài luận điểm chính. Nhanh và rẻ nhất.
  - **Sâu** (mặc định): đầy đủ mọi luận điểm, mâu thuẫn, lỗi lập luận, timeline chi tiết.
  - **Chuyên sâu:** kiểm tra căn cứ, lập luận và phản biện, giả định ẩn, rủi ro, kèm đề xuất. Chậm và tốn hơn.
- **Loại cuộc họp** để AI chú ý đúng chỗ: Chung, Dự án, Bán hàng, Brainstorm, Phỏng vấn, Đào tạo, Đàm phán.
- **Tự xử lý sau khi ghi âm** (bật hoặc tắt).
- **Chạy trên nhiều thiết bị:**
  - Điện thoại Android 64-bit (`meetnote.apk`) và máy 32-bit đời cũ hoặc giá rẻ (`meetnote-32bit.apk`).
  - Máy tính bảng, điện thoại gập và cửa sổ máy tính: nội dung được giữ ở cột đọc vừa mắt, không bị kéo giãn.
  - **Windows 10/11 (64-bit):** tải ở release *latest-windows*, cài bằng `meetnote-windows-setup.exe` (không cần quyền quản trị) hoặc giải nén `meetnote-windows.zip`. Dữ liệu nằm trong *Tài liệu › MeetNote*. Ghi âm bằng micro của máy, file AAC (.m4a). Nhận diện giọng người quen chạy trên máy nhờ bộ giải mã Media Foundation của Windows. Bản Windows đồng bộ Google Drive qua trình duyệt (xem *Cài đặt Google Drive* bên dưới, mục Windows).
- **Ghi âm ổn định trên điện thoại (Android 15/16):**
  - Hướng dẫn bỏ tối ưu pin cho Samsung, Xiaomi/Redmi/POCO, OPPO/realme/OnePlus, vivo, Huawei/Honor và Pixel.
  - Ghi âm bằng Opus/Ogg nên nếu app bị tắt giữa chừng vẫn giữ được phần đã ghi. Mở lại app sẽ thấy bản ghi được đánh dấu "bị gián đoạn".
  - Chế độ micro **Phòng họp** (thu cả bàn, mặc định), **Tự động** hoặc **Nói gần** (lọc ồn).
  - Chọn chất lượng Tiêu chuẩn hoặc Cao. Có tuỳ chọn dùng micro tai nghe Bluetooth.
  - Giao diện tràn viền đúng chuẩn Android 15.
- **Nghe lại theo mốc giờ:** bấm vào mốc giờ trong Logic, Timeline hoặc Bản ghi để nhảy đến đúng đoạn ghi âm.
- **Đặt tên người nói** rồi phân tích lại để báo cáo dùng tên thật.
- **Báo cáo** viết bằng tiếng Việt, tiếng Nhật hoặc song ngữ. Chia sẻ được dưới dạng Markdown qua Zalo, LINE, email…
- **Giao diện** có tiếng Việt và tiếng Nhật.
- **Ô Ngữ cảnh / thuật ngữ**: điền tên công ty, dự án, người tham gia để AI hiểu đúng.
- **Tự học thuật ngữ** (bật sẵn): sau mỗi buổi họp, AI tìm tên người, công ty, sản phẩm, từ viết tắt và ghi nhớ chúng. Danh sách này được gửi cho bước nhận diện giọng nói ở các buổi sau (AssemblyAI `keyterms_prompt`, hoặc đưa vào lời dặn khi dùng Gemini). Nếu AI chỉ ra chỗ nghe nhầm rõ ràng, app chỉ sửa khi đúng chữ đó có trong câu được chỉ, và vẫn giữ bản gốc. Bạn có thể xem và sửa danh sách trong Cài đặt.
- **Trích dẫn có kiểm chứng:** mỗi câu trong bản ghi được đánh số. AI phải chỉ ra số câu và trích nguyên văn cho từng luận điểm, mâu thuẫn và lỗi lập luận. App tự đối chiếu câu trích với bản ghi, lấy mốc giờ từ chính câu đó, và gắn nhãn **"chưa xác minh"** cho câu trích không tìm thấy. Tab Logic hiển thị số trích dẫn khớp với bản ghi.
- **Tự rút kinh nghiệm** (bật trong Cài đặt → Tự học). App ngày càng đúng hơn theo cách bạn dùng:
  - **Chỗ hay nghe nhầm:** khi bạn sửa một câu, app ghi nhớ chữ sai → chữ đúng, sửa luôn các chỗ giống vậy trong buổi họp đó, và tự sửa ở các buổi sau. Số liệu và ngày tháng không bao giờ bị học thành quy tắc.
  - **Người tham gia:** tên bạn đặt cho người nói được ghi nhớ và gửi kèm khi nhận diện giọng nói. AI cũng đoán tên người nói từ nội dung (ví dụ lời tự giới thiệu) và điền sẵn để bạn xác nhận.
  - **Góp ý cho AI:** bấm 👎 ở một luận điểm, mâu thuẫn hoặc lỗi lập luận, hoặc chọn *Góp ý cho AI* trong menu. Góp ý được thêm vào lời dặn của mọi lần phân tích sau.
  - Mọi thứ đã học đều xem và sửa được trong Cài đặt, và chỉ lưu trên điện thoại.
- **Sửa bản ghi:** bấm biểu tượng bút ở một câu để sửa chỗ nhận diện sai, rồi chọn *Phân tích lại*.
- **Thùng rác:** cuộc họp đã xoá được giữ trên máy 30 ngày cùng file ghi âm rồi tự xoá hẳn. Mở menu ☰ → *Thùng rác* để khôi phục hoặc xoá hẳn ngay.
- **Dự án nhiều cấp:** xếp cuộc họp vào cây dự án tối đa 3 cấp, ví dụ Công ty › Dự án › Hạng mục. Mở menu ☰ để tạo, đổi tên, chuyển hoặc xoá dự án (xoá dự án không xoá cuộc họp, chúng được chuyển lên dự án cha). Chọn một dự án để xem cuộc họp của nó và các dự án con. Cuộc họp ghi âm hoặc nhập khi đang xem một dự án sẽ tự vào dự án đó. Chuyển cuộc họp bằng menu ⋮ → *Chuyển vào dự án*.
- **Tìm kiếm** trong tiêu đề, tóm tắt, ý chính và bản ghi, không phân biệt dấu tiếng Việt.
- **Sao lưu và đồng bộ Google Drive** (☰ → *Sao lưu Google Drive*, hoặc trong Cài đặt): đồng bộ hai chiều thẳng với Drive của bạn, không qua máy chủ nào. Chọn thư mục "MeetNote" thấy được trong Drive hoặc vùng ẩn của app. Sao lưu file ghi âm, bản ghi, phân tích, báo cáo report.md, cây dự án, thuật ngữ và những gì app đã học. API key không được sao lưu. Đổi điện thoại: cài app, kết nối cùng tài khoản Google, mọi thứ được tải về.

## Điều khoản & quyền riêng tư

- Điều khoản sử dụng: [Tiếng Việt](assets/legal/terms_vi.md) · [日本語](assets/legal/terms_ja.md) · [English](assets/legal/terms_en.md)
- Chính sách quyền riêng tư: [Tiếng Việt](assets/legal/privacy_vi.md) · [日本語](assets/legal/privacy_ja.md) · [English](assets/legal/privacy_en.md)
- Trang công khai (Google Play, màn hình xin quyền Google): https://coltdgss.github.io/meetnote/ — dựng từ assets/legal/ bởi `tool/legal_pages.py`
- Khai báo Data safety cho Google Play: [docs/PLAY_DATA_SAFETY.md](docs/PLAY_DATA_SAFETY.md)
- Publisher: GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD), 18th Floor, CEO Tower, Lot HH2-1, Me Tri Ha Urban Area, Pham Hung Street, Tu Liem Ward, Hanoi, Vietnam · info@wtemple.app. The English texts prevail.

Văn bản do AI soạn, chưa có luật sư duyệt. Khi thêm tính năng gửi dữ liệu ra ngoài hoặc lưu thêm loại dữ liệu mới, sửa cả ba ngôn ngữ và tăng `legalVersion` trong `lib/legal.dart` nếu thay đổi quan trọng.

## Lấy API key

| Dịch vụ | Dùng cho | Lấy key tại |
|---|---|---|
| AssemblyAI | Nhận diện giọng nói + tách người nói | https://www.assemblyai.com/dashboard |
| Anthropic Claude | Tổng hợp + đánh giá logic | https://platform.claude.com |
| Google Gemini | Nhận diện và/hoặc tổng hợp | https://aistudio.google.com/apikey |
| OpenAI | Tổng hợp | https://platform.openai.com/api-keys |

Các cách kết hợp gợi ý:
- **Chế độ Miễn phí (chỉ một key Gemini):** không tốn tiền, giới hạn số lượt mỗi ngày (khoảng 3 lượt mỗi cuộc họp; xem số lượt của bạn ở https://aistudio.google.com/rate-limit). Google có thể dùng dữ liệu gói miễn phí để cải thiện dịch vụ.
- **Chế độ Có phí, AssemblyAI + Claude:** tách người nói tốt nhất và đánh giá logic kỹ.
- **Chế độ Có phí, AssemblyAI + Gemini:** AssemblyAI tặng $50 cho tài khoản mới (khoảng $0,23/giờ), Gemini tổng hợp.

Giá tham khảo (05/12/2026): AssemblyAI $0,23/giờ âm thanh; Claude Opus 5.5 $4/$20, Haiku 5.5 $0,10/$0,50; Gemini 3.8 Flash $0,75/$3,75 (tăng gấp đôi từ 01/2027); OpenAI gpt-6.2-astra $8/$40 (USD cho 1 triệu token vào/ra). Claude và OpenAI không có gói miễn phí.

### Chi phí & giới hạn (Cài đặt)

- Chọn **Miễn phí** hoặc **Có phí**. Ở chế độ Có phí, nếu hãng đã chọn chưa có key, app tự dùng hãng khác mà bạn đã nhập key.
- App đếm token và phút âm thanh mỗi lần gọi AI, ước tính chi phí theo bảng giá trên, và hiện: đã dùng tháng này, chi phí mỗi giờ họp, ngân sách còn lại, số dư từng hãng và số giờ họp còn dùng được.
- Giới hạn tùy chỉnh: ngân sách tháng (USD), số dư từng hãng, số cuộc họp mỗi ngày, số lượt Gemini miễn phí mỗi ngày. Khi chạm giới hạn, app dừng trước khi gửi dữ liệu và báo rõ lý do.
- Đây là ước tính; số chính xác xem ở trang thanh toán của từng hãng.

Key được lưu mã hoá trong Android Keystore (`flutter_secure_storage`). App chỉ gửi key tới đúng nhà cung cấp tương ứng.

Model mặc định là `claude-opus-5-5`, `gemini-3.8-flash` và `gpt-6.2-astra`. Có thể đổi trong Cài đặt.

## Cài đặt Google Drive (một lần, cho người build app)

App dùng Google Sign-In trên Android, nên cần một OAuth client trong Google Cloud gắn với tên gói và chữ ký của APK. Không cần Firebase hay máy chủ.

1. Vào https://console.cloud.google.com, tạo một project (ví dụ `meetnote`).
2. *APIs & Services → Library*: bật **Google Drive API**.
3. *Google Auth Platform → Branding / Audience*: điền tên app, email hỗ trợ, chọn **External**, giữ trạng thái **Testing** và thêm Gmail của bạn (và người dùng khác) vào **Test users**.
4. *Data access*: thêm scope `.../auth/drive.file` và `.../auth/drive.appdata`. Cả hai đều là scope không nhạy cảm nên không cần Google xét duyệt.
5. *Clients → Create client → Android*:
   - Package name: `com.meetnote.app`
   - SHA-1 của khoá ký release: `81:7A:B3:12:72:46:45:91:65:91:A0:11:C6:1D:DA:B1:2D:86:E7:27`
   - Nếu cài bản build bằng khoá debug, tạo thêm một Android client với SHA-1 debug (`keytool -list -v -keystore ~/.android/debug.keystore -storepass android`).

Không cần sửa code hay thêm secret GitHub. Google nhận ra app qua tên gói và SHA-1.

### Windows

Google Sign-In không chạy trên Windows, nên bản Windows mở trình duyệt để đăng nhập (OAuth cho ứng dụng cài đặt, có PKCE, Google trả về địa chỉ `http://127.0.0.1:<cổng>` trên chính máy) và giữ refresh token trong kho bảo mật của Windows.

1. Trong cùng project: *Google Auth Platform → Audience* bấm **Publish app** (chuyển sang *In production*). `drive.file` và `drive.appdata` không cần Google duyệt. Nếu để *Testing*, refresh token hết hạn sau 7 ngày và phải đăng nhập lại.
2. *Clients → Create client → Desktop app*, đặt tên `MeetNote Windows`, rồi **Download JSON**.
3. Một trong hai cách:
   - Trong app: *Sao lưu & khôi phục → Google Drive → Chọn file JSON của OAuth client*, chọn file vừa tải. Không cần build lại.
   - Hoặc build sẵn vào app: thêm 2 secret `GOOGLE_DESKTOP_CLIENT_ID` và `GOOGLE_DESKTOP_CLIENT_SECRET` trong *Settings → Secrets and variables → Actions*. Google coi secret của client Desktop là không bí mật.

## Cài file APK

Mỗi lần đẩy code lên nhánh `main`, GitHub Actions build file APK và đưa lên release *latest-build*: `meetnote.apk` (điện thoại 64-bit) và `meetnote-32bit.apk` (máy cũ hoặc giá rẻ). Bản Windows được build riêng và có link tải riêng ở release *latest-windows*: `meetnote-windows-setup.exe` và `meetnote-windows.zip`. Mở file APK trên điện thoại và cho phép cài từ nguồn ngoài.

### Ký APK cố định (nên làm)

Nếu không cài khoá riêng, mỗi bản build được ký bằng một khoá debug ngẫu nhiên. Khi đó muốn cài bản mới phải gỡ bản cũ, và **dữ liệu sẽ mất**. Để cài đè được, hãy tạo một khoá ký một lần:

```bash
keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias meetnote
base64 -w0 release.jks   # copy kết quả
```

Sau đó vào *Settings → Secrets and variables → Actions* của repo và thêm 4 secret: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`meetnote`) và `ANDROID_KEY_PASSWORD`.

## Phát triển

```bash
flutter pub get
flutter test
flutter run --flavor full                       # cần Android SDK
flutter build apk --release --flavor full       # bản GitHub (com.meetnote.app)
flutter build appbundle --release --flavor play # bản Google Play (com.gsslabs.meetnote, thương mại)
```

Bản `play` (xem `lib/edition.dart`) không có từ điển Nhật–Việt, không tự kiểm tra
bản mới trên GitHub (Play tự cập nhật) và không xin quyền bỏ tối ưu pin (mở trang
cài đặt pin của hệ thống thay vào đó). CI build sẵn `meetnote-play.aab` trong artifact
`meetnote-play-aab` của mỗi lần chạy.

Cấu trúc code:

- `lib/services/stt.dart`: nhận diện giọng nói qua AssemblyAI hoặc Gemini.
- `lib/services/llm.dart`: phân tích bằng Claude (structured outputs), Gemini hoặc OpenAI.
- `lib/services/prompts.dart`: prompt và JSON schema của phần đánh giá logic và timeline.
- `lib/services/pipeline.dart`: chuỗi xử lý nhận diện rồi phân tích, lưu sau từng bước.
- `lib/services/recorder.dart`: ghi âm AAC 16 kHz mono, chạy foreground service.
- `lib/screens/`: các màn hình danh sách, ghi âm, chi tiết và cài đặt.
- `lib/l10n.dart`: chuỗi giao diện tiếng Việt và tiếng Nhật.

Code Flutter này cũng build cho Windows (thư mục `windows/`, workflow `windows.yml`); macOS có thể làm sau.

## Giới hạn hiện tại

- Xử lý chạy khi app đang mở. Nếu thoát app giữa chừng, mở lại và bấm *Thử lại*.
- Khi dùng Gemini để nhận diện, cuộc họp rất dài (khoảng trên 2 giờ) có thể vượt giới hạn độ dài câu trả lời. Nên dùng AssemblyAI cho các cuộc họp dài.
- Chưa có đồng bộ giữa các thiết bị. Phần này dự kiến làm cùng bản cho máy tính.
