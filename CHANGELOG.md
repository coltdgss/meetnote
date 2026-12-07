# Nhật ký thay đổi

Bản build tự động có số build (số lần chạy CI) trong release *latest-build* và *latest-windows*. Các phiên bản đánh số (`v0.2.0`…) được phát hành khi tạo tag `v*`.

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
