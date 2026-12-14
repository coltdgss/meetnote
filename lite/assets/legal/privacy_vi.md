# Chính sách quyền riêng tư – MeetNote Lite

Bản nháp số 3, ngày 14/12/2026. Cần luật sư rà soát trước khi phát hành.

Nhà phát triển: [TÊN CÔNG TY / NHÀ PHÁT TRIỂN]
Liên hệ: support@wtemple.app

## 1. Tóm tắt

- Bản ghi âm và lời chép chỉ nằm trên điện thoại của bạn. Chúng tôi không nhận, không lưu và không xem được.
- Ứng dụng không cần tài khoản, không có quảng cáo, không dùng công cụ thống kê hay theo dõi của bên thứ ba.
- Có thể bật thống kê chất lượng chép lời: chỉ là các con số, chỉ lưu trên máy, không tự gửi đi. Bạn có thể tự gửi báo cáo qua email cho support@wtemple.app (xem mục 6).
- Ứng dụng chỉ kết nối mạng khi bạn bấm tải gói ngôn ngữ hoặc, hiếm khi, lúc xuất PDF mà máy không tự dựng được PDF (khi đó ứng dụng tải phông chữ một lần). Các lần tải này không gửi kèm dữ liệu nào của bạn.
- Dữ liệu chỉ rời điện thoại khi chính bạn bấm chia sẻ, Gửi cho AI, hoặc gửi báo cáo thống kê và bấm Gửi trong ứng dụng email của bạn.

## 2. Dữ liệu ứng dụng xử lý

| Dữ liệu | Dùng để | Lưu ở đâu |
|---|---|---|
| Âm thanh từ micro | Ghi lại cuộc họp | Thư mục riêng của ứng dụng trên điện thoại |
| Lời chép, tên cuộc họp, dự án, tên người nói bạn đặt | Hiển thị, sửa, xuất file | Như trên |
| Câu lệnh mẫu, lựa chọn ngôn ngữ | Ghi nhớ cài đặt | Như trên |
| Số đếm thống kê chất lượng (chỉ khi bạn bật) | Cho bạn xem và tự chọn gửi cho nhà phát triển | Như trên (xem mục 6) |
| Báo cáo thống kê và địa chỉ email của bạn (chỉ khi bạn tự gửi email) | Cải thiện độ chính xác, trả lời bạn nếu cần | Hộp thư support@wtemple.app của chúng tôi (xem mục 6) |
| Đặc điểm giọng nói tạm thời | Nhóm các câu theo người nói (Người 1, Người 2…) | Chỉ trong bộ nhớ khi đang chép lời, không lưu lại, không dùng để nhận diện danh tính |

Ứng dụng không thu thập tên, email, số điện thoại, vị trí, danh bạ hay mã quảng cáo của bạn. Chúng tôi chỉ biết địa chỉ email (và tên hiển thị, nếu có) của bạn khi chính bạn gửi email cho chúng tôi.

## 3. Chép lời diễn ra ở đâu

Mọi việc chép lời diễn ra trên điện thoại, bằng một trong hai cách:

1. **Bộ chép lời có sẵn của điện thoại.** Trên Android, ứng dụng dùng dịch vụ nhận dạng giọng nói trên máy do Google cung cấp, ở chế độ chạy trên máy. Ngôn ngữ còn thiếu do chính hệ thống tải về khi bạn đồng ý. Dịch vụ này thuộc Google và tuân theo điều khoản, chính sách quyền riêng tư của Google; Google có thể thu thập thông tin sử dụng hoặc chẩn đoán theo chính sách của họ, nằm ngoài sự kiểm soát của chúng tôi.
2. **Gói ngôn ngữ của ứng dụng.** Các mô hình mã nguồn mở (giấy phép Apache-2.0) bạn chủ động tải về, chạy hoàn toàn trên máy.

## 4. Kết nối mạng

Ứng dụng chỉ gửi yêu cầu tải xuống (không gửi dữ liệu lên) tới:
- github.com (gói ngôn ngữ, tải khi bạn bấm),
- fonts.gstatic.com của Google (phông chữ cho PDF, chỉ tải khi máy không tự dựng được PDF).

Như mọi lần tải trên mạng, các máy chủ này thấy địa chỉ IP của bạn.

## 5. Khi bạn chia sẻ hoặc Gửi cho AI

Khi bạn chọn chia sẻ file hoặc Gửi cho AI (ChatGPT, Gemini, Claude, Zalo, email, Drive…), lời chép rời điện thoại và được ứng dụng bạn chọn xử lý theo điều khoản và chính sách của họ. Chúng tôi không nhận được bản sao nào. Đừng gửi nội dung mật, bí mật kinh doanh hay thông tin cá nhân nhạy cảm của người khác nếu chưa được phép.

## 6. Thống kê chất lượng chép lời (tuỳ chọn)

Bạn có thể bật **Ghi thống kê chất lượng chép lời** trong Cài đặt > Quyền riêng tư & pháp lý. Mặc định tắt.

