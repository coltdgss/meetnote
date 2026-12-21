# Nhật ký thay đổi

Bản build tự động có số build (số lần chạy CI) trong release *latest-build* và *latest-windows*. Các phiên bản đánh số (`v0.2.0`…) được phát hành khi tạo tag `v*`.

## Chưa phát hành

### Điều khoản sử dụng, Chính sách quyền riêng tư, đồng ý lần đầu
- Lần đầu mở app: màn hình chào với Điều khoản sử dụng và Chính sách quyền riêng tư (tiếng Việt, Nhật, Anh; ngôn ngữ khác hiện bản tiếng Anh), đổi ngôn ngữ ngay tại chỗ, và 4 cam kết phải tick từng cái: đủ 16 tuổi + đồng ý điều khoản; xin phép trước khi ghi, không ghi lén; AI có thể sai; dữ liệu gửi tới AI bằng key của mình, tự trả phí. Chỉ khi tick đủ mới bấm được "Đồng ý và tiếp tục". "Không đồng ý" thì thoát app.
- Điều khoản có số phiên bản. Phiên bản, thời điểm đồng ý và lịch sử các lần đồng ý được lưu trên máy. Khi điều khoản đổi (tăng `legalVersion` trong lib/legal.dart), app hỏi lại mọi người.
- Cài đặt → Giới thiệu → "Điều khoản & quyền riêng tư": đọc lại 2 văn bản, hướng dẫn ghi âm hợp pháp, và xem đã đồng ý phiên bản nào, lúc nào.
- Văn bản nằm ở assets/legal/ và cũng là trang công khai cho Google Play (privacy_en.md). Thay cho bản nháp chính sách cũ (có mục quảng cáo AdMob, app không có).
- Nhà phát hành ghi bằng tiếng Anh trong mọi văn bản: GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD), Hanoi, email support@wtemple.app. App hướng tới khách hàng nước ngoài nên bản tiếng Anh là bản gốc (được ưu tiên khi các bản khác nhau) và là trang mặc định trên web. Dẫn đúng Luật Bảo vệ dữ liệu cá nhân 91/2025/QH15 và Nghị định 356/2025/NĐ-CP.
- Trang công khai https://coltdgss.github.io/meetnote/ dựng tự động từ assets/legal/ (tool/legal_pages.py, workflow legal-pages), dùng cho Google Play và màn hình xin quyền Google. Bản nháp khai báo Data safety cho Google Play: docs/PLAY_DATA_SAFETY.md.

### Cài đặt dạng menu, gọn hơn
- Màn hình Cài đặt giờ là một menu ngắn: thẻ "Sẵn sàng ghi họp" (hoặc "Cần thêm API key", chạm để nhập) và 7 dòng: AI & tài khoản, Ngôn ngữ, Ghi âm, Biên bản, Người & từ ngữ, Sao lưu & khôi phục, Giới thiệu. Mỗi dòng ghi lựa chọn hiện tại.
- Mỗi dòng mở trang riêng: lựa chọn chính ở trên, phần ít dùng gập vào "Nâng cao".
- Trang AI chỉ hiện key mà lựa chọn hiện tại cần; key khác, chọn từng hãng, tự chuyển AI, giới hạn chi phí và model nằm trong Nâng cao. Các bộ AI gợi ý gom thành một danh sách chọn.
- Nút tìm cài đặt (gõ có dấu hay không dấu đều được); chọn kết quả sẽ mở đúng trang, mở sẵn Nâng cao nếu cần.

### Chuyển nhanh ngôn ngữ ngay cạnh nút ghi
- Cạnh nút Ghi âm có nút "VI | JA": bấm 1 lần để đổi ngôn ngữ nói. Ngôn ngữ đang dùng được tô màu.
- Nút này cũng có trên màn hình đang ghi (cạnh nút tạm dừng) và luôn hiện trong suốt buổi ghi. Đổi giữa chừng thì chép lời trực tiếp mở phiên mới bằng ngôn ngữ mới; lời đang nghe dở của phiên cũ vẫn được giữ.
- App nhớ đổi ngôn ngữ ở giây thứ mấy. Sau buổi họp, các đoạn chép lời bị sót được nhận diện bằng đúng ngôn ngữ của đoạn đó; nếu phải chép lại cả file thì app để AI tự nhận ngôn ngữ.
- Cài đặt → Ngôn ngữ: chọn 2 ngôn ngữ hay dùng (mặc định Tiếng Việt và 日本語).

