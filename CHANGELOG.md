# Nhật ký thay đổi

Bản build tự động có số build (số lần chạy CI) trong release *latest-build* và *latest-windows*. Các phiên bản đánh số (`v0.2.0`…) được phát hành khi tạo tag `v*`.

## Chưa phát hành

### Bản thương mại: cập nhật các gói
- **Dịch song ngữ bằng Soniox chỉ có ở gói Premium.** Gói Nâng cao vẫn chép lời và tách người nói bằng Soniox, phần dịch chạy trên máy. Máy chủ cũng không bật dịch cho gói Nâng cao.
- **Gói Nâng cao 3 năm:** trả một lần, không tự gia hạn, có đủ phút AI mỗi tháng. Hết 3 năm mua lại được. Trong thời hạn này không chuyển sang Premium được, app nêu rõ trước khi mua.
- Điều khoản, chính sách quyền riêng tư và hướng dẫn Google Play được sửa cho khớp.

### Báo cáo chi tiết hơn và bảng liệt kê số liệu
- **Báo cáo đầu tiên của cuộc họp** (tab Báo cáo, file Word, PDF và prompt gửi sang app AI) dài khoảng 3 trang với cuộc họp từ một giờ, trước đây 1–2 trang. Có thêm bối cảnh, bảng số liệu chính kèm thời điểm được nói, diễn biến và kết quả của từng chủ đề, ảnh hưởng của mỗi rủi ro. Cuộc họp ngắn có báo cáo ngắn hơn.
- **Mẫu mới "Mốc thời gian, con số, đầu việc"** trong danh sách báo cáo gửi sang app AI: liệt kê toàn bộ mốc thời gian, con số và đầu việc, mỗi dòng có người nói, ghi chú và thời điểm trong bản chép. Có đủ 8 ngôn ngữ.
- Báo cáo đã viết trước đây giữ nguyên; bấm phân tích lại để có bản chi tiết.

### Điện thoại: lời nhắc khi không nghe thấy tiếng
- Khi ghi cả micro và âm thanh máy mà không có tiếng, bản Android nhắc kiểm tra công tắc micro và âm lượng của điện thoại, không còn nhắc cài đặt của Windows.

### Phần dịch không bao giờ để trống
- Khi ghi âm mà chưa có bản dịch, ngay chỗ của bản dịch hiện rõ đang thiếu gì và nút để dùng được: tải gói dịch, thử lại, chọn ngôn ngữ dịch. Ai không cần thì bấm "Tắt phần dịch" ngay tại đó.
- Mất mạng giữa lúc tải gói dịch: app báo đang chờ mạng và tự tải tiếp. Gói tải lỗi được tự tải lại khi có Wi-Fi.
- Câu nào dịch lỗi thì chạm vào để dịch lại câu đó. Câu chỉ có số được giữ nguyên bên phần dịch, câu không thuộc ngôn ngữ đã chọn thì có ghi rõ.
- Cài đặt dịch cho biết khi đã sẵn sàng, và dùng được cho những ngôn ngữ nào.

### Tách người nói và ngắt dòng
- **Chép lời trên máy tách người chính xác hơn:** sau cuộc họp, app tìm chỗ đổi người ngay cả khi hai người nói sát nhau trong cùng một dòng, rồi tách dòng đó theo ngôn ngữ đang nói. Chạy trên máy, giọng không gửi đi và không lưu lại. Gói tách người (28 MB) được tải kèm khi tải gói ngôn ngữ.
- **Giữ đúng Người A, B sau khi Soniox nối lại** hoặc sau khi đổi ngôn ngữ giữa cuộc họp. Đoạn máy chép trong lúc mất mạng cũng được gán đúng người.
- **Soniox kèm dịch:** người nói dài không nghỉ được xuống dòng theo quy tắc của từng ngôn ngữ, bản dịch đi theo đúng dòng. Đổi sang ngôn ngữ khác thì xuống dòng mới; từ mượn vẫn nằm trong câu.
- **Bản thương mại, gói Miễn phí** cũng tách người nói trên máy sau cuộc họp (Người A, B, C). Đặc trưng giọng chỉ dùng tạm trong bộ nhớ rồi xóa; nhãn và tên đã đặt được giữ trong bản chép. Chính sách quyền riêng tư và lời xin phép ghi âm đã nêu việc này.
- Gói Miễn phí có giới thiệu gói trả phí ở ba chỗ: một dòng khi đang ghi, một thẻ so sánh trong bản chép có nút "Để sau" (ẩn 30 ngày), và một lần sau 5 dòng sửa người nói.

### Bản thương mại: chuẩn bị bán ở Việt Nam
- Điều khoản, chính sách quyền riêng tư và trang hỗ trợ có bản tiếng Việt, trong app và trên trang web. Bản tiếng Việt là bản áp dụng cho khách ở Việt Nam.
- Điều khoản có mục riêng cho khách tại Việt Nam: bên bán, giá, thanh toán, chấm dứt, hoàn tiền, khiếu nại.
- `docs/PLAY_STORE_COMMERCIAL.md` có danh sách việc phải xong trước khi mở bán ở Việt Nam. Còn thiếu thông tin đăng ký doanh nghiệp thì lệnh `npm run deploy` dừng lại.

### Bản thương mại: chép lời và dịch song ngữ trực tuyến
- **Gói Nâng cao và Premium** chép lời và tách người nói bằng Soniox ngay trong cuộc họp; Premium có thêm dịch song ngữ. Khách không cần nhập key. Gói Miễn phí chép lời và dịch trên máy.
- **Mất mạng hoặc hết phút** thì máy tự chép tiếp, các đoạn này được đánh dấu; có mạng lại thì tự quay về chép trực tuyến. Mỗi đoạn chép trên máy chép lại trực tuyến được một lần.
- Gói được giữ nguyên từ lúc bắt đầu tới hết cuộc họp. Mỗi cuộc họp tính phút một lần cho cả chép lời và báo cáo.
- Cài đặt → Ghi âm có lựa chọn giữ chép lời trên máy. App báo trước mỗi lần ghi có gửi âm thanh đi.
- Chính sách quyền riêng tư, điều khoản, màn hình đồng ý và khai báo Google Play ghi rõ âm thanh được gửi tới Soniox.
- File nhập vào vẫn được chép trên máy.
- **Báo cho khách khi có chuyển đổi:** đang họp mà chuyển sang chép trên máy, quay lại chép trực tuyến hoặc sắp hết phút thì hiện thông báo trong app và trên thanh thông báo, không kêu. Khi gói thay đổi, app báo gói mới gồm những gì từ cuộc họp tiếp theo.
- **Hết phút giữa cuộc họp:** cuộc họp được chép trực tuyến thêm tối đa 60 phút, số phút này trừ vào phút của kỳ sau, không thu thêm tiền. App báo trước điều này ở màn hình chọn gói, lúc hết phút và ở phần hạn mức.
- **Máy tự chép thì báo rõ** chất lượng chép có thể thấp hơn.
- **Vòng tròn hạn mức** ở màn hình chính và màn hình ghi âm cho biết đã dùng bao nhiêu phần trăm số phút. Chạm vào để xem số phút còn lại, phút bị trừ và ngày có phút mới.

### Đọc mẫu để chép đúng hơn
- Cài đặt → Người & từ ngữ → **Đọc mẫu để chép đúng hơn**: đọc câu chứa từ riêng, chọn từ bị nghe sai để lưu vào từ điển riêng. Từ đã lưu được tự động sửa trong mọi cuộc họp sau, với mọi dịch vụ chép lời.
- Giọng đọc chỉ lưu trên máy: không gửi đi, không đồng bộ Drive, không có trong bản sao lưu. Xóa được bất kỳ lúc nào.

