# Rà soát pháp lý MeetNote Lite (bản nháp cho luật sư)

Ngày 14/12/2026, cập nhật 15/12/2026 (sao lưu Google Drive, quảng cáo, gói bỏ quảng cáo). Đây là phân tích kỹ thuật để luật sư rà soát, không phải ý kiến pháp lý.

## 1. Mô hình dữ liệu (điểm mạnh nhất về pháp lý)

- Nhà phát triển không nhận, không lưu, không truy cập bản ghi âm hay lời chép. Không có máy chủ, tài khoản, thống kê. Bản sao lưu (nếu người dùng bật) nằm trong Google Drive của chính người dùng. Quảng cáo do SDK của Google, không nhận nội dung cuộc họp.
- Vì vậy phần lớn nghĩa vụ của bên kiểm soát/xử lý dữ liệu theo Luật Bảo vệ dữ liệu cá nhân 91/2025/QH15 (hiệu lực 01/01/2026) và Nghị định 356/2025/NĐ-CP, cũng như Luật APPI của Nhật, có thể không phát sinh với nhà phát triển. Luật sư cần xác nhận cách hiểu này.
- Người dùng là người thu thập dữ liệu của người tham gia họp, nên trách nhiệm xin đồng ý thuộc về người dùng. App nhắc ở lần đầu mở và ở mỗi lần ghi.

## 2. Các rủi ro và cách đã giảm

| Rủi ro | Đã làm trong app | Còn lại |
|---|---|---|
| Ghi âm người khác không xin phép (VN: Bộ luật Dân sự 2015 Điều 38, Luật BVDLCN; JP: ghi âm khi chính mình tham gia thường không bị cấm nhưng dùng, công bố có thể xâm phạm quyền riêng tư) | Đồng ý điều khoản lần đầu; thông báo trên màn ghi âm; điều khoản quy trách nhiệm cho người dùng; app luôn hiện thông báo khi đang ghi (không ghi lén được) | Luật sư xác nhận lời nhắc đã đủ, có cần thêm xác nhận mỗi lần ghi không |
| Đặc điểm giọng nói có thể bị coi là dữ liệu sinh trắc học (dữ liệu nhạy cảm) | Chỉ tính tạm trong bộ nhớ để gom câu theo người nói, không lưu, không dùng nhận diện danh tính; ghi rõ trong chính sách | Luật sư xác nhận cách làm này không phải "xử lý dữ liệu sinh trắc học" cần đánh giá tác động |
| Lời chép sai dẫn tới thiệt hại | Lời nhắc độ chính xác ở lần đầu và trên mỗi lời chép; điều khoản loại trừ dùng làm chứng cứ, y tế, bản dịch chính thức; giữ bản gốc khi sửa | Mức giới hạn trách nhiệm được phép theo Luật Bảo vệ quyền lợi người tiêu dùng 2023 |
| Người dùng gửi lời chép cho ChatGPT, Gemini, Claude | Lời nhắc màu đỏ trong màn Gửi cho AI; app không tự gửi, người dùng chọn; chính sách nêu bên thứ ba tự chịu trách nhiệm | Không có |
| Dữ liệu bị sao lưu lên đám mây ngoài ý muốn | Tắt sao lưu Android | Không có |
| Bộ chép lời của Google | Chạy chế độ trên máy; chính sách nêu rõ dùng dịch vụ của Google theo điều khoản của Google | Luật sư đọc điều khoản dịch vụ nhận dạng giọng nói của Google cho app thương mại có quảng cáo và ngôn ngữ đang thử nghiệm (tiếng Việt) |
| Giấy phép mô hình và thư viện | Chỉ dùng Apache-2.0 và MIT; có trang Giấy phép mã nguồn mở trong app | Kiểm tra cuối danh sách giấy phép trước khi phát hành |
| Mô hình lọc ồn GTCRN | Mã và trọng số theo MIT (Rong Xiaobin), bản ONNX của sherpa-onnx (Apache-2.0); có trong màn Giấy phép; chỉ chạy trên máy, không sửa file ghi âm gốc | Mô hình được huấn luyện trên bộ DNS Challenge 3 và VCTK-DEMAND: xác nhận điều khoản các bộ dữ liệu này không hạn chế dùng trọng số trong app thương mại |
| Chứng chỉ gốc công khai (11 cái, lib/net_roots.dart) | Lấy từ danh sách gốc của Mozilla (gói certifi 2026.10.18), chỉ để máy Android cũ (7.0) kiểm tra được trang tải gói và phông; không gửi gì đi | Không cần việc gì thêm; cập nhật khi một gốc hết hạn (sớm nhất 2035) |
| Trẻ em | Đồng ý "từ 18 tuổi"; chính sách nêu không hướng tới trẻ em | Đặt đối tượng 18+ trên Google Play |
| Báo cáo thống kê gửi qua email tới support@wtemple.app: nhà phát triển nhận địa chỉ email người gửi và các con số | Mặc định tắt; người dùng xem toàn bộ thư và người nhận trước; app chỉ mở ứng dụng email, người dùng tự bấm Gửi; chính sách nêu mục đích, thời hạn giữ 24 tháng, quyền xoá; không dùng email để quảng cáo | Xác nhận vai trò bên kiểm soát dữ liệu với thư nhận được và nghĩa vụ đi kèm; thời hạn giữ; nhà cung cấp hộp thư (chuyển dữ liệu ra nước ngoài) |
| Sao lưu Google Drive: bản ghi âm có giọng người khác được lưu lên dịch vụ đám mây của Google | Mặc định tắt; người dùng tự bật và đăng nhập; quyền drive.file; có thể tắt sao lưu bản ghi âm; chính sách mục 7 nêu rõ; ngắt kết nối không xoá bản trên Drive (người dùng tự xoá) | Xác nhận lưu vào tài khoản của chính người dùng không biến nhà phát triển thành bên xử lý; có cần nhắc người dùng về đồng ý của người tham gia khi lưu đám mây; chuyển dữ liệu ra nước ngoài (máy chủ Google) |
| Quảng cáo AdMob: SDK thu thập IP, tương tác, chẩn đoán, mã nhóm ứng dụng | Cách ly trong `lib/ads/` có test; không cá nhân hoá; hộp đồng ý UMP; ẩn khi ghi âm; không hiện ở màn cuộc họp; gỡ AD_ID | Nội dung hộp đồng ý UMP cho VN/JP; APPI về cung cấp dữ liệu cho bên thứ ba ở nước ngoài; có nên giữ gỡ AD_ID |
| Gói bỏ quảng cáo trả một lần | Google Play xử lý thanh toán và hoàn tiền; app chỉ lưu "đã mua"; có Khôi phục giao dịch; không kiểm tra trên máy chủ | Điều khoản hoàn tiền, Luật Bảo vệ quyền lợi người tiêu dùng; Nhật: Luật giao dịch thương mại đặc định (trang hiển thị người bán) |

