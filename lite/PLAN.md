# MeetNote Lite – kế hoạch

MeetNote Lite là bản tách từ MeetNote chỉ để **ghi âm và chép lời**, không có phân tích AI.
App cài riêng bên cạnh MeetNote cũ (app id `com.meetnote.lite`), mã nguồn nằm trong thư mục `lite/`,
nhánh `main` của MeetNote không bị đụng tới.

## 1. Nguyên tắc
- Không AI phân tích: không tóm tắt, không biên bản, không hỏi đáp, không RAG, không mã API của nhà cung cấp AI.
- Chép lời hoàn toàn trên máy, không gửi âm thanh lên máy chủ nào.
- Chỉ dùng mô hình được phép dùng thương mại (xem `MODEL_REGISTRY` trên Drive).
- Không bao giờ tự xoá bản ghi. Mọi việc xoá do người dùng chọn và xác nhận.

## 2. Thứ tự bộ chép lời
1. **Bộ chép lời có sẵn của điện thoại** (Android `SpeechRecognizer` chạy trên máy, Android 13+;
   iOS SpeechAnalyzer sau). Ngôn ngữ nào máy đã có thì dùng luôn, app không tải gì thêm.
2. **Gói mô hình của app (sherpa-onnx)** chỉ cho ngôn ngữ máy chưa có, tải khi cần:
   - Gói tiếng Việt: Zipformer-vi 2025-04-20 (Apache-2.0, ~60 MB).
   - Gói đa ngôn ngữ châu Á: Dolphin base (Apache-2.0, ~80 MB, 40 ngôn ngữ).
   - Gói chính xác cao (tuỳ chọn): Qwen3-ASR 0.6B (Apache-2.0, ~880 MB, 30 ngôn ngữ).
3. Dùng chung: bộ cắt đoạn tiếng nói Silero VAD (0,6 MB, kèm app) và gói phân biệt người nói
   (pyannote segmentation 3.0 + CAM++, ~35 MB, tải khi cần).

Mục tiêu dung lượng cài đặt: khoảng 40–80 MB, cộng các gói người dùng chọn tải.

## 3. Lưu trữ
- Mỗi cuộc họp một thư mục trong bộ nhớ app, tên `YYYY-MM-DD_HHmm_<Tên>_<Dự án>_<Thời lượng>_<Ngôn ngữ>`.
- Bên trong: `audio/part-NNN.wav` (ghi theo từng đoạn 5 phút để không mất dữ liệu khi app bị tắt),
  `meeting.json`, `transcript.json` (bản đang sửa) và `transcript.original.json` (bản gốc, không bao giờ ghi đè).
- Thẻ cuộc họp: tên, ngày giờ, thời lượng, số người nói, dung lượng, dòng đầu của lời chép.
- Sao chép tự động sang Documents hoặc Drive: để bước sau.

## 4. Dọn dẹp (chỉ khi người dùng chọn)
- Màn hình dung lượng: sắp theo kích thước hoặc độ cũ, chọn nhiều cuộc họp.
- Hai cách: chỉ xoá âm thanh (giữ lời chép) hoặc chuyển cả cuộc họp vào thùng rác.
- Hộp xác nhận liệt kê đúng các file sẽ xoá và tổng dung lượng.
- Thùng rác giữ 30 ngày, khôi phục được; sau 30 ngày mới xoá hẳn.

## 5. Gửi cho AI và xuất file
- Nút "Gửi cho AI": tạo file lời chép (giờ, tên người nói), chép sẵn câu lệnh mẫu
  (Tóm tắt, Viết biên bản, Việc cần làm; sửa được) vào bộ nhớ tạm, mở bảng chia sẻ.
  Trên Android hiện nút riêng cho ChatGPT, Gemini, Claude nếu máy có cài.
- Chia sẻ thường (Zalo, email, Drive) vẫn giữ.
- Xuất: TXT, Markdown, DOCX, PDF, SRT.