### Cài đặt sắp xếp lại theo 4 khu
- Cài đặt chia thành 4 khu có tiêu đề: **Chung** (ngôn ngữ), **AI** (gói & dịch vụ AI, API key, chi phí & giới hạn, model nâng cao), **Ghi âm & biên bản** (ghi âm, phân tích, người tham gia, ngữ cảnh, tự học), **Dữ liệu & ứng dụng** (sao lưu, giới thiệu).
- Mọi lựa chọn AI nằm chung một chỗ: "Chép lời trực tiếp khi họp", "Gói ngôn ngữ trên máy" và "Phân tích khi nào" chuyển từ nhóm Ghi âm sang nhóm Gói & dịch vụ AI (mục con "Trong lúc họp").
- "Hỏi tuỳ chọn trước khi ghi" và "Lấy tên từ lịch" chuyển từ Phân tích sang Ghi âm. "Sao lưu & khôi phục" tách khỏi nhóm API key thành mục riêng.
- Nhóm đang đóng hiện một dòng tóm tắt lựa chọn hiện tại (ví dụ "Có phí · AssemblyAI + Gemini", "Đã nhập 2 key", ngôn ngữ họp/biên bản).

### Micro và âm thanh máy tách riêng (chế độ "Cả hai")
- Khi dùng loa ngoài, micro không còn thu lại tiếng loa thành tiếng vọng: app học xem micro nghe loa to cỡ nào rồi hạ micro xuống khi nó chỉ nghe tiếng loa. Khi có người nói vào micro, kể cả nói chen, micro vẫn được giữ nguyên. Đeo tai nghe thì gần như không có gì thay đổi.
- Lúc ghi âm, app lưu thêm độ to của từng bên (micro và âm thanh máy), mỗi 0,1 giây, vào file nhỏ `channels.lvl` (vài KB mỗi phút) đặt cạnh file ghi âm.
- Sau khi chép lời, app dùng file này để biết ai nói vào micro ("Bạn (micro)") và ai ở trong cuộc gọi ("họp online"). Nếu dịch vụ chép lời gộp bạn và người bên kia làm một người nói, app tách họ ra lại. Báo cáo AI cũng được cho biết ai là người ghi và ai là người bên kia.
- File gửi đi chép lời vẫn là một kênh: AssemblyAI và Soniox tính tiền gấp đôi khi gửi hai kênh, còn Gemini thì gộp hai kênh lại làm một.

### Bản tóm tắt liền mạch, đủ ý hơn
- "Bức tranh toàn cảnh" (mỏ neo cho mọi phần) chi tiết hơn: ai là ai và thuộc bên nào, mạch câu chuyện chia theo giai đoạn (mỗi giai đoạn nối với giai đoạn trước/sau ra sao), các dữ kiện quan trọng (tên, số liệu, ngày). Mọi phần báo cáo được dặn bám theo mỏ neo này.
- Thêm bước tổng hợp cuối: đọc bản ghi cùng tất cả các phần rồi viết lại phần Tóm tắt thành một câu chuyện nhiều đoạn, có nguyên nhân và kết quả, thay vì liệt kê chủ đề.
- Tóm tắt và phần Khách hàng & rủi ro dùng model chính (trước là model nhanh, ví dụ Gemini Flash-Lite); chỉ Timeline dùng model nhanh.
- Gói miễn phí cũng viết báo cáo theo phần (chạy lần lượt để không vượt giới hạn mỗi phút) thay vì nhồi tất cả vào một câu trả lời.
- Câu trả lời bị cắt vì quá dài: hỏi lại với nhiều chỗ hơn trước, chỉ rút gọn khi vẫn không đủ, và báo cáo hiện dòng cảnh báo phần nào đã bị rút gọn.
- Phân tích lại mà một phần lỗi: phần đó giữ bản cũ thay vì làm trống báo cáo.

