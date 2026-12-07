# Nhật ký thay đổi

Bản build tự động có số build (số lần chạy CI) trong release *latest-build* và *latest-windows*. Các phiên bản đánh số (`v0.2.0`…) được phát hành khi tạo tag `v*`.

## Chưa phát hành

### Họp dài: không mất dữ liệu
- Bộ nhớ: app kiểm tra chỗ trống trước khi ghi (không đủ 5 phút thì không bắt đầu), báo khi chỉ còn dưới 30 phút, và tự dừng, giữ phần đã ghi trước khi bộ nhớ đầy. Lỗi ghi file không còn làm mất âm thầm phần còn lại.
- Micro ngừng gửi tiếng (app khác chiếm, luồng micro tự đóng) khi chép trực tiếp: hiện cảnh báo, tự mở lại micro, và chèn im lặng để giờ giấc của file, bản chép lời và đồng hồ vẫn khớp.
- Vuốt tắt app khỏi danh sách gần đây không còn dừng cuộc ghi: phần chạy app được giữ lại, mở app lại thấy cuộc ghi vẫn đang chạy.
- Tải file lên: Gemini tải từng khúc 8 MB và nối tiếp khi rớt mạng; thời gian chờ tăng theo dung lượng; AssemblyAI tự tải lại khi lỗi.
- Gemini chép lời họp dài: phần bị quá tải (429/503) được hỏi lại; các phần đã xong được lưu, chạy lại chỉ làm phần còn thiếu.
- Hết giờ chờ AI không còn bị coi là mất mạng (không tự chạy lại 3 lần, tốn tiền 3 lần); phân tích hết giờ được hỏi lại một lần với câu trả lời ngắn hơn.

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
