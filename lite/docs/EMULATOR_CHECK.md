# Kiểm tra trên máy ảo Android (15/12/2026)

Chạy bằng workflow "MeetNote Lite emulator check" (`.github/workflows/lite-emulator.yml`), app thật trên máy ảo Android 14 (bản đầy đủ) và Android 7 (bản ngắn). Lần chạy qua hết: 49449360622.

## Kết quả
- Tải gói Tiếng Việt và Dolphin: được trên cả hai (khoảng 1 phút mỗi gói).
- Ghi âm qua màn hình thật, bấm nút ngôn ngữ VI → JA → VI giữa chừng: ghi đủ, không có khoảng trống, hai lần đổi đúng thời điểm.
- Cuộc họp Việt–Nhật–Việt: mỗi đoạn được gắn đúng ngôn ngữ; tiếng Việt sai 0%, tiếng Nhật sai 2,4% ký tự.
- Từ của mình: từ cho mọi cuộc họp có ở cả hai dự án, từ của dự án A chỉ có ở dự án A, bản gốc giữ nguyên.
- Nút "Gửi báo cáo qua email": mở Gmail; không có ứng dụng thư thì chép thư vào bộ nhớ tạm và báo; ứng dụng thư nhận đúng địa chỉ, tiêu đề và nội dung (chỉ con số).
- Màn hình 11 ngôn ngữ (ar, ur, my, th, km, lo, si, hi, ta, ja, vi): không có lỗi bố cục.

## Giả lập phòng họp (không thay được thử micro thật)
Giọng đọc mẫu Google FLEURS (CC-BY 4.0), thêm vang phòng, giọng ở xa nhỏ đi 20 dB, tạp âm (tiếng ồn hồng, tiếng người nói nền, tiếng ù 100 Hz). Tỉ lệ sai: tiếng Việt theo từ, tiếng Nhật theo ký tự.

| Điều kiện | VI gốc | VI gần + lọc | VI xa + lọc | JA gốc | JA gần + lọc | JA xa + lọc |
|---|---|---|---|---|---|---|
| Nói gần, yên tĩnh | 5,2% | 5,2% | 5,2% | 14,2% | 11,6% | 12,3% |
| Xa, ồn nhẹ (SNR 20) | 15,0% | 16,3% | 14,4% | 47,0% | 48,3% | 44,4% |
| Xa, ồn vừa (SNR 10) | 78,4% | 65,4% | 66,0% | 70,5% | 62,9% | 66,2% |
| Xa, ồn nặng (SNR 5) | 100% | 81,7% | 75,2% | 98,0% | 86,8% | 80,1% |

Lọc ồn làm chép chậm gần gấp đôi (vẫn nhanh hơn thời gian thực nhiều lần trên máy ảo 4 nhân). Trên máy ảo chỉ thử được phần xử lý sau khi thu; nguồn micro (CAMCORDER, VOICE_RECOGNITION) cần máy thật.

## Lỗi tìm thấy và đã sửa
- Android 7.0 không tải được gói chép lời và phông PDF (máy thiếu chứng chỉ gốc mới): app mang theo 11 chứng chỉ gốc công khai.
- Tên bộ chép lời trong cuộc họp giữ ngôn ngữ lúc chép: nay lưu mã và hiện theo ngôn ngữ hiển thị.
- Giao diện viết từ phải sang trái: lời chép tiếng Việt/Nhật bị canh phải, tiêu đề Latin bị cắt sai đầu; nay mỗi dòng theo hướng của chính nó.

- Dolphin đôi khi ra chữ Trung, Hindi, Nga, Hàn khi tiếng Nhật bị ồn nặng: dòng tiếng Nhật nay bỏ chữ thuộc bảng chữ tiếng Nhật không dùng, và bỏ cụm chữ Hán có ký tự tiếng Nhật không có (chữ Trung giản thể như 现, 这, 边). Chữ Latin (tên riêng, EMO), số, dấu câu giữ nguyên. Bản gốc của bộ chép lời không đổi, khôi phục được.

## Lọc chữ sai hệ (12 phép thử tiếng Nhật trong phòng giả lập, Android 14)
- Chữ sai hệ trong lời chép: 104 ký tự trước lọc, 0 sau lọc.
- CER gần như không đổi (một ô giảm 12,3 → 11,9): chữ rác thường đứng chỗ chữ bị nghe sót, nên bỏ đi lời dễ đọc hơn nhưng chỗ sót vẫn tính là lỗi.
- Không có chữ thật nào bị bỏ trong bản thu gần (CER ở điều kiện close giữ nguyên).

## Còn mở
- Chữ Trung chỉ dùng ký tự chung với tiếng Nhật (ví dụ 好啦) và chữ Latin vô nghĩa (habisEN, Tanggal) vẫn lọt.
- Một cụm chữ Trung dính liền chữ Hán thật thì mất cả cụm (记录後 → mất cả 後).