### Chép lời bằng Soniox sau cuộc họp, dịch trực tiếp bằng AI
- **Soniox chép lại cả cuộc họp** sau khi ghi hoặc khi nhập file, không chỉ chép trực tiếp. Có tách người nói, giữ đúng các ngôn ngữ đã chọn, khoảng $0.10/giờ. App xoá âm thanh và bản chép trên Soniox ngay khi lấy xong. Bộ mới "Soniox + Claude" ở Cài đặt → AI & tài khoản bật Soniox cho cả lúc họp lẫn sau họp.
- **Dịch ngay khi đang nói (Soniox):** bản dịch chạy theo lời nói, không chờ hết câu, dùng Bảng thuật ngữ. Dịch giữa hai thứ tiếng, khoảng $0.18/giờ gồm cả chép lời. Bộ "Soniox + Claude" bật sẵn cách dịch này.
- **Soniox đứt kết nối thì tự nối lại**, gửi lại tối đa 30 giây âm thanh chưa chép, không phải dừng ghi. Bản dịch bị nhầm về đúng thứ tiếng gốc được bỏ và dịch lại bằng AI phân tích. Bản dịch có ghi ai đang nói.
- **Mất mạng thì chép trên máy:** mất kết nối dưới 10 giây thì âm thanh chờ rồi gửi sau; lâu hơn thì gói ngôn ngữ trên máy chép tiếp từ đúng chỗ dở. Mạng ổn định 10 giây và tới khoảng nghỉ giữa câu thì quay lại dịch vụ trực tuyến. Đoạn chép trên máy được đánh dấu và dùng luôn; bấm "Chép lại" nếu muốn dịch vụ trực tuyến làm lại đoạn đó. Tắt được ở Cài đặt → Ghi âm → Nâng cao.
- **Dịch trực tiếp bằng AI** (tự chọn, mặc định vẫn dịch trên máy): AI phân tích của bạn dịch từng câu, biết Bảng thuật ngữ và vài câu nói trước đó. Chỉ có ở gói trả phí. Màn chọn ghi rõ chi phí ước tính và nội dung được gửi đi.
- **Bảng thuật ngữ nay giúp cả chép lời:** các từ trong bảng được báo trước cho bộ nhận giọng, không chỉ dùng khi dịch.
- Trang AI & tài khoản nói rõ khi app đang chép bằng gói trên máy nên hãng đã chọn chưa được dùng, kèm nút chuyển sang hãng đó.

### Windows: dịch song ngữ trực tiếp, nhắc lịch khi app đã đóng
- **Dịch song ngữ trực tiếp và chia đôi màn hình** nay có trên Windows. Máy tính dùng mô hình dịch riêng (Hy-MT3, giấy phép Apache 2.0) lớn hơn nhiều so với bộ dịch trên điện thoại: dịch thẳng Việt ↔ Nhật chứ không đi vòng qua tiếng Anh, biết Bảng thuật ngữ và vài câu nói ngay trước đó. Miễn phí, lời nói không rời máy. Tải một lần khoảng 1,35 GB cho mọi ngôn ngữ, tạm dừng mạng thì tải tiếp được; nên có RAM từ 8 GB. App không tự tải, xoá được ở Cài đặt → Gói ngôn ngữ.
- **Nhắc lịch họp cả khi app đã đóng**, bằng thông báo của Windows, miễn là máy tính đang bật. Thông báo có nút "Bắt đầu ghi". Khi xử lý xong cuộc họp mà app đang ở nền, Windows cũng báo.
- **Gợi ý gói chép lời chính xác nhất:** máy tính có RAM từ 8 GB được gợi ý gói Cohere Transcribe 2 Nano. App không tự tải. App nay biết dung lượng RAM của máy Windows nên không gợi ý gói quá nặng.
- Mở MeetNote lần thứ hai thì cửa sổ đang chạy hiện lên, thay vì chạy hai bản cùng lúc và ghi đè dữ liệu của nhau.

### Chế độ micro gọn hơn
- **Chỉ còn một chế độ "Phòng họp"**, là mặc định: thu cả bàn và tự tăng âm cho giọng nhỏ. Chế độ này gộp hai lựa chọn gần giống nhau trước đây; app không còn ghi khoảng cách. Vẫn có Tự động và Nói gần. Ai đang chọn một trong hai chế độ cũ, kể cả trong bộ cài đặt đã lưu, được chuyển sang Phòng họp.

### Chuẩn bị cuộc họp: dễ thấy hơn, một trang, tải tài liệu ngay
- Màn hình chính có ô "Chuẩn bị cuộc họp" (điện thoại và Windows). Nút bên phải ô mở danh sách các bản đã chuẩn bị.
- Form gọn trong một trang: tên cuộc họp, tài liệu, thời gian, mục tiêu, người tham dự (mỗi dòng một người). Chương trình họp, vai trò và thuật ngữ nằm trong "Thêm chi tiết"; ngôn ngữ, nguồn âm thanh, mẫu tóm tắt nằm trong "Cài đặt ghi âm".
- Tài liệu đã tải lên hiện thành danh sách: chạm để xem phần chữ app đọc được, bấm X để bỏ. Nhiều tài liệu thì AI đọc đều các tài liệu, một tài liệu dài không còn chiếm hết chỗ của các tài liệu khác.
- Không có file thì bấm "Dán nội dung": dán email, tin nhắn, ghi chú; app lấy sẵn phần vừa sao chép. Chạm vào để sửa.
- Bấm Ghi âm là thấy lại thẻ "Chuẩn bị cuộc họp" cùng nút tải tài liệu, không còn nằm trong "Cài đặt chuyên sâu".
- Thoát form khi chưa lưu thì app hỏi lại.

### Bản thương mại: dùng đúng gói
- Một gói dùng được trên 5 máy, chung số phút. Mỗi lúc một máy chép lời trực tuyến; máy khác chép trên máy và có thông báo.
- Số phút chép trực tuyến được đối chiếu và tính chính xác hơn. Gói đã hoàn tiền kết thúc muộn nhất vào đêm hôm sau.
- Điều khoản và chính sách quyền riêng tư (tiếng Anh, tiếng Việt) cập nhật theo các quy định trên.

### Bản thương mại: bảo vệ ứng dụng trước AI và công cụ cào dữ liệu
- Điều khoản sử dụng cấm cào dữ liệu, truy cập tự động và dùng AI để phân tích hoặc sao chép ứng dụng. Nội dung cấm cũng hiện ở trang Giới thiệu, trang Điều khoản và trên trang web.
- Trang gói dịch vụ và trang Giới thiệu hiện mã cài đặt. Mã này không được đưa vào bản ghi, báo cáo hay file xuất ra.
- Chính sách quyền riêng tư bổ sung phần mã cài đặt, tạm dừng khi truy cập bất thường và Google Play Integrity.

### Sửa ô xám che trang Gói ngôn ngữ, và dịch không ra chữ khi app theo ngôn ngữ của máy
- Khi Ngôn ngữ giao diện là "Theo ngôn ngữ của máy", phần dịch trực tiếp bị lỗi: ô xám che kín trang Gói ngôn ngữ, và lúc ghi âm không câu nào được dịch. Nay app dịch sang đúng ngôn ngữ đang hiển thị.
- Nếu một phần của trang bị lỗi, chỉ phần đó hiện một dòng báo, các phần còn lại vẫn dùng được.

### Sửa lỗi: dịch trực tiếp không chạy trên bản Android phát hành
- Bật dịch mà không câu nào được dịch, cũng không thấy lỗi: khi đóng gói bản phát hành, một phần của thư viện dịch Google ML Kit bị lược mất. Bản này giữ lại đủ. Cần thử lại trên điện thoại thật.

### Chia đôi màn chép lời và bản dịch, gói ngôn ngữ ở trang Ngôn ngữ
- Màn đang ghi, khi bật dịch: nút biểu tượng cạnh bánh răng chia đôi màn hình. Bấm lần một: chép lời bên trái, bản dịch bên phải, câu nào ngang hàng câu đó. Bấm lần hai: chép lời ở trên, bản dịch ở dưới, mỗi nửa cuộn riêng. Bấm lần ba: trở lại như cũ. App nhớ kiểu đã chọn cho lần ghi sau.
- Khi dịch đang bật mà không ra bản dịch, app nói rõ lý do (thiếu gói dịch, chưa kiểm tra được gói, dịch lỗi) và có nút "Thử lại". Một câu dịch bị treo không còn chặn các câu sau.
- Cài đặt → Ngôn ngữ có thêm lối vào "Gói ngôn ngữ trên máy". Lối vào cũ ở trang Ghi âm vẫn giữ; ô tìm kiếm trong Cài đặt dẫn tới trang Ngôn ngữ.

### Chữ hiện ngay khi đang nói, ngắt câu theo từng ngôn ngữ
- Chép lời trên máy: chữ hiện dần sau khoảng 1 giây kể từ lúc bắt đầu nói rồi thêm liên tục, thay vì chờ nói hết câu. Dòng đang nói có màu xám vì còn có thể đổi; hết câu thì máy nghe lại trọn câu và ghi bản cuối, nên độ chính xác giữ nguyên. Máy yếu thì chữ hiện thưa hơn.
- Sửa lỗi khi họp nhiều thứ tiếng (như Việt + Nhật): chữ nháp tắt hẳn từ câu đầu tiên. Các gói ngôn ngữ nay được nạp sẵn khi bắt đầu ghi, và câu dài không còn làm chữ hiện chậm dần.
- File "Gửi báo lỗi" có thêm số đo tốc độ chép lời (chỉ là số giây, không có nội dung cuộc họp).
- Câu dài được ngắt dòng theo quy luật của ngôn ngữ đang nói. Tiếng Việt khoảng 22–25 từ, ngắt trước "nhưng", "vì", "nếu"…, không tách từ ghép và số. Tiếng Nhật 38–42 chữ, ngắt sau ので, ですが, ました…; tiếng Trung 26–29 chữ, ngắt trước 但是, 因为…; tiếng Hàn 11–13 cụm, ngắt sau 는데, 니까, 습니다…; Anh và Đức 16–18 từ, Tây Ban Nha 19–21, Bồ Đào Nha 17–19, không ngắt sau mạo từ hay giới từ. Chỗ người nói dừng hơi được ưu tiên ở mọi ngôn ngữ.
- Họp nhiều thứ tiếng: mỗi câu dùng luật của tiếng đang nói. Áp dụng cho cả lúc ghi (mọi dịch vụ) và khi nhận diện lại trên máy.

