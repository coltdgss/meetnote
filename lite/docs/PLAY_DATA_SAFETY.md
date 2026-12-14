# Bản nháp khai báo "An toàn dữ liệu" trên Google Play – MeetNote Lite

Bản nháp ngày 14/12/2026, khớp với mã trên nhánh `claude/meetnote-lite`. Người phát hành và luật sư kiểm tra trước khi nộp. Khi app thay đổi (nhất là khi thêm quảng cáo), phải khai lại.

## Sự thật về app dùng để trả lời

| Việc app làm | Dữ liệu có rời máy không |
|---|---|
| Ghi âm, chép lời, lưu cuộc họp | Không. Chỉ ở thư mục riêng của app, tắt sao lưu Android |
| Chép lời bằng bộ chép lời của máy (Google, chế độ trên máy) | App đưa âm thanh cho dịch vụ nhận dạng giọng nói trên máy; app không gửi ra mạng. Dịch vụ của Google theo điều khoản của Google |
| Tải gói ngôn ngữ (github.com) và phông chữ PDF dự phòng (fonts.gstatic.com, chỉ khi máy không tự dựng được PDF) | Chỉ tải xuống (GET), không gửi tham số hay dữ liệu người dùng |
| Chia sẻ file, Gửi cho AI | Người dùng tự bấm và tự chọn ứng dụng nhận; app chuyển file cho ứng dụng đó |
| Thống kê chất lượng (mặc định tắt) | Không, chỉ đếm trên máy |
| Gửi báo cáo qua email | App chỉ mở ứng dụng email của người dùng với thư điền sẵn tới support@wtemple.app. Thư chỉ đi khi người dùng bấm Gửi. Nhà phát triển nhận: các con số trong báo cáo, địa chỉ email (và tên hiển thị nếu có) của người gửi |
| Quảng cáo, thống kê, báo lỗi từ xa của bên thứ ba | Không có (test chặn các thư viện này) |
| Tài khoản, vị trí, danh bạ, mã quảng cáo | Không dùng (đã gỡ quyền AD_ID) |

## Câu trả lời đề xuất (cách khai thận trọng, khuyên dùng)

Lý do khai thận trọng: app tự nó không gửi gì, nhưng nhà phát triển có nhận dữ liệu khi người dùng gửi email báo cáo. Khai là "có thu thập, tuỳ chọn" an toàn hơn khai "không thu thập".

**1. App có thu thập hoặc chia sẻ loại dữ liệu người dùng nào không?** Có.

**2. Toàn bộ dữ liệu người dùng được mã hoá khi truyền?** Không trả lời "Có" được một cách chắc chắn: thư đi qua nhà cung cấp email của người dùng và của chúng tôi. Phần lớn dùng mã hoá (TLS) nhưng app không kiểm soát. Đề xuất: "Không" (luật sư xác nhận).

**3. Người dùng có thể yêu cầu xoá dữ liệu?** Có. Gửi email tới support@wtemple.app. Dữ liệu trên máy thì người dùng tự xoá trong app.

**4. Các loại dữ liệu khai báo:**

| Loại (theo Google Play) | Thu thập | Chia sẻ | Tuỳ chọn hay bắt buộc | Mục đích | Xử lý tạm thời |
|---|---|---|---|---|---|
| Thông tin cá nhân > Địa chỉ email | Có, chỉ khi người dùng tự gửi email báo cáo hoặc email liên hệ | Không | Tuỳ chọn | Giao tiếp của nhà phát triển (trả lời người dùng) | Không |
| Thông tin và hiệu suất ứng dụng > Chẩn đoán | Có, các con số trong báo cáo (số lỗi theo loại, cảnh báo âm thanh, số lần ghi âm bị khựng, mức mạnh yếu của máy: yếu/vừa/mạnh) | Không | Tuỳ chọn | Phân tích (cải thiện độ chính xác) | Không |
| Thông tin và hiệu suất ứng dụng > Dữ liệu hiệu suất khác | Có, các con số trong báo cáo (số cuộc họp, số phút, số dòng sửa, theo ngôn ngữ và bộ chép lời) | Không | Tuỳ chọn | Phân tích | Không |
| Âm thanh > Bản ghi giọng nói hoặc âm thanh | Không (chỉ xử lý trên máy) | Không (người dùng tự chia sẻ không tính là chia sẻ) | Không áp dụng | Không áp dụng | Không áp dụng |
| Tệp và tài liệu, Tin nhắn, Vị trí, Danh bạ, Mã thiết bị | Không | Không | Không áp dụng | Không áp dụng | Không áp dụng |

## Cách khai tối thiểu (luật sư cân nhắc)

Theo hướng dẫn của Google, "thu thập" là dữ liệu do app gửi ra khỏi thiết bị. Ở đây ứng dụng email của người dùng gửi thư, không phải MeetNote Lite. Có thể lập luận để khai "Không thu thập, không chia sẻ dữ liệu nào". Rủi ro: nếu Google coi báo cáo email là thu thập, khai sai có thể bị gỡ app. Vì vậy khuyên khai thận trọng ở trên.

## Các khai báo khác trên Play Console

- Đường dẫn chính sách quyền riêng tư công khai: cần đưa `assets/legal/privacy_vi.md` và `privacy_en.md` lên một trang web (ví dụ GitHub Pages hoặc trang của wtemple.app).
- Quyền micro và dịch vụ nền loại micro: kèm video ghi âm; giải thích dùng cho ghi âm họp do người dùng bấm.
- Quyền miễn tối ưu pin (nếu dùng): giải thích để ghi âm họp dài không bị dừng.
- Đối tượng: 18+. Không hướng tới trẻ em.
- Quảng cáo: "Không có quảng cáo" ở bản hiện tại.
- Email liên hệ nhà phát triển trên trang cửa hàng: support@wtemple.app.
