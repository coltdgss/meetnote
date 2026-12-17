# Bản nháp khai báo "An toàn dữ liệu" trên Google Play – MeetNote Lite

Bản nháp ngày 15/12/2026 (đã thêm sao lưu Google Drive, quảng cáo AdMob và gói bỏ quảng cáo), khớp với mã trên nhánh `claude/meetnote-lite`. Người phát hành và luật sư kiểm tra trước khi nộp. Khi app thay đổi, phải khai lại.

## Sự thật về app dùng để trả lời

| Việc app làm | Dữ liệu có rời máy không |
|---|---|
| Ghi âm, chép lời, lưu cuộc họp | Không. Chỉ ở thư mục riêng của app, tắt sao lưu Android |
| Chép lời bằng bộ chép lời của máy (Google, chế độ trên máy) | App đưa âm thanh cho dịch vụ nhận dạng giọng nói trên máy; app không gửi ra mạng. Dịch vụ của Google theo điều khoản của Google |
| Tải gói ngôn ngữ (github.com) và phông chữ PDF dự phòng (fonts.gstatic.com, chỉ khi máy không tự dựng được PDF) | Chỉ tải xuống (GET), không gửi tham số hay dữ liệu người dùng |
| Chia sẻ file, Gửi cho AI | Người dùng tự bấm và tự chọn ứng dụng nhận; app chuyển file cho ứng dụng đó |
| Thống kê chất lượng (mặc định tắt) | Không, chỉ đếm trên máy |
| Gửi báo cáo qua email | App chỉ mở ứng dụng email của người dùng với thư điền sẵn tới support@wtemple.app. Thư chỉ đi khi người dùng bấm Gửi. Nhà phát triển nhận: các con số trong báo cáo, địa chỉ email (và tên hiển thị nếu có) của người gửi |
| Sao lưu vào Google Drive (mặc định tắt) | Có, khi người dùng bật: app gửi thông tin cuộc họp, lời chép, bản ghi âm (tuỳ chọn) và danh sách từ riêng tới Google Drive của chính người dùng qua www.googleapis.com (HTTPS). Quyền drive.file. Nhà phát triển không nhận được. App lưu trên máy email tài khoản Google (đọc từ Drive) để hiện cho người dùng |
| Quảng cáo Google AdMob (google_mobile_ads) | Có: SDK của Google tự thu thập địa chỉ IP, tương tác với app/quảng cáo, chẩn đoán, mã định danh thiết bị (mã nhóm ứng dụng; mã quảng cáo Android đã bị chặn vì app gỡ quyền AD_ID), để quảng cáo, phân tích, chống gian lận; mã hoá khi truyền. App không đưa nội dung cuộc họp cho SDK (test chặn) |
| Mua bỏ quảng cáo (in_app_purchase, Google Play Billing) | Google Play xử lý thanh toán. App chỉ nhận trạng thái giao dịch và lưu "đã mua" trên máy |
| Thống kê, báo lỗi từ xa của bên thứ ba | Không có (test chặn các thư viện này) |
| Tài khoản, vị trí, danh bạ | Không dùng |

## Câu trả lời đề xuất (cách khai thận trọng, khuyên dùng)

Lý do khai thận trọng: nhà phát triển có nhận dữ liệu khi người dùng gửi email báo cáo; app gửi bản sao lên Google Drive khi người dùng bật; SDK quảng cáo của Google thu thập và chia sẻ dữ liệu thiết bị. Khai đủ an toàn hơn khai thiếu. Phần quảng cáo nên đối chiếu trang "Google Play data disclosure" của Google Mobile Ads SDK ngay trước khi nộp (Google có thể đổi).

**1. App có thu thập hoặc chia sẻ loại dữ liệu người dùng nào không?** Có.

**2. Toàn bộ dữ liệu người dùng được mã hoá khi truyền?** Không trả lời "Có" được một cách chắc chắn: thư đi qua nhà cung cấp email của người dùng và của chúng tôi. Phần lớn dùng mã hoá (TLS) nhưng app không kiểm soát. Đề xuất: "Không" (luật sư xác nhận).

**3. Người dùng có thể yêu cầu xoá dữ liệu?** Có. Gửi email tới support@wtemple.app. Dữ liệu trên máy thì người dùng tự xoá trong app.

**4. Các loại dữ liệu khai báo:**