### Đủ bản dịch ở cả 8 ngôn ngữ, sửa các chỗ chưa khớp
- Nội dung 32 prompt báo cáo gửi sang app AI nay có đủ 8 ngôn ngữ giao diện (trước đây chỉ tiếng Việt và tiếng Anh), kèm dòng tóm tắt các mục trong danh sách chọn loại.
- Theo ngôn ngữ của app: dòng "Phát triển bởi…", trang báo kết nối Google và OpenRouter trên trình duyệt, thông báo khi ghi âm thanh máy, tên nhóm thông báo "Ghi âm và xử lý" trong cài đặt Android, nghĩa của từ tiếng Nhật do AI ghi (nghĩa đã lưu trước đó giữ nguyên). Phần giải thích micro Bluetooth ở 6 ngôn ngữ có lại cảnh báo nhận diện kém hơn.
- Tên MeetNote không còn bị cắt trên điện thoại: Nhập file ghi âm và Từ điển nằm trong nút ba chấm ở góc phải.
- Ngôn ngữ nói chọn ở màn hình chính và trong Cài đặt nay luôn giống nhau.
- Màn đang ghi: chữ "Dừng & tổng hợp" nằm ngay dưới nút Dừng. Khi hỏi huỷ bản ghi, nút còn lại là "Ghi tiếp" thay cho "Huỷ".

### Ba chấm chuyển động khi đang chờ chép lời
- Khi có người nói mà chữ chưa ra, chỗ câu tiếp theo sẽ hiện có ba chấm nhảy lần lượt, kèm chữ "Đang nghe…" rồi "Đang chép lời…". Trước đây chỉ có dấu "…" đứng yên, và dấu này tắt đúng lúc máy đang chép nên trông như bị dừng.
- Ba chấm theo đúng việc máy đang làm: tạm dừng thì đứng yên; im lặng, tắt mic hoặc mất kết nối thì không hiện.

### Báo cáo song ngữ với hai ngôn ngữ bất kỳ, mọi nơi chọn ngôn ngữ dùng chung bảng ô tích
- Ngôn ngữ báo cáo chọn trên bảng ô tích như ở màn hình chính: tích 1 ngôn ngữ, tích 2 để viết song ngữ (ví dụ Nhật + Anh), hoặc "Theo ngôn ngữ cuộc họp". Trước đây chỉ có sẵn cặp Việt + Nhật. Áp dụng ở Cài đặt, bảng trước khi ghi, cài đặt cho cuộc họp, chuẩn bị cuộc họp, phân tích lại, biên bản và lúc gửi báo cáo bằng ngôn ngữ khác.
- Ngôn ngữ nói trong cuộc họp cũng dùng bảng này ở mọi nơi, có thêm "Tự động nhận diện". Mục "Ngôn ngữ trộn" riêng trong Cài đặt được bỏ, vì tích từ 2 ô trên bảng là trộn.
- Báo cáo song ngữ dài hơn nên tốn thêm AI. Báo cáo và lựa chọn Việt + Nhật cũ vẫn dùng như trước. Máy chưa cập nhật app sẽ không hiểu các cặp mới và viết bằng tiếng Việt.

### Sửa lỗi: số viết bằng chữ không còn bị báo nhầm
- Khi bản chép lời ghi số bằng chữ ("one thousand and twenty", "một nghìn không trăm hai mươi", "二千"), app hiểu đúng con số nên không còn báo nhầm là số đó không có trong cuộc họp. Có tiếng Anh, Việt, Nhật và Trung.