### Sửa xung đột khi nhiều việc chạy cùng lúc
- Đồng bộ Drive lúc một cuộc họp đang xử lý không còn xoá cuộc họp đó trên Drive (và trên máy khác).
- Sửa tay (tên người nói, dòng, tiêu đề) trong lúc app đang xử lý không còn bị ghi đè.
- Undo không còn đưa báo cáo cũ quay lại khi đã có báo cáo mới.
- Dọn audio lên Drive bỏ qua cuộc họp đang mở; file bị khoá (Windows) không làm dừng việc dọn các file khác.

### Không để AI bịa lời từ khoảng im lặng
- Khi ghi âm, app ghi lại chỗ nào có tiếng đủ to để là giọng nói. Bản ghi im lặng hoàn toàn không được gửi đi chép lời (không tốn tiền) và báo "Không phát hiện giọng nói".
- Câu chép lời nằm trong khoảng im lặng bị bỏ, cả khi chép trực tiếp lẫn sau cuộc họp. Nếu giờ giấc của AI lệch nhiều (họp dài) thì không lọc theo im lặng để khỏi mất lời thật.
- Bỏ các câu AI hay tự bịa ("Hãy subscribe cho kênh…", "Cảm ơn các bạn đã theo dõi", "ご視聴ありがとうございました"…).
- Gemini được dặn chỉ viết lời nghe rõ, không đoán, không mô tả bản ghi, và trả về rỗng khi không ai nói.

### Đánh giá và báo lỗi chép lời
- Cuối tab Chép lời có "Bản chép lời này có đúng không?" với 👍/👎 và nút "Báo lỗi": chọn loại lỗi, ghi chú, tuỳ chọn kèm nội dung; app lưu file báo cáo (không có key, không có âm thanh) rồi mở bảng chia sẻ.

### Họp dài: không mất dữ liệu
- Bộ nhớ: app kiểm tra chỗ trống trước khi ghi (không đủ 5 phút thì không bắt đầu), báo khi chỉ còn dưới 30 phút, và tự dừng, giữ phần đã ghi trước khi bộ nhớ đầy. Lỗi ghi file không còn làm mất âm thầm phần còn lại.
- Micro ngừng gửi tiếng (app khác chiếm, luồng micro tự đóng) khi chép trực tiếp: hiện cảnh báo, tự mở lại micro, và chèn im lặng để giờ giấc của file, bản chép lời và đồng hồ vẫn khớp.
- Vuốt tắt app khỏi danh sách gần đây không còn dừng cuộc ghi: phần chạy app được giữ lại, mở app lại thấy cuộc ghi vẫn đang chạy.
- Tải file lên: Gemini tải từng khúc 8 MB và nối tiếp khi rớt mạng; thời gian chờ tăng theo dung lượng; AssemblyAI tự tải lại khi lỗi.
- Gemini chép lời họp dài: phần bị quá tải (429/503) được hỏi lại; các phần đã xong được lưu, chạy lại chỉ làm phần còn thiếu.
- Hết giờ chờ AI không còn bị coi là mất mạng (không tự chạy lại 3 lần, tốn tiền 3 lần); phân tích hết giờ được hỏi lại một lần với câu trả lời ngắn hơn.

### Họp dài: rẻ hơn, nhanh hơn
- Gemini chép lời họp dài: mỗi phần 30 phút được cắt ra trên máy (không mã hoá lại) và gửi riêng, thay vì gửi cả file cho mỗi phần. Họp 3 giờ giảm khoảng 6 lần token âm thanh, ít gặp lỗi 429, giờ giấc ở chỗ nối chính xác hơn. Nếu không cắt được (file nhập dạng khác, máy tính) thì gửi cả file một lần như trước.
- Claude, Gemini và OpenAI trả lời theo kiểu nhận dần (streaming): kết nối không bị bỏ trống nhiều phút nên mạng di động không ngắt; không còn giới hạn 10 phút cho cả câu trả lời, chỉ giới hạn khoảng lặng.
- Gom giọng trên máy: nạp mô hình giọng một lần cho mỗi 100 câu thay vì mỗi câu một lần.
- Sau khi xử lý xong, file WAV của chép trực tiếp (khoảng 115 MB mỗi giờ) được nén sang Opus 24 kbit/s (khoảng 11 MB mỗi giờ) ngay trên máy; nếu máy không có bộ mã Opus thì dùng AAC. Chỉ nén khi không còn đoạn nào cần chép bù, và chỉ thay file khi bản nén đủ độ dài.