## 3. Khai báo trên cửa hàng (gợi ý, luật sư và người phát hành kiểm tra)

**Google Play, mục An toàn dữ liệu:** xem bản nháp chi tiết ở `docs/PLAY_DATA_SAFETY.md`. Dữ liệu chỉ xử lý trên máy không phải khai là "thu thập". Riêng báo cáo gửi qua email, bản nháp đề xuất khai thận trọng là có thu thập (địa chỉ email, số liệu hiệu năng ứng dụng), tuỳ chọn, không chia sẻ. Đã khai lại cho sao lưu Drive (tuỳ chọn) và dữ liệu do SDK quảng cáo thu thập (vị trí gần đúng, tương tác, chẩn đoán, mã thiết bị; có chia sẻ với Google).

**Google Play, khác:** khai báo dịch vụ nền loại micro kèm video quay màn hình ghi âm; quyền miễn tối ưu pin cần giải thích (ghi âm họp dài); đối tượng 18+; xếp hạng nội dung; đường dẫn chính sách quyền riêng tư công khai (cần một trang web, ví dụ GitHub Pages).

**App Store (khi làm iOS):** nhãn quyền riêng tư phải khai dữ liệu quảng cáo (không còn "Data Not Collected"); câu giải thích quyền micro và nhận dạng giọng nói.

## 4. Việc cần luật sư

1. Điền tên pháp nhân phát hành, luật áp dụng và nơi giải quyết tranh chấp trong điều khoản. Email liên hệ đã điền: support@wtemple.app (cần chắc hộp thư này đang nhận thư).
2. Xác nhận nhà phát triển không phải bên kiểm soát dữ liệu theo Luật 91/2025/QH15 và Nghị định 356/2025/NĐ-CP khi app không gửi dữ liệu về máy chủ; có cần hồ sơ đánh giá tác động không.
3. Xác nhận cách xử lý đặc điểm giọng nói tạm thời không bị coi là xử lý dữ liệu sinh trắc học.
4. Lời nhắc xin đồng ý ghi âm đã đủ theo luật Việt Nam và Nhật chưa; có cần tick xác nhận mỗi lần ghi.
5. Mức giới hạn trách nhiệm và miễn trừ được phép với người tiêu dùng ở Việt Nam và Nhật.
6. Điều khoản dịch vụ nhận dạng giọng nói của Google (và ML Kit nếu dùng) cho app thương mại có quảng cáo, nhất là ngôn ngữ đang thử nghiệm.
7. Nếu phát hành ở Nhật: bản chính sách và điều khoản tiếng Nhật, quy định APPI về chuyển dữ liệu ra nước ngoài (khi có quảng cáo).
8. Quảng cáo đã có khung: duyệt chính sách bản 4 mục 9, nội dung hộp đồng ý UMP, khai báo Play theo `docs/PLAY_DATA_SAFETY.md`.
9. Báo cáo gửi qua email: với thư nhận ở support@wtemple.app, nhà phát triển là bên kiểm soát dữ liệu (địa chỉ email). Xác nhận nghĩa vụ theo Luật 91/2025/QH15 (thông báo, thời hạn lưu 24 tháng có hợp lý không, cách xử lý yêu cầu xoá), việc chuyển ra nước ngoài nếu hộp thư đặt máy chủ ở nước ngoài, và APPI nếu người dùng ở Nhật.
10. Chọn cách khai báo An toàn dữ liệu Google Play cho báo cáo email (khai thận trọng hay không khai) theo `docs/PLAY_DATA_SAFETY.md`.
11. Sao lưu Google Drive: duyệt chính sách bản 4 mục 7–8; xác nhận vai trò nhà phát triển; nội dung màn xin quyền Google (OAuth) và trang chủ, chính sách công khai mà Google yêu cầu.
12. Gói bỏ quảng cáo: điều khoản bản 4 mục 5; chính sách hoàn tiền; với Nhật, trang 特定商取引法に基づく表記.