### Bản thương mại Meet Note (`com.gsslabs.meetnote`, chưa phát hành)
- **Cùng cải thiện Meet Note (không bắt buộc):** màn hình đồng ý lần đầu có thêm phần xin phép riêng, hai công tắc đều tắt sẵn: chia sẻ từ đã sửa và đánh giá bản chép lời, gửi số đếm sử dụng ẩn danh. Không bật thì app vẫn dùng như nhau. Chỉ gửi từng từ, không gửi âm thanh, cả câu, tên app biết hay cuộc họp bảo mật; chỉ lấy từ bản chép làm trên máy. Từ đã sửa chờ một ngày để khách xem và bỏ ra; tắt chia sẻ thì máy chủ xóa.
- Từ nào có từ 3 người sửa giống nhau thì Owner thấy ở `/v1/hub/improve`; duyệt rồi thì mọi app tự sửa từ đó.
- Nút **"Đề xuất cải tiến"** ở Cài đặt → Giới thiệu: khách viết ý kiến gửi về máy chủ.
- Cài đặt → Ngôn ngữ có thêm lối vào **Gói ngôn ngữ trên máy** để tải gói chép lời và gói dịch. Lối vào ở trang Ghi âm vẫn còn.
- Cài đặt → Giới thiệu có nút **Kiểm tra bản mới**, hỏi Google Play (không hỏi GitHub). Có bản mới thì có nút mở trang của app trên Google Play để cập nhật. Bản cài bằng file tải tay thì app nói rõ là không kiểm tra được, không báo là mới nhất.
- Khách không phải nhập API key. Phần AI chạy qua máy chủ riêng (`server/`), tính bằng phút AI: phải đăng ký gói Pro mới dùng được AI; 7 ngày thử có tối đa 120 phút AI, sau đó có phút mới mỗi tháng. Ghi âm và chép lời chạy trên máy, không giới hạn.
- Màn "Plan & AI minutes": phút còn lại, so sánh hai gói, giá theo năm hoặc tháng, ngày và số tiền bị trừ lần đầu, khôi phục gói đã mua, hủy qua Google Play. Hết phút thì bản chép lời vẫn xem được, báo cáo viết sau khi có phút.
- Mở cuộc họp là thấy **báo cáo trình giám đốc**: kết luận chính, bảng việc cần quyết định (vấn đề, tình trạng, đề xuất), nội dung đã thống nhất, rủi ro và hướng xử lý, bảng việc tiếp theo, điểm cần nghe lại (chạm giờ để nghe). Xuất được Word và PDF có bảng, 1–2 trang A4. Cùng mẫu với mục "Trợ lý giám đốc" của bản đầy đủ, nhưng không cần app AI khác. Cuộc họp cũ có nút để viết thêm báo cáo này, không trừ thêm phút.
- Các phần của một báo cáo dùng chung bản chép lời đã gửi, nên tiền AI mỗi cuộc họp giảm khoảng 40% (ước tính, chưa đo).
- Có sẵn cách viết báo cáo bằng hai AI cùng lúc, **đang tắt**: Sonnet viết báo cáo trình giám đốc (hiện trước) và tóm tắt, Haiku viết các phần còn lại. Phần nào của Haiku có số hoặc trích dẫn không khớp bản chép thì Sonnet viết lại. Bật ở máy chủ (`report_mix`), chỉ bằng khóa Owner, sau khi so mù (`server/compare/`).
- Báo cáo trình giám đốc cũng được kiểm số: con số không có trong bản chép lời được đánh dấu ngay dưới kết luận.
- Logo riêng: giữ hình và nền tím đỏ, bốn vạch đổi sang màu G-SS (vàng, xanh dương, đỏ, xanh lá). Bản đầy đủ giữ logo cũ.
- **Màn chép lời trực tiếp mới, chữ phủ cả màn hình:** đồng hồ thu nhỏ trên thanh tiêu đề; sóng âm, nguồn ghi, loại cuộc họp và ngôn ngữ nằm trong một nút luôn đóng; thanh nút tự ẩn sau 6 giây, kéo xuống cùng (hoặc chạm nút nhỏ) thì hiện lại, khi tạm dừng thì giữ nguyên. Kéo lên đọc lại được từ câu đầu tiên và câu mới không làm trôi chỗ đang đọc. Cảnh báo mất mic, hết chỗ, mất kết nối vẫn luôn hiện.
- Khi có khoảng lặng từ 1,5 giây, đoạn mới bắt đầu bằng dòng thụt vào.
- Mới cài thì ngôn ngữ nói là ngôn ngữ hiển thị; chọn trên bảng ô tích rồi thì app nhớ và tự tải gói nhận diện còn thiếu.
- Bỏ khỏi bản này, để tránh rủi ro pháp lý và chính sách cửa hàng: nhận ra hoặc tách người nói theo giọng, trang hướng dẫn ghi âm cuộc gọi. Khách tự đặt tên người nói. Bản đầy đủ giữ nguyên cả hai.
- Nút **"Báo cáo nội dung AI"** dưới báo cáo, dưới câu trả lời của AI và trong menu cuộc họp, theo chính sách nội dung AI của Google Play. Khách chọn lý do, tự quyết định có gửi kèm đoạn AI viết hay không. Báo cáo không gắn với bản cài và tự xóa sau 180 ngày; Owner đọc qua `/v1/hub/reports`.
- Luôn hỏi mọi người đã đồng ý ghi âm chưa trước mỗi lần ghi. Câu mẫu để đọc nói rõ: chép thành chữ trên máy, phần chữ được gửi tới dịch vụ AI trực tuyến để viết báo cáo (bản nháp, chờ luật sư). Có trang ghi nguồn các mô hình giọng nói. Báo cáo họp 1-1 và phỏng vấn không chấm điểm hay nhận xét con người.
- Điều khoản, Chính sách quyền riêng tư và trang Hỗ trợ riêng bằng tiếng Anh (`assets/legal/play`), là bản nháp cần luật sư đọc.
- Có đủ các mô hình giọng nói như bản đầy đủ, gồm Zipformer cho tiếng Việt và SenseVoice cho tiếng Nhật, Hàn, Trung (Owner duyệt 26/12). Nguồn và giấy phép của từng mô hình nằm trong trang giấy phép. Trước khi mở bán, luật sư cần xem dữ liệu huấn luyện của Zipformer.
- Máy chủ ghi thêm ngày bắt đầu thử, ngày trả tiền đầu tiên, ngày và lý do hủy, nước thanh toán (từ Google Play), và mỗi đêm đếm số khách theo nhóm thói quen cho T-HUB. Chỉ lưu số đếm của nhóm từ 10 người, không lưu nhóm của từng người.
- Gói Pro có 450 phút AI mỗi tháng (trước ghi 600).
- **Nhắc theo thói quen:** tới giờ họp quen thuộc mà chưa ghi thì nhắc sau 15 phút; lâu không dùng (quá 14 ngày và quá 2 lần khoảng nghỉ thường ngày) thì nhắc, 30 ngày sau nhắc lần cuối. Nhiều nhất mỗi tuần một lần, ba lần rồi thôi; mở app là xếp lại từ đầu, dùng nhiều lên thì không nhắc giờ họp. Tính trên máy, không gửi đi đâu; tắt được trong Cài đặt hoặc ở kênh thông báo riêng của Android.
- **Thanh toán hỏng thì báo ngay ở màn chính:** nói Pro còn dùng tới ngày nào (hoặc đã tạm dừng), kèm nút mở Google Play để sửa thẻ. "Để sau" thì ẩn một ngày; sửa xong quay lại app là lời báo tự mất. Vẫn hiện khi khách đã tắt các gợi ý khác.
- **Mua thêm phút AI:** khách Pro trả phí mua thêm 60, 120 hoặc 300 phút bằng một lần trả tiền (dự kiến 1,49, 2,79 và 5,99 USD), không tự gia hạn. Việc bán đang tắt cho tới khi đo được tiền AI thật. Phút mua thêm dùng sau phút hằng tháng, hạn 180 ngày, theo gói nên mọi máy của khách đều dùng được. Còn từ 60 phút trở xuống thì app báo một lần mỗi tháng; hết phút thì nói rõ ngày có phút mới và cách mua thêm.
- Sửa lỗi: đóng bảng thanh toán của Google Play giữa chừng thì nút mua không còn bị khóa.
- T-HUB đọc số liệu và đổi giới hạn qua `/v1/hub`; khai báo app ở `gss-app.yaml`.
- Tên app ở màn chính không còn bị cắt trên điện thoại hẹp.
- Có thêm bốn phần của bản đầy đủ: gói Cohere Nano cho máy từ 8 GB RAM, tên cuộc họp tự đặt, lịch họp có nhắc giờ và dịch song ngữ trực tiếp (miễn phí, không cần gói Pro). Chính sách, trang Hỗ trợ và bản khai Google Play nháp đã ghi các phần này.
- Cuộc họp đã hẹn giờ và có nhắc riêng thì lời nhắc theo thói quen không nhắc thêm lần nữa.
- Có trang **Bối cảnh của tôi** như bản đầy đủ. Gợi ý hằng tuần tính trên máy, không dùng phút AI. Khi viết báo cáo, các mục được gửi kèm phần chép lời qua máy chủ, tối đa 2.000 ký tự (bỏ bớt mục xác nhận lâu nhất). Chính sách, trang Hỗ trợ và bản khai Google Play nháp đã ghi phần này.
- Bản đầy đủ (APK, Windows) không đổi cách dùng.
- Chính sách quyền riêng tư nói rõ thêm: sao lưu điện thoại của Android, phông chữ PDF tải từ Google, và những gì app đã học (từ ngữ, "Bối cảnh của tôi") vẫn còn sau khi xoá cuộc họp.
- Câu mẫu để đọc trước khi ghi không còn hứa chỉ chia sẻ bản ghi với người tham dự.
- Dịch trực tiếp vẫn tắt sẵn. Trước lần ghi đầu, app hỏi một lần có bật không, hai nút ngang nhau.
- Ngôn ngữ báo cáo chọn trên bảng ô tích, một ngôn ngữ bất kỳ trong 8. Song ngữ vẫn chỉ có Việt + Nhật.
- Có sẵn cách viết báo cáo song ngữ rẻ hơn, **đang tắt**: Sonnet viết một ngôn ngữ, Haiku dịch sang ngôn ngữ thứ hai; con số bị đổi khi dịch thì Sonnet dịch lại. Chỉ bật sau khi so chất lượng.
- Có bộ prompt làm báo cáo bằng app AI khác như bản đầy đủ, gồm 30 loại: bỏ phiếu đánh giá phỏng vấn và bản ghi buổi khám để tránh rủi ro pháp lý. Trước khi gửi, app nói rõ nội dung nào đi tới app đã chọn. Cuộc họp đã có báo cáo của Meet Note thì không nhắc nữa.
- **Watermark Meet Note** trên file Word và PDF: gói miễn phí và kỳ dùng thử luôn có; đã trả phí Pro thì tắt được ở Cài đặt → Biên bản. Hết gói thì file mới có lại, file cũ không đổi.
- Gói Nano nghe lại cuộc họp rồi dịch luôn phần chữ mới.
- Bản dịch đủ 8 ngôn ngữ cũng áp dụng cho bản này: 30 loại prompt, tên app trong prompt là "Meet Note". Nút Nhập file vẫn nằm trên thanh vì bản này không có Từ điển. Điều khoản và chính sách vẫn chỉ có tiếng Anh, chờ luật sư.
- Sửa, lưu và khoá prompt, "không hỏi lại" và dòng "Meet Note · wtemple.app" bấm được ở cuối trang như bản đầy đủ. Dòng này đi cùng watermark: gói miễn phí và kỳ dùng thử luôn có, đã trả phí Pro thì tắt được.

### Chọn ngôn ngữ ghi âm bằng bảng ô tích
- Cạnh nút Ghi âm chỉ còn một nút hiện ngôn ngữ đang chọn (ví dụ "VI+JA"). Bấm vào là mở bảng ô tích: tích tùy ý từ 1 đến 5 ngôn ngữ, lưu ngay khi tích. 8 ngôn ngữ chính hiện sẵn, 17 ngôn ngữ còn lại nằm trong "Thêm ngôn ngữ khác".
- Màn đang ghi cũng chỉ còn một nút như vậy, thay thanh "JA | VI | VI+JA". Tích bao nhiêu ô cũng chỉ đổi một lần, lúc đóng bảng, nên chữ trực tiếp không bị ngắt nhiều lần. Ngôn ngữ đổi khi đang ghi cũng dùng cho lần ghi sau.
- Bỏ ba mục "Ngôn ngữ chuyển nhanh" trong Cài đặt và nút chọn chúng ở màn đang ghi, vì không còn thanh chuyển nhanh.