## 6. Chống rủi ro
- Ghi theo đoạn, kiểm tra dung lượng trống trước và trong khi ghi, cảnh báo khi dưới 500 MB.
- Nhắc tắt tối ưu pin cho app, giữ dịch vụ nền khi ghi.
- Sửa lời chép luôn giữ bản gốc, có nút khôi phục.

## 7. Phần chưa làm trong bản thử đầu
- iOS (chỉ để sau).
- Phụ đề trực tiếp trong lúc ghi.
- Sao chép tự động sang Drive.
- Nhập file ghi âm có sẵn.


## Cập nhật 14/12/2026: quyền riêng tư và ngôn ngữ của máy

- Thứ tự chép lời: ngôn ngữ đã có trên điện thoại; nếu thiếu mà máy tải được thì nhờ hệ thống tải (Android 13+, Android 14+ báo lại kết quả); gói của app chỉ là phương án cuối.
- Màn ghi âm cho biết ngay máy đã có ngôn ngữ chưa và có nút Nhờ máy tải.
- Lần đầu mở: màn đồng ý chính sách và điều khoản (từ 18 tuổi). Đổi văn bản thì tăng `legalVersion` để hỏi lại.
- Chính sách, điều khoản (Việt, Anh) trong `assets/legal/`; phân tích pháp lý ở `docs/LEGAL_REVIEW.md`; quy tắc quảng cáo ở `docs/DATA_AND_ADS.md`.
- iOS (chưa làm): theo tài liệu WWDC 2025 về SpeechAnalyzer, iOS 26 có `AssetInventory` để app xin hệ thống tải mô hình ngôn ngữ, nên có thể không cần bắt người dùng vào Cài đặt. Cần kiểm chứng khi làm bản iOS. Apple chưa có tiếng Việt trên máy, nên iPhone vẫn cần gói tiếng Việt của app.

## Cập nhật: hướng dẫn lần đầu, đa ngôn ngữ, cài đặt (14/12/2026)

- **Lần đầu mở:** chọn ngôn ngữ hiển thị → đồng ý chính sách/điều khoản (18+) → trợ lý cài đặt (micro, thông báo, pin, ngôn ngữ cuộc họp, gói phân biệt người nói) → màn chính. Mỗi bước chỉ hỏi máy khi người dùng bấm nút của bước đó.
- **Nhắc trên màn chính:** thẻ "Còn N bước cài đặt" khi còn thiếu, đóng được.
- **Ngôn ngữ hiển thị:** `assets/i18n/<mã>.json` + một dòng trong `uiLanguages` (lib/i18n.dart). Mặc định theo máy; có 53 ngôn ngữ (xem mục 53 ngôn ngữ bên dưới). Thêm ngôn ngữ = thêm một file JSON, không sửa code. Test `i18n_test.dart` bắt thiếu khoá hoặc lệch {chỗ điền}.
- **Hướng dẫn:** `assets/guide/<mã>.md`, mở từ nút ? trên màn chính hoặc Cài đặt.
- **Cài đặt:** Ngôn ngữ ứng dụng · Chép lời & gói ngôn ngữ · Ghi âm · Lưu trữ & dọn dẹp · Chia sẻ & Gửi cho AI · Quyền riêng tư & pháp lý · Hướng dẫn & trợ giúp · Giới thiệu.
- Chính sách và điều khoản hiện có tiếng Việt và tiếng Anh; người dùng tiếng Nhật xem bản tiếng Anh cho tới khi có bản dịch đã được luật sư xem.
- Còn lại: dịch thêm ngôn ngữ giao diện (hàng chục ngôn ngữ như Google Dịch, mỗi ngôn ngữ một file), iOS.

## Cập nhật: đổi ngôn ngữ chép lời ngay trong cuộc họp (14/12/2026)

