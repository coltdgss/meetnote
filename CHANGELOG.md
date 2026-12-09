# Nhật ký thay đổi

Bản build tự động có số build (số lần chạy CI) trong release *latest-build* và *latest-windows*. Các phiên bản đánh số (`v0.2.0`…) được phát hành khi tạo tag `v*`.

## Chưa phát hành

### Mã định danh app mới: com.gsslabs.meetnote
- Tên gói Android đổi từ `com.meetnote.app` sang `com.gsslabs.meetnote` theo quy chế GSS Labs, trước lần đầu đưa lên Google Play.
- Máy đang cài bản cũ sẽ thấy hai app riêng. Hãy sao lưu (.zip) ở bản cũ, cài bản mới, khôi phục, rồi gỡ bản cũ.
- Đồng bộ Google Drive cần thêm một Android client mới trong Google Cloud với tên gói mới (xem README).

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