### Chỉnh cài đặt cuộc họp khi không ghi âm
- Cài đặt → Ghi âm có thêm mục "Cài đặt cho cuộc họp": chọn sẵn bộ cài đặt cho lần ghi tới, tạo, sửa, đổi tên hoặc xoá bộ, chỉnh loại cuộc họp, ngôn ngữ, chế độ micro và dự án. Trước đây chỉ mở được sau khi bấm Ghi âm.

### Màn đang ghi: khu thông tin tự ẩn thành một nút
- Khu có sóng âm, nguồn ghi, loại cuộc họp và ngôn ngữ chỉ hiện khi bấm nút ở góc trên bên phải. Chạm hoặc kéo ở bất kỳ chỗ nào khác thì ẩn ngay; không chạm gì thì tự ẩn sau 6 giây. Đang chọn trong hộp thoại mở từ khu này thì không bị ẩn giữa chừng.

### Thông báo lỗi dễ hiểu, tải gói ngôn ngữ không phải tải lại từ đầu
- Khi có lỗi, app chỉ hiện một câu dễ hiểu và việc cần làm. Nội dung kỹ thuật nằm sau nút "Chi tiết kỹ thuật" (sao chép được) và trong file "Gửi báo lỗi", đã bỏ key, chữ ký và mã đăng nhập trong đường link.
- Câu báo đúng việc hơn: hết chỗ trống, Drive đầy, mô hình AI không dùng được, máy không đọc được file âm thanh. Lỗi khi tải gói không còn nhắc tới bản ghi âm hay API key.
- Tải gói ngôn ngữ và mô hình nhận giọng: mất mạng thì app tự thử lại và tải tiếp từ chỗ đã dừng, kể cả sau khi đóng app. Nếu vẫn chưa được, có nút "Tải tiếp (còn … MB)", và app tự tải tiếp khi vào lại Wi-Fi. Phần tải dở quá 7 ngày được xoá.

### Bộ prompt làm báo cáo bằng app AI, có dẫn hướng
- Cuối màn hình cuộc họp có hai nút cạnh nhau: **Chọn loại** và **Gửi sang AI**. Chọn loại xong là prompt được chép sẵn; bấm Gửi sang AI thì chọn ChatGPT, Claude, Gemini… có trên máy, app đó mở ra với file chép lời và prompt. Ô chat trống thì chỉ cần dán.
- 32 loại báo cáo cho 6 nhóm nghề (dùng chung, kinh doanh, sản xuất, xây dựng – IT, nhân sự – đào tạo, chuyên môn khác), trình bày kiểu báo cáo Nhật: khung thông tin đầu trang, kết luận trước, kẻ bảng, khổ A4 để in, ô ký duyệt cho loại trang trọng. Xem được prompt trước khi dùng; mẫu riêng trong Cài đặt → Biên bản cũng nằm trong danh sách.
- **Không hỏi lại:** tích "Luôn dùng loại này" trong danh sách loại báo cáo và "Luôn mở app này" khi chọn app AI. Từ đó bấm Gửi sang AI là gửi luôn. Đổi lại ngay cạnh nút gửi, hoặc trong Cài đặt → Biên bản.
- **Sửa prompt:** chạm vào bút chì cạnh từng loại báo cáo (hoặc Cài đặt → Biên bản) để xem, sửa và lưu. Prompt luôn khoá khi mở ra và khoá lại sau khi lưu, nên không sửa nhầm; có nút lấy lại bản gốc. Bản đã sửa được đồng bộ sang máy khác.
- **Dòng "MeetNote · wtemple.app"** ở cuối mỗi trang PDF và Word, chạm vào là mở trang web. Tắt cùng watermark. Prompt và mục gửi nhiều cuộc họp ưu tiên file PDF.
- Hai mục cũ "Báo cáo trợ lý giám đốc bằng app AI" và "Phân tích bằng app ChatGPT / Claude / Gemini" gộp vào đây.
- **Hướng dẫn kiểu spotlight:** cả màn hình tối đi, chỉ sáng chỗ cần bấm trong vài giây. Dùng cho hai nút trên, tải gói ngôn ngữ, tải gói dịch, gợi ý Bối cảnh của tôi và Lịch họp. Mỗi hướng dẫn hiện một lần, chạm đâu cũng đóng, không bao giờ hiện khi đang ghi âm. Xem lại: Cài đặt → Giới thiệu.
- **Watermark MeetNote** mờ sau nội dung của file PDF và Word. Tắt được ở Cài đặt → Biên bản; bản Google Play chỉ tắt được khi có gói trả phí.

### Điều khoản, quyền riêng tư và dữ liệu
- Mở app lần đầu (và lần đầu sau khi cập nhật) có màn đọc và đồng ý Điều khoản sử dụng, Chính sách quyền riêng tư. App lưu phiên bản và thời điểm bạn đồng ý. Xem lại ở Cài đặt → Giới thiệu.
- Chính sách nói rõ dữ liệu của các tính năng mới: dịch trực tiếp, Bối cảnh của tôi, lịch họp và nhắc giờ, sao lưu điện thoại của Android, phông chữ PDF, thùng rác.
- **Sửa lỗi mất cuộc họp đã hẹn khi đồng bộ:** cuộc họp hẹn trên máy khác nay hiện ngay và được nhắc, không còn bị ghi đè. Hai máy cùng thêm thì giữ cả hai. Khôi phục từ file sao lưu cũng vậy.
- Xoá dự án thì bảng thuật ngữ của nó chuyển theo cuộc họp lên dự án cha (hoặc dùng chung), không còn bị bỏ rơi.
- Câu thông báo mẫu trước khi ghi không còn hứa "chỉ chia sẻ với người tham dự", vì biên bản thường còn gửi cho cấp trên.
- Ghi đúng giấy phép của gói tiếng Việt Zipformer (Apache 2.0), gói tiếng Nhật Parakeet (CC BY 4.0) và SenseVoice.

### Tự đặt tên cuộc họp trên máy, không cần AI
- Chép lời xong là cuộc họp có tên theo nội dung, ví dụ "Phỏng vấn: đối ngoại, đơn hàng, gọi điện", thay cho "Cuộc họp 2026-12-23 14:13". Gồm loại cuộc họp (khi lời nói cho thấy rõ) và 2–3 chủ đề được nhắc nhiều nhất. Chạy ngay trên máy, không tốn tiền, không cần mạng. Đọc được chủ đề tiếng Việt, Nhật, Anh.
- Chưa có lời hoặc nói quá ít: đặt theo buổi, ví dụ "Ghi âm sáng thứ Bảy".
- Tên bạn gõ không bao giờ bị ghi đè. Tên trong lịch và tên do AI viết vẫn được ưu tiên hơn tên này.
- Khi đổi tên có sẵn vài gợi ý để chạm chọn, dùng được cả cho cuộc họp cũ. App không tự đổi tên cuộc họp cũ.

### Lịch họp và hẹn giờ họp
- Menu bên trái có thêm hai mục dưới "Chuẩn bị cuộc họp":
  - **Lịch họp:** xem cả tháng, ngày nào có họp thì có chấm. Chạm vào ngày để xem cuộc họp đã ghi, cuộc họp đã hẹn và (nếu cho phép) sự kiện trong lịch của điện thoại hoặc Google. Vuốt ngang để đổi tháng.
  - **Hẹn giờ họp:** chọn ngày giờ và lúc nhắc (đúng giờ, 5, 10, 15, 30 phút, 1 giờ, 1 ngày trước, hoặc không nhắc). Mặc định nhắc trước 10 phút.
- **Android báo cả khi app đã đóng.** Chạm thông báo để xem cuộc họp, hoặc bấm "Bắt đầu ghi" ngay trên thông báo. Màn hình khoá không hiện tên cuộc họp. App không tự bật ghi âm khi đang đóng.
- Android có thể nhắc trễ vài phút nếu chưa cho phép báo đúng giờ; màn hẹn giờ có nút để cho phép.
- **Windows:** chỉ nhắc khi app đang mở.
- Cuộc họp đã chuẩn bị sẵn có đặt giờ từ trước cũng được nhắc trước 10 phút.