- **Trước khi ghi:** các nút chọn nhanh lấy từ "Ngôn ngữ cuộc họp của bạn" (Cài đặt), thêm mục "Khác" có ô tìm kiếm cho đủ 53 ngôn ngữ.
- **Đang ghi:** một nút lớn hiện ngôn ngữ đang nói; mỗi lần bấm chuyển vòng VI → JA → EN…, giữ lâu để chọn ngôn ngữ bất kỳ. Mỗi lần đổi lưu `{at: giây, lang}` vào `meeting.json` (`langSwitches`) ngay, nên mất điện vẫn còn.
- **Chép lời:** từng đoạn nói (VAD) dùng ngôn ngữ tại thời điểm bắt đầu đoạn đó; mỗi ngôn ngữ dùng bộ chép lời tốt nhất có sẵn (điện thoại trước, gói sau). Trong bộ nhớ chỉ giữ một mô hình, đổi khi cần. Dòng khác ngôn ngữ không bị ghép chung.
- **Hiển thị và xuất:** nhãn ngôn ngữ ở mỗi chỗ đổi (màn cuộc họp, TXT, MD, Word, PDF, SRT, Gửi cho AI); tên file liệt kê mọi ngôn ngữ, ví dụ `..._vi-ja`.
- **Sửa sau:** mở một đoạn → "Ngôn ngữ" → chọn ngôn ngữ đúng → chỉ đoạn đó được chép lại.
- Cuộc họp cũ (một ngôn ngữ) mở và chép lời như trước.
- Chưa có: tự nhận biết ngôn ngữ (không cần bấm); chữ hiện ngay khi ghi.

## Cập nhật: hỗ trợ chép lời chính xác hơn (14/12/2026)
- **Âm thanh**: thẻ mẹo trên màn ghi (ẩn/bật trong Cài đặt). Khi đang ghi, ứng dụng đo từng đoạn: báo *tiếng rất nhỏ* khi 8 giây liền không có tiếng nào trên khoảng −40 dBFS (khoảng lặng ngắn giữa người nói không tính), báo *vỡ tiếng* khi hơn 0,2% mẫu chạm mức tối đa (giữ 3 giây).
- **Micro rời**: khi bắt đầu ghi, ứng dụng chọn micro dây/USB trước, rồi Bluetooth (plugin `record` tự bật Bluetooth SCO). Tên micro hiện trên màn hình. Cắm/rút giữa chừng chưa tự chuyển.
- **Từ riêng** (`lib/words.dart`, Cài đặt > Từ riêng): danh sách chung + theo dự án, và bảng sửa từ.
  - Bộ chép lời của máy: gửi `EXTRA_BIASING_STRINGS` (Android 13+, tối đa 50 từ). Máy có theo hay không tuỳ hãng.
  - Gói Tiếng Việt (zipformer): hotwords với `modified_beam_search`; ứng dụng tự tạo `bpe.vocab` từ `bpe.model` (`lib/bpe_vocab.dart`, đã đối chiếu 2000/2000 mảnh với tokens.txt).
  - Qwen3-ASR: đưa từ vào ngữ cảnh (`hotwords`, tối đa ~200 ký tự).
  - Dolphin: không nhận; chỉ có bảng sửa từ.
  - Sau khi chép: bảng sửa từ (cả từ, không phân biệt hoa thường; tiếng Nhật/Trung/Hàn so khớp không cần khoảng trắng) và cách viết của từ riêng được áp vào bản làm việc. `transcript.original.json` giữ nguyên bản của bộ chép lời. Menu cuộc họp có *Áp dụng từ riêng* cho bản đã chép.
- **Gói tiếng Việt viết toàn chữ hoa**: nay hạ về chữ thường, viết hoa đầu dòng.
- **Gói ngôn ngữ**: gói của app hiện phiên bản (ngày phát hành), ngày cài, và *Cập nhật* khi app có bản mới hơn (so sha256 trong dấu cài đặt; bản cũ chỉ bị xoá sau khi tải xong). Gói của máy: nút *Kiểm tra* (nhờ máy tải lại/kiểm tra), mở trang cập nhật Speech Services by Google trên Play và cài đặt nhập giọng nói. Ứng dụng không xem được số phiên bản gói của máy.
- **Chưa thử trên máy thật**: Samsung có theo gợi ý từ hay không; hotwords gói Việt (tốc độ, độ chính xác); Bluetooth SCO và micro USB trên S25; nút Kiểm tra gói của máy làm gì khi gói đã có.

