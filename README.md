# MeetNote

App Android ghi âm cuộc họp. App nhận diện giọng nói tiếng Việt, tiếng Nhật và cả hai thứ tiếng trộn lẫn, và tách người nói. Sau đó app tổng hợp nội dung, đánh giá logic và dựng timeline. Người dùng nhập **API key của chính mình**. App không cần máy chủ riêng, và dữ liệu được lưu trên điện thoại.

会議を録音し、ベトナム語・日本語（混在も可）を話者分離付きで文字起こしし、要約・論理評価・タイムラインを作成する Android アプリです。各自の API キーを使います。

## Tính năng

- **Ghi âm chạy nền:** app vẫn ghi khi tắt màn hình nhờ thông báo thường trực. Có tạm dừng, tiếp tục và huỷ.
- **Nhập file ghi âm có sẵn:** hỗ trợ m4a, mp3, wav, ogg…
- **Nhận diện giọng nói và tách người nói**, chọn một trong hai dịch vụ:
  - **AssemblyAI** (mặc định): dùng model `assemblyai-stt-3-7`, tự dự phòng sang `universal-2`. Hỗ trợ tiếng Việt, tiếng Nhật và trộn lẫn.
  - **Google Gemini**: một key dùng được cho cả nhận diện lẫn tổng hợp.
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
- **Tối ưu cho Samsung (S25 Ultra, Android 15/16):**
  - Hướng dẫn bỏ tối ưu pin và chế độ "ngủ sâu" của Samsung.
  - Ghi âm bằng Opus/Ogg nên nếu app bị tắt giữa chừng vẫn giữ được phần đã ghi. Mở lại app sẽ thấy bản ghi được đánh dấu "bị gián đoạn".
  - Chế độ micro **Phòng họp** (thu xa, cả bàn) hoặc **Nói gần** (lọc ồn).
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

## Cài file APK

Mỗi lần đẩy code lên nhánh `main`, GitHub Actions sẽ build file APK. Tải file **meetnote-apk** trong tab *Actions*, hoặc tại *Releases* khi tạo tag dạng `v0.1.0`. Mở file trên điện thoại và cho phép cài từ nguồn ngoài.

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
flutter run            # cần Android SDK
flutter build apk --release
```

Cấu trúc code:

- `lib/services/stt.dart`: nhận diện giọng nói qua AssemblyAI hoặc Gemini.
- `lib/services/llm.dart`: phân tích bằng Claude (structured outputs), Gemini hoặc OpenAI.
- `lib/services/prompts.dart`: prompt và JSON schema của phần đánh giá logic và timeline.
- `lib/services/pipeline.dart`: chuỗi xử lý nhận diện rồi phân tích, lưu sau từng bước.
- `lib/services/recorder.dart`: ghi âm AAC 16 kHz mono, chạy foreground service.
- `lib/screens/`: các màn hình danh sách, ghi âm, chi tiết và cài đặt.
- `lib/l10n.dart`: chuỗi giao diện tiếng Việt và tiếng Nhật.

Code Flutter này có thể build cho Windows và macOS về sau.

## Giới hạn hiện tại

- Xử lý chạy khi app đang mở. Nếu thoát app giữa chừng, mở lại và bấm *Thử lại*.
- Khi dùng Gemini để nhận diện, cuộc họp rất dài (khoảng trên 2 giờ) có thể vượt giới hạn độ dài câu trả lời. Nên dùng AssemblyAI cho các cuộc họp dài.
- Chưa có đồng bộ giữa các thiết bị. Phần này dự kiến làm cùng bản cho máy tính.