### Dịch song ngữ trực tiếp khi ghi âm (Android, miễn phí)
- Bản dịch hiện ngay dưới từng câu gốc. Câu gốc luôn còn nguyên ở trên. Tên, số và thuật ngữ được in đậm ở cả hai dòng để dò cho nhanh.
- Dịch bằng Google ML Kit ngay trên điện thoại, miễn phí cho mọi người, không cần API key. Mỗi ngôn ngữ tải một lần khoảng 35 đến 50 MB. Lời nói không gửi cho Google; Google nhận số liệu kỹ thuật về tính năng dịch.
- **Hạn chế lệch ý, cho mọi cặp ngôn ngữ:** bỏ tiếng ậm ừ trước khi dịch; giữ nguyên tên người và thuật ngữ; nếu bản dịch làm rơi thuật ngữ hoặc con số thì ghi thêm ở cuối câu; dịch ngược lại để so với câu gốc và đánh dấu câu có thể lệch ý.
- **Bảng thuật ngữ** cho từng dự án hoặc dùng chung: thêm tay, nhập từ Excel hay CSV. Đang họp mà thấy một từ dịch sai thì chạm vào câu, chọn từ đó và sửa; các câu có từ đó được dịch lại. Bảng này đi theo khi đồng bộ.
- **Bật sẵn từ đầu.** Một nút bật tắt ở màn đang ghi và ở Cài đặt → Gói ngôn ngữ, app nhớ cho lần sau; ai đã tắt thì vẫn tắt.
- **Chưa có gói dịch thì app gợi ý tải**, ghi rõ dung lượng, ở màn chính, bảng trước khi ghi, màn đang ghi và Cài đặt. App không tự tải; đang dùng dữ liệu di động thì hỏi lại. Tải xong, các câu đã nói trước đó cũng được dịch.
- Lần đầu ghi âm, bảng thông báo hiện trước khi dịch câu đầu tiên và có nút tắt phần dịch.
- Mỗi lần bật, bảng thông báo về bản dịch tự động tự mở từ nút chuông ở góc trên bên phải; có ô "Không hiển thị lại lần sau". Dòng "powered by Google Translate" luôn nằm cạnh bản dịch.
- Bản dịch được lưu cùng bản chép lời để xem lại sau cuộc họp, chưa có trong file xuất ra.

### Sửa lỗi trên Android: đọc lại bản ghi thỉnh thoảng bị lỗi
- Khi chép lời ngay trên máy từ file ghi âm đã nén, hoặc khi nhận ra giọng người quen, app đôi khi báo lỗi hoặc bỏ qua bước đó vì hỏi bộ giải mã quá sớm. Nay app chờ có âm thanh rồi mới hỏi.

### Sửa lỗi trên Windows: họp Việt + Nhật chỉ dùng gói Dolphin
- Từ khi có gói Cohere Nano, app Windows chưa cài gói này lại bỏ qua gói Tiếng Việt và gói tiếng Nhật trong cuộc họp trộn, nên chép kém hẳn. Nay các gói đó được dùng lại như trước.

### Sửa lỗi trên Android: thỉnh thoảng không đọc lại được một đoạn ghi âm
- Lúc nghe lại cuộc họp để chép kỹ hơn hoặc để nhận người nói, máy chậm có khi báo lỗi giải mã. Nay app chờ bộ giải mã sẵn sàng.

### Điện thoại Android mạnh cũng dùng được gói Cohere Transcribe 2 Nano
- Có trong Gói ngôn ngữ trên điện thoại 64-bit từ 8 GB RAM (tải khoảng 516 MB, chiếm 955 MB). App không tự tải.
- Trong lúc họp vẫn dùng gói nhẹ, nên không tốn thêm pin và không lo thiếu bộ nhớ khi đang ghi. Họp xong, app nghe lại cả cuộc họp bằng gói này và thay phần chữ đã chép.
- Nếu máy chép chậm hơn thời gian nói, hoặc lần nghe lại bị ngắt, app giữ lời chép lúc họp.
- Cuộc họp có dịch trực tiếp cũng được nghe lại: app dịch luôn phần chữ mới ngay trên máy, theo Bảng thuật ngữ và các từ bạn đã sửa. Nếu dịch lại bị lỗi hoặc quá lâu, app giữ cả lời chép và bản dịch lúc họp.
- Gói cần ít bộ nhớ hơn trước: khoảng 1,2 GB. Trong Gói ngôn ngữ, gói được đưa lên phần gợi ý.

### Bối cảnh của tôi
- Ô "Ngữ cảnh / thuật ngữ" thành trang riêng (Cài đặt → Người & từ ngữ → Bối cảnh của tôi): vai trò, lĩnh vực, kiểu báo cáo muốn có, công ty, khách hàng, dự án, người hay họp cùng, từ hay dùng. Phần lớn chỉ cần chạm để chọn; ghi chú cũ được giữ nguyên ở cuối trang.
- App xem lại các cuộc họp 90 ngày gần đây ngay trên máy (không dùng AI, không tốn lượt) và gợi ý mục nên thêm hoặc nên bỏ. Chỉ khi bạn bấm Đồng ý thì mới đổi, và hoàn tác được. Mục bạn không chọn sẽ không gợi ý lại.
- Gợi ý mỗi tuần một lần ở màn hình chính, tự bật trong 3 tháng đầu kể từ lần mở đầu tiên có tính năng này. Sau đó tự tắt; bạn bấm "Phân tích ngay" khi cần hoặc bật lại "Tự gợi ý mỗi tuần".
- Những mục này giúp nghe đúng tên riêng và giúp AI viết báo cáo hiểu bối cảnh; được sao lưu và đồng bộ cùng dữ liệu đã học. Tên trong trang này cũng được giữ nguyên khi dịch trực tiếp và dùng khi app tự đặt tên cuộc họp.

### Cắm thêm mic ngoài
- **Android tự dùng mic ngoài khi cắm:** mic cúc áo, mic không dây (cục thu cắm USB), mic chân 3.5 mm. Cắm giữa lúc đang ghi thì app chuyển sang mic đó; rút ra thì ghi tiếp bằng mic của máy.
- **Chọn mic trong app** (Cài đặt → Ghi âm, bảng trước khi ghi, hoặc ngay lúc đang ghi). App nhớ mic đã chọn. Trên Windows mặc định theo cài đặt của Windows; mic USB cắm thêm lúc đang ghi thì được dùng luôn.
- Màn hình ghi hiện tên mic đang thu. Trên Android tên này lấy từ hệ thống, nên biết chắc mic ngoài có được dùng thật không.
- Với mic ngoài, app không bật lọc ồn và lọc tiếng vang của điện thoại.
- Có hướng dẫn đặt mic khi phòng họp chỉ nghe được qua loa.
- Sửa lỗi: rút mic hoặc tai nghe khi đang ghi thẳng ra file nén thì bản ghi bị tạm dừng mà không báo.

### Gói nghe mới cho Windows: Cohere Transcribe 2 Nano (tùy chọn)
- Trong Gói ngôn ngữ trên Windows có thêm gói này (tải khoảng 516 MB, chiếm 955 MB trên ổ cứng, cần RAM từ 8 GB). Chạy ngay trên máy, không gửi gì lên mạng. App không tự tải: bạn chọn thì mới dùng, xóa đi là app quay lại các gói cũ.
- Gói này tự nhận ra tiếng Việt, Nhật, Anh, kể cả khi đổi giữa câu. Đo với câu đọc rõ: khoảng 4 lỗi trên 100 từ tiếng Việt, 3 lỗi trên 100 chữ tiếng Nhật, 5 lỗi trên 100 từ tiếng Anh.
- Nghe được cả người nói nhỏ hoặc ngồi xa. Câu app không chắc được đánh dấu; câu rất ngắn mà app gần như chỉ đoán thì bỏ.
- Danh sách thuật ngữ chưa giúp được gói này lúc nghe.

### Nâng cấp lấy từ bản thương mại
Vẫn dùng API key của bạn. Không có phần gói cước, máy chủ hay đăng ký.
- **Báo cáo trình giám đốc ngay trong app:** tab "Báo cáo" của mỗi cuộc họp có kết luận chính, bảng việc cần quyết định, nội dung đã thống nhất, rủi ro và hướng xử lý, bảng việc tiếp theo, điểm cần nghe lại (chạm giờ để nghe). Xuất Word và PDF có bảng thật. Con số không có trong bản chép lời được đánh dấu. Gói trả phí: tự viết cùng lúc với biên bản, thêm 1 lượt gọi AI mỗi cuộc họp. Gói miễn phí: bấm "Viết báo cáo này" khi cần. Cuộc họp cũ cũng viết thêm được.
- PDF xuất từ app có bảng thật; trước đây bảng bị in thành chữ thô.
- **Màn chép lời trực tiếp mới, chữ phủ cả màn hình:** đồng hồ nằm trên thanh tiêu đề; sóng âm, nguồn ghi và loại cuộc họp nằm trong một nút; thanh nút tự ẩn sau 6 giây, kéo xuống cùng (hoặc chạm nút nhỏ) thì hiện lại, khi tạm dừng thì giữ nguyên. Kéo lên đọc lại được từ câu đầu tiên, câu mới không làm trôi chỗ đang đọc. Cảnh báo mất mic, hết chỗ, mất kết nối vẫn luôn hiện. Khoảng lặng từ 1,5 giây thì sang đoạn mới, dòng đầu thụt vào.
- Nút chuyển nhanh dùng được 2 hoặc 3 ngôn ngữ, bấm thẳng vào ngôn ngữ cần dùng. Lúc đang ghi vẫn có thêm lựa chọn trộn ngôn ngữ và danh sách đầy đủ.
- **Tốn ít tiền AI hơn khi dùng Claude:** các phần của một báo cáo dùng chung bản chép lời đã gửi. Ước tính giảm khoảng 40% tiền viết báo cáo, chưa đo với Claude thật.
- Số viết bằng chữ tiếng Anh, Nhật, Trung ("one thousand and twenty", "二千") cũng được hiểu đúng, nên không còn báo nhầm là số không có trong cuộc họp.
- **Nhắc theo thói quen (Android):** quá giờ họp quen thuộc 15 phút mà chưa ghi thì nhắc; lâu không dùng cũng nhắc. Nhiều nhất mỗi tuần một lần, ba lần rồi thôi. Tính ngay trên máy; tắt được trong Cài đặt → Ghi âm.
- Cài đặt → Giới thiệu có trang ghi nguồn và giấy phép của các mô hình giọng nói.