| Loại (theo Google Play) | Thu thập | Chia sẻ | Tuỳ chọn hay bắt buộc | Mục đích | Xử lý tạm thời |
|---|---|---|---|---|---|
| Thông tin cá nhân > Địa chỉ email | Có, chỉ khi người dùng tự gửi email báo cáo hoặc email liên hệ | Không | Tuỳ chọn | Giao tiếp của nhà phát triển (trả lời người dùng) | Không |
| Thông tin và hiệu suất ứng dụng > Chẩn đoán | Có, các con số trong báo cáo (số lỗi theo loại, cảnh báo âm thanh, số lần ghi âm bị khựng, mức mạnh yếu của máy: yếu/vừa/mạnh) | Không | Tuỳ chọn | Phân tích (cải thiện độ chính xác) | Không |
| Thông tin và hiệu suất ứng dụng > Dữ liệu hiệu suất khác | Có, các con số trong báo cáo (số cuộc họp, số phút, số dòng sửa, theo ngôn ngữ và bộ chép lời) | Không | Tuỳ chọn | Phân tích | Không |
| Âm thanh > Bản ghi giọng nói hoặc âm thanh | Có, chỉ khi người dùng bật sao lưu Drive và để "Sao lưu cả bản ghi âm" | Không (gửi tới tài khoản của chính người dùng theo yêu cầu của họ; luật sư xác nhận cách hiểu này) | Tuỳ chọn | Chức năng ứng dụng (sao lưu) | Không |
| Tệp và tài liệu | Có, chỉ khi bật sao lưu Drive (lời chép, thông tin cuộc họp, danh sách từ) | Không (như trên) | Tuỳ chọn | Chức năng ứng dụng (sao lưu) | Không |
| Thông tin cá nhân > Địa chỉ email (tài khoản Google dùng sao lưu) | Không gửi đi: chỉ đọc từ Drive và lưu trên máy để hiện. Luật sư xác nhận có cần khai không | Không | Tuỳ chọn | Chức năng ứng dụng | Không |
| Vị trí > Vị trí gần đúng (từ IP, do SDK quảng cáo) | Có | Có (Google) | Bắt buộc ở bản miễn phí | Quảng cáo, phân tích, chống gian lận | Không |
| Hoạt động trong ứng dụng > Tương tác (mở app, chạm quảng cáo, do SDK quảng cáo) | Có | Có (Google) | Bắt buộc ở bản miễn phí | Quảng cáo, phân tích, chống gian lận | Không |
| Thông tin và hiệu suất ứng dụng > Nhật ký sự cố / Chẩn đoán (do SDK quảng cáo) | Có | Có (Google) | Bắt buộc ở bản miễn phí | Quảng cáo, phân tích, chống gian lận | Không |
| Mã thiết bị hoặc mã khác (mã nhóm ứng dụng, do SDK quảng cáo) | Có | Có (Google) | Bắt buộc ở bản miễn phí | Quảng cáo, phân tích, chống gian lận | Không |
| Thông tin tài chính > Lịch sử mua hàng | Không (Google Play xử lý; app chỉ lưu "đã mua" trên máy). Luật sư xác nhận | Không | Không áp dụng | Không áp dụng | Không áp dụng |
| Tin nhắn, Danh bạ, Vị trí chính xác | Không | Không | Không áp dụng | Không áp dụng | Không áp dụng |

Với dữ liệu do SDK quảng cáo thu thập, câu 2 (mã hoá khi truyền) Google nói là có (TLS). Câu trả lời chung cho câu 2 vẫn theo phần email báo cáo ở trên.

## Cách khai tối thiểu (luật sư cân nhắc)

Theo hướng dẫn của Google, "thu thập" là dữ liệu do app gửi ra khỏi thiết bị. Ở đây ứng dụng email của người dùng gửi thư, không phải MeetNote Lite. Có thể lập luận để khai "Không thu thập, không chia sẻ dữ liệu nào". Rủi ro: nếu Google coi báo cáo email là thu thập, khai sai có thể bị gỡ app. Vì vậy khuyên khai thận trọng ở trên.

## Các khai báo khác trên Play Console

- Đường dẫn chính sách quyền riêng tư công khai: cần đưa `assets/legal/privacy_vi.md` và `privacy_en.md` lên một trang web (ví dụ GitHub Pages hoặc trang của wtemple.app).
- Quyền micro và dịch vụ nền loại micro: kèm video ghi âm; giải thích dùng cho ghi âm họp do người dùng bấm.
- Quyền miễn tối ưu pin (nếu dùng): giải thích để ghi âm họp dài không bị dừng.
- Đối tượng: 18+. Không hướng tới trẻ em.
- Quảng cáo: "Có chứa quảng cáo" (bản miễn phí, AdMob, chỉ dải nhỏ ở danh sách cuộc họp và trang gói ngôn ngữ).
- Sản phẩm trong ứng dụng: một sản phẩm không tiêu hao "bỏ quảng cáo" (mã sản phẩm mặc định trong mã là `remove_ads`).
- Quyền mạng: thêm ACCESS_NETWORK_STATE (kiểm tra Wi-Fi trước khi sao lưu).
- Màn hình xin quyền Google (OAuth): cần trang chủ, chính sách quyền riêng tư và lý do dùng quyền drive.file.
- Email liên hệ nhà phát triển trên trang cửa hàng: support@wtemple.app.