### Họp dài: tiết kiệm chi phí
- Gemini dùng mô hình rẻ `gemini-3.5-flash-lite` cho việc nhẹ (dò thuật ngữ, các phần báo cáo nhanh); nếu Google không còn mô hình đó thì tự quay về mô hình chính.
- Chép trực tiếp: nếu dịch vụ đã chọn chưa có key, app dùng dịch vụ rẻ nhất đã có key (Soniox, rồi AssemblyAI, rồi Gemini).

### Dùng gói Claude / Gemini đã trả tiền, hỏi đáp chính xác hơn
- Mục mới trong menu cuộc họp: *Phân tích bằng app Claude / Gemini*. App gửi file bản chép lời kèm sẵn lời nhắc phân tích (tóm tắt, logic, timeline, trích dẫn [#N]) sang app Claude hoặc Gemini, và chép lời nhắc vào bộ nhớ tạm. Gói Claude Max, Gemini Plus không kèm key API, nên đây là cách phân tích bằng gói đó mà không tốn tiền API.
- Hỏi các cuộc họp: ngoài báo cáo, app tìm trên máy các đoạn bản chép lời khớp nhất với câu hỏi (không dấu vẫn tìm được, tiếng Nhật tìm theo cặp chữ) và gửi kèm cho AI, nên câu trả lời có chi tiết thật và trích được nguồn.

### Báo cáo giữ trọn bối cảnh, gửi báo lỗi
- Báo cáo vẫn đọc toàn bộ bản chép lời trong một lần. Trước tiên AI viết *Bức tranh toàn cảnh* (mục đích, diễn biến, kết quả, các kết luận chính, mỗi kết luận có trích dẫn dòng gốc). Sau đó tóm tắt, phân tích logic và timeline được viết theo đúng bức tranh đó, nên các phần không mâu thuẫn nhau.
- Quyết định bị đổi hoặc chỉ tạm thời được đánh dấu rõ, kèm điều đã thay thế nó.
- Bản chép lời quá dài so với giới hạn của AI: app ghi chú từng phần (mỗi phần được đọc cùng ghi chú của các phần trước, giữ số dòng và trích dẫn), rồi viết báo cáo từ các ghi chú đó.
- Cài đặt → Giới thiệu → *Gửi báo lỗi*: gom nhật ký lỗi, phiên bản, máy, các bước xử lý và AI đã dùng vào một file (không có key, âm thanh, tiêu đề hay nội dung họp), lưu vào Download/MeetNote và mở bảng chia sẻ.

## 0.2.0

### Độ tin cậy
- AssemblyAI: nếu app bị tắt khi đang chờ bản ghi, lần sau app chờ tiếp đúng công việc đó, không tải lên và không trả tiền lại.
- Cuộc họp bị kẹt ở "đang xử lý" vì app bị tắt sẽ tự tiếp tục, hoặc hiện nút Thử lại.
- Gemini: cuộc họp trên 40 phút được nhận diện theo từng phần khoảng 30 phút, giữ nhãn người nói giữa các phần.
- File nhập vào được đọc thời lượng khi nhập.
- Phân tích: cuộc họp dài có ngân sách câu trả lời lớn hơn; câu trả lời bị cắt được hỏi lại một lần, ngắn gọn hơn.

### Phát hành
- Hiện phiên bản, số build và commit trong Cài đặt → Giới thiệu.
- Kiểm tra bản mới: mỗi ngày một lần khi mở app, hoặc bấm *Kiểm tra bản mới*. App chỉ đọc trang release công khai trên GitHub.
- CI: cập nhật các action, huỷ lần chạy cũ khi đẩy commit mới vào PR, e2e thử lại một lần khi emulator bị treo.

## 0.1.0

Bản đầu tiên: ghi âm, nhận diện tiếng Việt/Nhật, tách người nói, tổng hợp, đánh giá logic, timeline, dự án, đồng bộ Google Drive, bản Windows.