### Đang họp vẫn chuyển được sang song ngữ
- Màn hình đang ghi có thêm lựa chọn song ngữ cạnh hai ngôn ngữ chuyển nhanh, ví dụ "VI | JA | VI+JA". Chạm một lần là từ lúc đó app nghe cả hai ngôn ngữ, kể cả khi đổi giữa câu; chạm lại một ngôn ngữ để quay về.
- Nút mũi tên bên cạnh mở danh sách đầy đủ: chọn ngôn ngữ khác, hoặc tự chọn các ngôn ngữ để trộn.
- Chép lời trên máy: thiếu gói cho cặp ngôn ngữ vừa chọn thì app tự tải khi có Wi-Fi. Đoạn chưa nghe được trong lúc chờ sẽ được chép sau buổi họp.
- Sửa lỗi: đổi ngôn ngữ giữa chừng khi chép trực tiếp bằng AssemblyAI không có tác dụng.

### Họp có phiên dịch Việt - Nhật: chép đủ và đúng hơn
Đo trên một cuộc họp thật dài 46 phút, chép lời ngay trên máy.
- Tiếng Nhật dùng gói Parakeet · 日本語 (khoảng 490 MB, tải qua Wi-Fi) trên máy tính và điện thoại từ 8 GB RAM. Tên riêng và câu nói nhanh đúng hơn. Trong lúc chờ tải, gói SenseVoice đã cài vẫn được dùng. Cuộc họp có thêm tiếng Hàn hoặc tiếng Trung vẫn dùng SenseVoice.
- Phiên dịch nói nối ngay sau người nói mà không nghỉ: app tách câu ở chỗ đổi ngôn ngữ, nên phần tiếng Việt hoặc tiếng Nhật đi trước không còn bị mất.

### Cuộc họp có thêm ngôn ngữ chưa chọn: app báo và chép lại được
Rút ra từ 3 cuộc họp thật, tổng 4 giờ 27 phút.
- Chọn "Tiếng Việt" mà có đoạn nói tiếng Nhật hoặc tiếng Anh thì trước đây đoạn đó ra chữ vô nghĩa mà app không báo. Giờ màn hình cuộc họp hiện khoảng bao nhiêu phút, từ lúc nào; chạm vào ngôn ngữ đó là chép lại được. Áp dụng cho cả cuộc họp cũ.
- Cuộc họp trộn tiếng Việt với tiếng Anh (có thể thêm Nhật, Hàn, Trung) được chép trên máy bằng gói Tiếng Việt và gói SenseVoice, thay cho Whisper base. Cần máy từ 6 GB RAM.
- Người nói liền không nghỉ: câu dài hơn 30 giây được cắt ở chỗ nhỏ tiếng nhất, nên tốn ít bộ nhớ hơn.
- Cảnh báo "Số không thấy trong bản ghi" hiểu số nói bằng chữ ("hai mươi lăm" là 25), nên bớt báo sai.

### Họp càng nhiều, app càng hiểu: nhớ theo dự án, báo cáo nối tiếp, xác nhận bằng cách chạm
- **Nhớ theo từng dự án:** người hay họp, từ ngữ và việc còn tồn được rút ra từ các cuộc họp trước của cùng dự án (không có dự án thì theo cùng tên hoặc cùng sự kiện lịch). Màn hình "Chuẩn bị ghi âm" chọn sẵn người hay dự và liệt kê việc còn tồn; chạm để đổi hoặc đánh dấu đã xong.
- Khi nghe, tên và từ của dự án được ưu tiên trước; tên người và thuật ngữ xếp xen kẽ nên danh sách tên dài không còn đẩy thuật ngữ ra ngoài.
- **Báo cáo nối tiếp:** mục "So với cuộc họp trước" cho biết việc cũ nào đã xong, việc nào còn treo, quyết định nào đã đổi, kèm câu nói làm căn cứ. Không có câu làm căn cứ thì không ghi là đã xong. Mỗi báo cáo tốn thêm 1 lượt gọi AI khi có việc hoặc quyết định cũ.
- Việc cần làm trong báo cáo đánh dấu xong được, và không bị nhắc lại ở lần sau.
- **Xác nhận nhanh sau cuộc họp:** từng câu hỏi một (thuộc dự án nào, giọng của ai, từ nào đúng, từ mới viết đúng chưa), nghe lại được đoạn đó, chạm là tự sang câu kế. Cuối cùng app gợi ý lưu giọng; chỉ lưu khi bạn bấm xác nhận họ đã đồng ý. Có nút Hoàn tác.
- Vai trò, công ty ghi trong hồ sơ người tham gia được gửi cho AI khi viết báo cáo.
- Tắt "Tự rút kinh nghiệm" thì app không dùng các cuộc họp trước.

### Mỗi lần ghi luôn bắt đầu với cả micro và âm thanh máy
- Áp dụng cho cả Android và Windows, kể cả khi trước đây đã chọn nguồn khác. Muốn chỉ ghi micro hoặc chỉ âm thanh máy thì chọn trong "Cài đặt chuyên sâu" trước khi ghi; lựa chọn đó chỉ dùng cho lần ghi ấy. Bộ cài đặt đã lưu và thói quen không còn đổi nguồn ghi.
- Android hỏi quyền chia sẻ màn hình mỗi lần ghi, vì đây là cách duy nhất để ghi âm thanh máy. Micro ghi ngay trong lúc chờ trả lời. Từ chối thì app vẫn ghi tiếp bằng micro, và có nút "Ghi âm thanh máy" để bật lại.
- Âm thanh máy tự ngừng giữa chừng (bấm dừng chia sẻ, hoặc máy tự ngắt khi khoá màn hình) thì app báo và cho bật lại; micro vẫn ghi.
- Android đôi khi chưa cho mở âm thanh máy ngay sau khi vừa đồng ý: app tự thử lại vài lần trước khi báo. Dòng báo chỉ ghi micro được thu gọn để không tràn trên màn hình nhỏ.

### Tắt micro khi họp online không còn bị báo là mất tiếng
- Ghi "Cả hai" mà micro đang tắt: app vẫn ghi âm thanh máy tính như trước, và màn hình ghi chỉ nhắc nhẹ là micro đang tắt thay cho cảnh báo đỏ. Cảnh báo vẫn hiện khi cuộc gọi hoặc app khác chiếm micro, hoặc khi cả hai phía đều không có tiếng.
- Trong cuộc họp, "Đoạn không ghi được tiếng" chỉ còn những đoạn từ 1 phút trở lên mà cả micro và máy tính đều im. Áp dụng cho cả cuộc họp đã ghi.
- Dải này gọn trong một dòng, bấm để xem từng đoạn, không còn che báo cáo và bản ghi.

### Thùng rác: khôi phục được cuộc họp đã xoá trong 30 ngày
- Cuộc họp bị xoá, và bản ghi bị huỷ giữa chừng, được chuyển vào Thùng rác trên máy cùng file ghi âm. Sau 30 ngày app tự xoá hẳn.
- Mở menu ☰ → *Thùng rác* để xem, khôi phục, xoá hẳn từng cuộc họp hoặc dọn sạch. Ngay sau khi xoá có nút *Hoàn tác*.
- Đồng bộ Drive: cuộc họp bị xoá ở máy khác cũng vào Thùng rác của máy này. Khôi phục ở một máy thì cuộc họp trở lại trên Drive và các máy khác. Cuộc họp đã chuyển âm thanh lên Drive thì Drive giữ âm thanh tới khi cuộc họp bị xoá hẳn.