## Cập nhật: thống kê chất lượng chép lời, không máy chủ (14/12/2026)
- Cài đặt > Quyền riêng tư & pháp lý > **Thống kê chất lượng chép lời**: mặc định tắt; tắt là xoá hết.
- Khi bật, chỉ đếm trên máy (`lib/stats.dart`), theo ngôn ngữ và bộ chép lời: cuộc họp đã chép, số giây (chia theo các lần đổi ngôn ngữ), dòng chép lại, dòng sửa tự động theo từ riêng, dòng tự sửa, lần đổi ngôn ngữ, lần báo tiếng nhỏ / vỡ tiếng, lỗi theo loại (tên kiểu lỗi, không có nội dung) gồm cả lỗi làm app dừng.
- Không ghi: chữ, từ riêng, tên, âm thanh, mã thiết bị, giờ phút (chỉ ngày bắt đầu).
- Báo cáo JSON dựng lại từ tên cố định, bỏ mọi khoá lạ; người dùng xem toàn bộ rồi tự chia sẻ qua bảng chia sẻ của máy (email, Zalo…). Không có máy chủ, không gọi mạng.
- Chính sách quyền riêng tư và điều khoản lên bản nháp 2 (VI/EN), `legalVersion = 2` nên app hỏi đồng ý lại một lần. Hướng dẫn VI/JA/EN mục 11.

## Cập nhật: gửi báo cáo qua email bằng một nút (14/12/2026)
- Nút **Gửi báo cáo qua email** → hộp xác nhận hiện người nhận support@wtemple.app, tiêu đề và toàn bộ thư → **Mở ứng dụng email** mở ứng dụng email của người dùng (Android `ACTION_SENDTO` mailto, `Native.emailReport`) với thư điền sẵn. Người dùng tự bấm Gửi trong đó; app không gọi mạng.
- Máy không có ứng dụng email: chép địa chỉ, tiêu đề và thư vào bộ nhớ tạm, báo cho người dùng. Vẫn giữ **Gửi cách khác** (bảng chia sẻ).
- Cài đặt > Quyền riêng tư & pháp lý có thêm **Liên hệ nhà phát triển** (support@wtemple.app). Màn đồng ý lần đầu có thêm một dòng về thống kê và việc gửi email.
- Chính sách và điều khoản lên bản nháp 3 (VI/EN): liên hệ support@wtemple.app; mục 6 nói rõ gửi là tuỳ chọn, chúng tôi nhận báo cáo và địa chỉ email người gửi, chỉ dùng để cải thiện độ chính xác và trả lời, giữ tối đa 24 tháng, xoá khi được yêu cầu. `legalVersion = 3` nên app hỏi đồng ý lại.
- Bản nháp khai báo An toàn dữ liệu Google Play: `docs/PLAY_DATA_SAFETY.md`. Việc cho luật sư cập nhật trong `docs/LEGAL_REVIEW.md`.