- Khi bật, ứng dụng chỉ đếm các con số trên điện thoại của bạn, theo ngôn ngữ và bộ chép lời: số cuộc họp đã chép, số phút, số dòng chép lại, số dòng được sửa, số lần đổi ngôn ngữ, số lần báo tiếng nhỏ hoặc vỡ tiếng, số lần ghi âm bị khựng và số đoạn không lọc được tiếng ồn (kèm chế độ micro gần/xa và mức mạnh yếu của máy: yếu, vừa, mạnh), số lỗi theo loại (chỉ tên loại lỗi, không có nội dung lỗi), và ngày bắt đầu đếm.
- Để chọn cách ghi âm hợp với máy, ứng dụng đọc số micro, bộ nhớ, số nhân xử lý và các bộ lọc âm thanh có sẵn của máy. Thông tin này chỉ lưu trên máy, không gửi đi; báo cáo chỉ có mức yếu, vừa hoặc mạnh.
- Ứng dụng không bao giờ ghi vào thống kê: lời chép, chữ đã sửa, danh sách từ riêng, tên cuộc họp, tên người, âm thanh, mã thiết bị hay giờ phút.
- Thống kê không tự gửi đi đâu và chúng tôi không có máy chủ nhận thống kê.
- Gửi báo cáo là tuỳ bạn, không bắt buộc. Khi bạn bấm **Gửi báo cáo qua email**, ứng dụng hiện toàn bộ nội dung email và người nhận (support@wtemple.app). Nếu bạn đồng ý, ứng dụng mở ứng dụng email của chính bạn với thư đã điền sẵn. Thư chỉ được gửi khi bạn bấm Gửi trong ứng dụng email đó. Ứng dụng MeetNote Lite tự nó không gửi gì qua mạng. Bạn cũng có thể chọn gửi cách khác (Zalo, tin nhắn…).
- Khi bạn gửi, chúng tôi nhận được: nội dung báo cáo (chỉ là các con số nói ở trên) và địa chỉ email bạn dùng để gửi, kèm tên hiển thị nếu ứng dụng email của bạn có. Thư đi qua nhà cung cấp email của bạn và của chúng tôi, có thể đặt máy chủ ở nước ngoài.
- Chúng tôi chỉ dùng báo cáo để cải thiện độ chính xác của ứng dụng, và dùng địa chỉ email chỉ để trả lời bạn khi cần. Chúng tôi không dùng email của bạn để quảng cáo, không bán và không chuyển cho ai khác.
- Chúng tôi giữ thư tối đa 24 tháng rồi xoá. Bạn có thể yêu cầu xoá sớm hơn hoặc hỏi chúng tôi đang giữ gì bằng cách gửi email tới support@wtemple.app.
- Bạn xoá thống kê bất cứ lúc nào bằng nút **Xoá thống kê**. Tắt chức năng này cũng xoá hết số liệu.

## 7. Sao lưu

Ứng dụng tắt chức năng tự sao lưu của Android, nên bản ghi âm và lời chép không tự lên đám mây và không tự chuyển sang máy mới. Muốn giữ, bạn tự xuất file.

## 8. Thời gian lưu và xoá

- Dữ liệu ở lại trên máy cho tới khi bạn xoá. Ứng dụng không bao giờ tự xoá cuộc họp.
- Cuộc họp bạn chuyển vào thùng rác được giữ 30 ngày rồi tự xoá hẳn.
- Gỡ ứng dụng sẽ xoá toàn bộ dữ liệu của ứng dụng trên máy.

## 9. Quảng cáo

Phiên bản hiện tại không có quảng cáo. Nếu sau này có, chúng tôi sẽ cập nhật chính sách này và xin đồng ý của bạn trước khi hiện quảng cáo. Dù thế nào, bản ghi âm và lời chép sẽ không bao giờ được chuyển cho đối tác quảng cáo.

## 10. Trẻ em

Ứng dụng dành cho người từ 18 tuổi trở lên và không hướng tới trẻ em.

## 11. Quyền của bạn

Vì dữ liệu chỉ nằm trên máy bạn, bạn tự xem, sửa, xuất và xoá được bất cứ lúc nào trong ứng dụng. Bạn có các quyền theo Luật Bảo vệ dữ liệu cá nhân của Việt Nam, Luật Bảo vệ thông tin cá nhân của Nhật Bản và luật nơi bạn sống. Với báo cáo và địa chỉ email bạn đã gửi cho chúng tôi, bạn có quyền hỏi, yêu cầu sửa hoặc xoá bằng cách gửi email tới support@wtemple.app. Mọi câu hỏi khác cũng gửi về địa chỉ này.

## 12. Người khác trong cuộc họp

Giọng nói và lời nói của người tham gia cũng là dữ liệu cá nhân của họ. Bạn chịu trách nhiệm thông báo và xin đồng ý của họ trước khi ghi âm, và chỉ dùng bản ghi cho mục đích đã báo.

## 13. Thay đổi

Khi chính sách thay đổi, ứng dụng sẽ hiện thông báo và hỏi lại bạn.
