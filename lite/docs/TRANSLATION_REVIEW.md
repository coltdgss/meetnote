# Bản dịch giao diện cần người bản xứ duyệt

Ngày 14/12/2026. Tiếng Việt (`vi`), tiếng Nhật (`ja`) và tiếng Anh (`en`) là bản đã duyệt. 50 ngôn ngữ dưới đây là **bản dịch máy**: đủ khoá, đúng chỗ điền `{...}` (test `i18n_test.dart` kiểm), nhưng chưa có người bản xứ đọc. Trong app chúng có nhãn "Dịch máy". Chính sách và điều khoản không dịch máy: chỉ bản Việt và Anh có giá trị.

Mỗi file: `assets/i18n/<mã>.json`. Khi người duyệt sửa xong một ngôn ngữ, thêm mã vào `reviewedUiLanguages` trong `lib/i18n.dart`.

| Mã | Ngôn ngữ | Điểm cần người duyệt xem kỹ |
|---|---|---|
| zh | Trung (giản thể) | |
| yue | Quảng Đông (phồn thể Hồng Kông, văn viết) | Là văn viết kiểu Hồng Kông, không phải khẩu ngữ |
| ko | Hàn | Trợ từ sau chỗ điền dùng dạng kép 을(를), 이(가) |
| mn | Mông Cổ (Kirin) | Câu có `{lang}` viết dạng "{lang}: …" cho khỏi biến đuôi; từ "Илтгэгч", "текст болгох", "промпт" |
| ug | Duy Ngô Nhĩ (chữ Ả Rập) | Đuôi đứng tách sau chỗ điền; "ماتور" (bộ chép lời), "بوغچا" (gói) |
| id | Indonesia | |
| ms | Malaysia | |
| jv | Java | Dễ đọc cứng nhất; "HP", "sampeyan" |
| su | Sunda | Dễ đọc cứng nhất; "anjeun", "kuring" |
| fil | Filipino | Giữ một số từ tiếng Anh như app Philippines thường làm; ngày dạng tháng/ngày/năm |
| th | Thái | "บันทึก" vừa là Lưu vừa là Ghi âm (bình thường ở app Thái) |
| lo | Lào | |
| km | Khmer | Từ "chép lời" chưa có từ cố định |
| my | Myanmar (Unicode, không Zawgyi) | Từ "chép lời" chưa có từ cố định |
| si | Sinhala | Từ "chép lời" chưa có từ cố định |
| hi | Hindi | Dùng từ mượn tiếng Anh cho transcribe, prompt |
| ne | Nepal | Số kiểu phương Tây; ngày năm/tháng/ngày |
| mr | Marathi | |
| bn | Bengal | Số kiểu phương Tây |
| gu | Gujarat | |
| pa | Punjab (Gurmukhi) | |
| or | Odia | |
| ta | Tamil | Các câu "words.support_*" ghép sau tên bộ chép lời có thể không trơn |
| te | Telugu | Có ký tự nối vô hình (ZWNJ) trong từ mượn, là chính tả bình thường |
| ur | Urdu (phải sang trái) | Dấu phẩy ASCII trong ô nhập danh sách từ; cần xem trên máy dòng trộn chữ trái/phải |
| ar | Ả Rập (phải sang trái) | |
| fa | Ba Tư (phải sang trái) | Trộn số Ba Tư và số phương Tây |
| ps | Pashto (phải sang trái) | "Thùng rác", "phụ đề" là từ ít gặp; chữ Flutter dựng sẵn hiện tiếng Anh |
| tg | Tajik (Kirin) | "Chép lời" dịch thành cụm dài; chữ Flutter dựng sẵn hiện tiếng Anh |
| uz | Uzbek (Latin) | "Chép lời" dịch thành cụm; "Chiqitdon" (thùng rác) |
| ru | Nga | |
| kk | Kazakh (Kirin) | "қозғалтқыш" (bộ chép lời, nghĩa đen là động cơ) |
| ky | Kyrgyz (Kirin) | Như kk |
| az | Azerbaijan | |
| tr | Thổ Nhĩ Kỳ | |
| fr | Pháp | |
| es | Tây Ban Nha | |
| pt | Bồ Đào Nha (Brazil) | |
| it | Ý | |
| ro | Romania | |
| de | Đức | Dùng "Sie" (trang trọng) |
| nl | Hà Lan | |
| sv | Thuỵ Điển | |
| da | Đan Mạch | |
| fi | Phần Lan | Chỗ điền viết "kieli {lang}" cho khỏi biến cách |
| pl | Ba Lan | |
| cs | Séc | |
| hu | Hungary | |
| el | Hy Lạp | |
| mk | Macedonia | |

Chung cho mọi ngôn ngữ: ba mẫu câu lệnh "Gửi cho AI" (`prompt.*.text`) yêu cầu AI trả lời bằng chính ngôn ngữ đó, giống bản Việt và Nhật. Định dạng ngày (`storage.date`) theo thói quen từng nước.