## Cập nhật: 53 ngôn ngữ chép lời và 53 ngôn ngữ hiển thị (14/12/2026)
- Danh sách ngôn ngữ cuộc họp (`lib/langs.dart`) = mọi ngôn ngữ mà ít nhất một gói chép được: gói Tiếng Việt ∪ Dolphin ∪ Qwen3-ASR = 53. Test bắt danh sách lệch với các gói.
- Màn chọn ngôn ngữ (`lib/widgets/lang_picker.dart`): ô tìm (tên gốc, tên tiếng Anh, mã), ngôn ngữ hay dùng lên đầu, dưới mỗi dòng ghi "Máy có sẵn" và gói nào chép được, "Chỉ … chép được" khi chỉ một gói. Bộ chép lời chỉ đề xuất cái hỗ trợ ngôn ngữ đó (`enginesFor`).
- Ngôn ngữ hiển thị = 53 ngôn ngữ trên. **Việt, Nhật, Anh do người duyệt; 50 ngôn ngữ còn lại là bản dịch máy**, có nhãn "Dịch máy" trong màn chọn và lời nhắc khi đang dùng; danh sách cần người bản xứ duyệt ở `docs/TRANSLATION_REVIEW.md`.
- Chữ viết phải sang trái: ar, fa, ur, ps, ug (bố cục đảo chiều qua `directional()` trong main.dart).
- Chữ hiển thị trên Android dùng phông có sẵn của máy (Noto), không đóng gói thêm phông, nên không tăng dung lượng. Chữ Flutter dựng sẵn (menu chép/dán, chọn ngày) dùng tiếng Anh cho jv, su, tg, ps và tiếng Trung phồn thể Hồng Kông cho yue.
- Hướng dẫn: Việt, Nhật, Anh; ngôn ngữ khác hiện bản tiếng Anh kèm ghi chú. Chính sách, điều khoản: chỉ Việt và Anh là bản có giá trị, không dịch máy; ngôn ngữ khác hiện bản tiếng Anh kèm ghi chú.
- Xuất PDF trên Android dùng bộ dựng chữ của chính máy (PdfDocument + StaticLayout, `MarkdownPdf.kt`): ghép chữ đúng cho mọi bộ chữ máy hiển thị được (Thái, Ả Rập và các chữ phải sang trái, chữ Ấn, Myanmar, Khmer, Lào, Sinhala, Hán, Nhật, Hàn), trộn nhiều thứ tiếng trong một dòng, không đóng gói phông, không tải gì. Chữ Hán trong họp tiếng Nhật lấy nét Nhật. Nếu máy không dựng được thì quay về bản Dart cũ (chỉ đúng cho Latin, Kirin, Hy Lạp, Hán, Nhật, Hàn).
- Kiểm tra: workflow "MeetNote Lite PDF scripts" chạy máy Android ảo (Android 7 và 14), in một câu mẫu cho cả 53 ngôn ngữ (`android/app/src/androidTest/assets/script_samples.md`) ra PDF rồi ra ảnh để soát bằng mắt.
- Word: dòng tiếng Ả Rập, Ba Tư, Urdu, Pashto, Uyghur được đánh dấu phải sang trái; cỡ chữ và chữ đậm đặt cả cho chữ phức tạp (szCs, bCs). Khoảng cách dòng để Word tự tính nên chữ cao không bị cắt.

## Cập nhật: micro cho mọi máy Android, lọc ồn, không đứng máy (14/12/2026)
Nhắm mọi máy Android từ Android 7 (minSdk 24) đến máy cao cấp, không chỉ S25.

- **Đo máy khi mở app** (`DeviceAudio`, `NativeRecorder.kt`): số micro trong máy (Android 9 trở lên), có nguồn thu thô (UNPROCESSED) không, có bộ lọc ồn / tự chỉnh âm lượng / khử vọng của máy không, số nhân, bộ nhớ, máy Android Go. Lưu trên máy để màn ghi âm có ngay. Xếp máy: **yếu** (Android Go, dưới ~3 GB hoặc ≤4 nhân), **mạnh** (≥~5 GB và ≥8 nhân), còn lại **vừa**.
- **Chế độ micro** (Cài đặt và màn ghi âm, mặc định "Họp gần"):
  - *Họp gần* (1–3 người gần máy, hoặc tai nghe): nguồn VOICE_RECOGNITION, không bật hiệu ứng của máy, nâng tiếng tối đa +12 dB khi chép.
  - *Phòng họp, nói xa*: máy nhiều micro dùng nguồn CAMCORDER (thu cả phòng), máy một micro giữ VOICE_RECOGNITION; bật tự chỉnh âm lượng của máy nếu có; nâng tiếng xa tối đa +24 dB khi chép.
  - Cắm micro ngoài (dây, USB): coi như họp gần và ưu tiên micro đó. Micro Bluetooth vẫn đi đường ghi cũ.
  - Máy không mở được nguồn đã chọn thì lùi về VOICE_RECOGNITION rồi MIC. Nguồn thực dùng được lưu vào cuộc họp.