### Gửi bản chép lời sang app AI có sẵn gợi ý "Báo cáo trợ lý giám đốc"
- Mục mới "Báo cáo trợ lý giám đốc bằng app AI" trong menu gửi của cuộc họp: gửi file chép lời kèm gợi ý để Claude, ChatGPT, Gemini… lập báo cáo trình giám đốc, bố cục A4 sẵn để in.
- Trên Android, "Gửi nhanh" và "Gửi hoặc lưu file" cũng kèm gợi ý này khi chọn một app AI. Gmail, Zalo và các app khác không nhận gợi ý.
- App AI nào bỏ qua chữ gửi kèm file thì với mục mới, gợi ý vẫn nằm ở đầu file và đã được chép sẵn để dán. Trên Windows: gợi ý và bản chép lời được chép sẵn, dán vào ô chat bằng Ctrl+V.

### Hoàn thiện giao diện bản Windows
- Cửa sổ luôn nằm gọn trên màn hình, không còn thò xuống dưới thanh tác vụ làm mất hàng nút cuối (gặp khi màn hình phóng to 125% hoặc 150%). App nhớ vị trí và cỡ cửa sổ của lần trước, và không cho thu nhỏ quá mức làm vỡ giao diện.
- Nút Ghi âm và nút chuyển ngôn ngữ có thanh riêng ở dưới, không còn đè lên nút của các cuộc họp. Cửa sổ rộng thì danh sách dự án hiện sẵn bên trái.
- Menu ⋮ dài của cuộc họp tách thành "Gửi & lưu", "Xử lý lại" và ⋮, mở ra thấy hết không cần cuộn.
- Bấm chuột phải (hoặc nút ⋮) trên cuộc họp để đổi tên, chuyển dự án, gửi, chọn nhiều, xoá; bấm chuột phải trên một câu trong bản ghi để sửa. Kéo chuột được ở các hàng nút cuộn ngang.
- Phím tắt: Ctrl+N ghi âm, Ctrl+F tìm, Ctrl+O nhập file, Ctrl+, cài đặt, Alt+← hoặc nút lùi của chuột để quay lại.
- Đóng cửa sổ khi đang ghi âm thì app hỏi, rồi dừng và lưu trước khi thoát.
- Thông báo ở góc dưới gọn lại, không che cả hàng. Màn hình đang ghi có nút "Dừng & tổng hợp" ghi rõ chữ và không bị tràn khi cửa sổ thấp. Các câu chỉ đúng với điện thoại được sửa lại.

### Chép lời trên máy chính xác hơn
- Họp trộn tiếng Việt với Nhật, Hàn hoặc Trung: gói Dolphin chỉ còn nhận ra câu nào là tiếng gì, rồi gói chuyên tiếng đó chép lại câu ấy (Zipformer cho tiếng Việt, SenseVoice cho Nhật, Hàn, Trung). Đo với câu mẫu Việt – Nhật, số lỗi còn khoảng một nửa. App tự tải thêm hai gói này (khoảng 220 MB) khi có Wi-Fi; trong lúc chưa có thì vẫn chép bằng Dolphin.
- Tiếng Anh và các tiếng châu Âu dùng gói Parakeet (khoảng 490 MB, tải qua Wi-Fi) thay cho SenseVoice hoặc Whisper base.
- Máy dưới 6 GB RAM vẫn dùng các gói nhẹ như trước. Gói bạn đã xoá sẽ không tự tải lại để nâng chất lượng.
- Từ điển riêng, tên người và thuật ngữ đã học được gửi kèm khi chép trực tiếp bằng AssemblyAI và Gemini, và được gói tiếng Việt trên máy ưu tiên khi nghe. Các gói khác trên máy chưa nhận được từ điển.

### Không còn chép ra ngôn ngữ lạ khi nghe không rõ
- Đã chọn ngôn ngữ nào (một hay nhiều, bất kỳ ngôn ngữ nào app hỗ trợ) thì bản chép chỉ giữ ngôn ngữ đó. Câu nghe không rõ bị đoán sang ngôn ngữ khác được bỏ ra. Tên riêng và từ tiếng Anh vẫn giữ. Chọn "Tự nhận diện" thì không lọc.
- Nếu lọc sẽ mất hơn nửa bản chép của dịch vụ đám mây (chọn nhầm ngôn ngữ cuộc họp) thì giữ nguyên tất cả.
- Màn hình đang ghi trên điện thoại hẹp: chọn nhiều ngôn ngữ không còn đẩy nút Dừng ra ngoài.
- Soniox và AssemblyAI được báo chỉ dùng các ngôn ngữ đã chọn, cả khi chép trực tiếp. Gemini được dặn bỏ qua đoạn không nghe rõ thay vì viết sang ngôn ngữ khác.

### Sửa 12 lỗi logic, 5 lỗi có thể làm mất dữ liệu
- Đồng bộ Drive: thư mục dữ liệu trống hoặc khác (ổ rời chưa cắm, vừa đổi thư mục) không còn bị hiểu là người dùng đã xoá; dữ liệu trên Drive được tải về. Bản sửa làm trong lúc đồng bộ không bị mất hay bị ghi đè. Cuộc họp vừa sửa ở máy này mà máy khác đã xoá thì được giữ lại. Cuộc họp đang mở trên màn hình được để tới lần đồng bộ sau.
- Hoàn tác không còn kéo về bản chép lời cũ sau khi chép lại, và vẫn nghe được file ghi âm đã nén.
- Đoạn cuối của bản chép trực tiếp chưa kịp về chữ được đánh dấu để chép bù, cả khi chuyển phiên giữa cuộc họp.
- Danh sách cuộc họp không còn ghi đè báo cáo vừa xong thành "bị gián đoạn".
- Bấm xử lý hai lần liền chỉ chạy (và tính phí) một lần. Chép lại bị lỗi thì "Thử lại" sẽ chép lại. Đổi ngôn ngữ thì không dùng lại kết quả của ngôn ngữ cũ.
- Cuộc họp xoá rồi khôi phục ngay vẫn sửa và lưu được. File dự án, người nói hoặc chuẩn bị họp bị hỏng được giữ một bản sao trước khi ghi file mới.
- Từ đã học bị xoá ở một máy không quay lại từ máy khác. Nhãn "Hôm nay"/"Ngày mai" đúng cả vào ngày đổi giờ.

### Các cài đặt ăn khớp với nhau
- "Ngôn ngữ cuộc họp" trong Cài đặt có tác dụng cho lần ghi sau (nút chuyển nhanh ở màn hình chính đổi theo).
- Đổi ngôn ngữ báo cáo, loại cuộc họp hoặc nguồn ghi trong Cài đặt thì dùng ngay; thói quen chỉ tính từ các cuộc họp sau lần đổi đó.
- Chữ đang gõ trong ô cài đặt không mất khi thoát bằng nút Back của Android (API key vẫn phải bấm Lưu).
- Hết ngân sách hoặc hết lượt miễn phí: bản chép lời làm trên máy vẫn hoàn tất, chỉ báo cáo AI phải chờ. Chép trực tiếp qua mạng không chạy khi đã hết ngân sách hoặc số dư; máy có gói ngôn ngữ thì chép trên máy.
- Thẻ trạng thái không còn báo thiếu key khi app vẫn ghi và chép lời được trên máy.
- Từ điển riêng được gửi kèm khi chép trực tiếp bằng Soniox. Thêm ô model nhanh cho OpenRouter và các ghi chú về hãng chép lời, chất lượng âm thanh, số lượt của báo cáo nhanh.

### Lưu bộ cài đặt ghi âm, chạm một thẻ là xong
- Màn hình "Chuẩn bị ghi âm" gọn lại: các bộ cài đặt đã lưu hiện thành thẻ, chạm một thẻ là áp dụng hết (loại cuộc họp, ngôn ngữ cuộc họp, ngôn ngữ báo cáo, nguồn ghi, chế độ micro, dự án). Một dòng tóm tắt cho biết sẽ ghi với cài đặt nào.
- Các mục chi tiết nằm trong nút "Cài đặt chuyên sâu". Chỉnh xong bấm "Lưu thành bộ mới" và đặt tên; bộ đang dùng mà có thay đổi thì có thêm nút "Cập nhật". Nút ⋮ trên thẻ để đổi tên hoặc xoá.
- Lần sau mở lên, bộ dùng gần nhất được chọn sẵn, kể cả khi ghi ngay không hỏi. Cuộc họp đã chuẩn bị trước vẫn dùng lựa chọn riêng của nó.
- Bộ cài đặt lưu riêng trên từng máy, vì nguồn ghi và micro mỗi máy mỗi khác.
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