- **Lọc ồn trên máy**: GTCRN (MIT, 0,5 MB, `assets/models/gtcrn_simple.onnx`, bản ONNX của k2-fsa/sherpa-onnx) chạy bằng sherpa-onnx có sẵn, sau đó cân âm lượng (`evenLevel`: không nâng chỗ im lặng, đổi mức mượt, chặn vỡ tiếng). **File ghi âm gốc không bao giờ bị sửa**: chỉ bản đưa vào bộ chép lời được lọc. Mỗi cuộc họp có công tắc "Lọc ồn trước khi chép" (menu ⋮) để chép lại từ âm gốc. Cuộc họp cũ giữ cách cũ (không lọc).
- **Theo sức máy**: yếu lọc 1 luồng và không chép trong lúc đang ghi; vừa và mạnh lọc 2 luồng; khi không ghi, bộ chép dùng 2 luồng (yếu) hoặc 4 luồng. Nếu lọc chậm hơn 0,35 lần độ dài âm thanh (đo sau 30 giây đầu), phần còn lại chỉ cân âm lượng và ghi vào thống kê "denoiseSkipped".
- **Không đứng máy khi ghi** (Android): luồng ghi riêng ưu tiên âm thanh (URGENT_AUDIO) đọc khung 100 ms, bộ đệm 1 giây, ghi WAV từng phần 5 phút (cập nhật đầu file mỗi 2 giây nên tắt ngang vẫn mở được), giao diện và chép lời ở luồng khác; ghi vẫn chạy trong dịch vụ nền có thông báo như trước. Theo dõi: chờ quá 1 giây = "khựng", micro hỏng = mở lại (quá 5 lần thì dừng và báo); số lần và tổng giây khựng hiện trên màn ghi, ghi vào thống kê (nếu bật) theo chế độ và sức máy.
- **Gợi ý micro ngoài**: ở chế độ nói xa, máy một micro hoặc máy yếu hiện lời khuyên dùng micro cài áo / micro hội nghị USB.
- **Thống kê thêm** (chỉ khi người dùng bật): `recordGaps` (khựng/mở lại) và `denoiseSkipped`, kèm chế độ và mức máy, ví dụ `stall.far_low`. Chính sách riêng tư VI/EN và bản khai Play đã cập nhật.
- **Giấy phép**: GTCRN mã MIT (Rong Xiaobin), bản ONNX từ sherpa-onnx (Apache-2.0), đã thêm vào màn Giấy phép. Mô hình được huấn luyện trên DNS Challenge 3 và VCTK-DEMAND: **ghi chú cho luật sư** xem điều khoản bộ dữ liệu có ảnh hưởng tới trọng số dùng thương mại không (nhiều bên vẫn dùng thương mại, nhưng cần xác nhận).
- **Chưa thử**: máy thật (đặc biệt máy yếu, Android 7–8), so sánh CAMCORDER với VOICE_RECOGNITION trong phòng họp thật, tốc độ lọc trên máy yếu, phát hiện khựng trên máy thật.

### Kế hoạch iOS (chưa làm)
- AVAudioSession category `.playAndRecord`, mode `.measurement` cho "Họp gần" (âm sạch nhất cho chép lời) và `.voiceChat` hoặc `setVoiceProcessingEnabled(true)` trên AVAudioEngine input node cho "Phòng họp, nói xa" (lọc ồn, tự chỉnh âm lượng, khử vọng của Apple, miễn phí). Chọn micro hướng (`preferredDataSource` / polar pattern) trên iPhone có nhiều micro.
- Dùng chung GTCRN + `evenLevel` qua sherpa-onnx (có bản iOS). Ghi trong luồng âm thanh của AVAudioEngine, chia file như Android, nền bằng background mode "audio".

### Kế hoạch Windows (máy tính, chưa làm)
- WASAPI (shared mode, 16 kHz mono), category Communications để Windows bật xử lý giọng nói của driver khi ở chế độ nói xa; chế độ gần dùng Raw nếu driver hỗ trợ. Cùng GTCRN + `evenLevel`, sherpa-onnx có bản Windows.
- **Windows Phone: ngoài phạm vi.** Microsoft đã ngừng hỗ trợ Windows 10 Mobile từ tháng 1/2020, không còn cửa hàng ứng dụng.
