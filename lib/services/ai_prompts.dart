/// Ready-made instructions ("prompts") that turn a transcript into a
/// professional report in an AI app the user already has (ChatGPT, Claude,
/// Gemini...). Each kind of report brings its own sections; all share the
/// same rules and the layout of a Japanese business report: a box with the
/// facts on top, the conclusion first, ruled tables, ready to print on A4.
library;

import '../brand.dart';
import '../edition.dart';
import '../languages.dart';
import 'ai_prompt_texts.dart';

/// Groups of reports by trade, in the order they are offered.
enum AiGroup { common, business, factory, build, people, expert }

/// One kind of report. Texts here are (Vietnamese, English), the other
/// interface languages are in ai_prompt_texts.dart: the user sees the
/// instructions in the chat box, and the report itself comes in the report
/// language.
class AiReport {
  const AiReport(
    this.id,
    this.group, {
    required this.role,
    required this.doc,
    required this.sections,
    this.rule,
    this.page,
    this.stamp = false,
  });

  final String id;
  final AiGroup group;

  /// Who the AI writes as.
  final (String, String) role;

  /// What it writes, with the Japanese name of the form where there is one.
  final (String, String) doc;

  /// "Heading – table: A | B", in order.
  final List<(String, String)> sections;

  /// What this kind of report must watch out for.
  final (String, String)? rule;

  /// Paper and length, where one or two pages do not fit.
  final (String, String)? page;

  /// Has empty boxes for the signatures of writer, checker and approver.
  final bool stamp;

  /// Key of its name in the interface strings.
  String get nameKey => 'ai_r_$id';

  /// Its texts in [uiLang]; null for Vietnamese and English.
  PromptText? textsIn(String uiLang) => promptTexts[uiLang]?.reports[id];

  /// Section headings on one line, to tell what is in the report.
  String outline(String uiLang) => [
    for (final s
        in textsIn(uiLang)?.sections ??
            [for (final s in sections) _pick(s, uiLang)])
      s.split(' – ').first,
  ].join(' · ');
}

/// The user's own template (Settings.customTemplate) as a kind of report.
const customReportId = 'custom';

String _pick((String, String) s, String uiLang) => uiLang == 'vi' ? s.$1 : s.$2;

const _next = (
  'Việc tiếp theo – bảng: Việc | Phụ trách | Hạn',
  'Next steps – table: Task | Owner | Due',
);
const _again = (
  'Điểm cần nghe lại – kèm mốc thời gian',
  'Points to listen to again – with timestamps',
);

/// The kinds of report offered. The commercial edition leaves out the two
/// that rate a job candidate or write a patient's record: European law
/// treats the first as high risk, its own terms forbid rating people, and
/// Google Play asks for a health declaration for the second.
final List<AiReport> aiReports = [
  for (final r in _reports)
    if (!isPlayEdition || !const {'interview', 'health'}.contains(r.id)) r,
];

const _reports = <AiReport>[
  // Every trade.
  AiReport(
    'exec',
    AiGroup.common,
    role: ('người phân tích cuộc họp', 'a meeting analyst'),
    doc: (
      'báo cáo phân tích, kết luận trước',
      'an analysis report that puts the conclusion first',
    ),
    page: ('A4 dọc, khoảng 3 trang', 'A4 portrait, about 3 pages'),
    rule: (
      'Viết đủ chi tiết để người không dự họp nắm được: mỗi chủ đề nêu ai nói gì, lý do, con số và kết quả. Mọi số tiền, số lượng, tỷ lệ, ngày tháng quan trọng phải có trong báo cáo, đúng như lời nói và kèm đơn vị; không tự tính số mới. Cuộc họp ngắn thì báo cáo ngắn hơn, không lặp ý cho đủ trang.',
      'Give enough detail for somebody who was not there: for each topic who said what, why, the figures and the outcome. Every important amount, quantity, rate and date must be in the report, as said and with its unit; do not calculate new figures. A short meeting gives a shorter report: never repeat points to fill pages.',
    ),
    sections: [
      (
        'Kết luận chính – 4–6 câu, kèm các con số quan trọng nhất',
        'Main conclusion – 4-6 sentences with the figures that matter most',
      ),
      (
        'Bối cảnh và mục đích – 1 đoạn ngắn',
        'Background and purpose – one short paragraph',
      ),
      (
        'Số liệu chính – bảng: Hạng mục | Con số | Ý nghĩa, so sánh, điều kiện',
        'Key figures – table: Item | Figure | Meaning, comparison, conditions',
      ),
      (
        'Nội dung theo từng chủ đề – mỗi chủ đề một tiểu mục, 3–6 câu và kết quả',
        'Discussion by topic – one sub-section each, 3-6 sentences and the outcome',
      ),
      (
        'Việc cần quyết định – bảng: Vấn đề | Tình trạng | Đề xuất và lý do',
        'Decisions needed – table: Issue | Status | Recommendation and why',
      ),
      (
        'Nội dung đã thống nhất – gạch đầu dòng, kèm con số và điều kiện',
        'What was agreed – bullets with figures and conditions',
      ),
      (
        'Rủi ro – bảng: Rủi ro | Ảnh hưởng | Hướng xử lý, quan trọng nhất trước',
        'Risks – table: Risk | Impact | How to handle it, most important first',
      ),
      _next,
      _again,
    ],
  ),
  AiReport(
    'facts',
    AiGroup.common,
    role: (
      'thư ký tổng hợp số liệu cuộc họp',
      'the secretary who collects the facts of the meeting',
    ),
    doc: (
      'bảng liệt kê toàn bộ mốc thời gian, con số và đầu việc',
      'a complete list of dates, figures and tasks',
    ),
    page: (
      'A4 ngang, số trang theo nội dung',
      'A4 landscape, as many pages as needed',
    ),
    rule: (
      'Liệt kê đủ, không chọn lọc, không gộp dòng, kể cả điều chỉ nhắc thoáng qua. Ghi chú nêu: đã chốt, dự kiến hay đang bàn; điều kiện; số cũ nếu có thay đổi. Thời gian tương đối ("thứ Sáu tới") giữ nguyên lời, chỉ quy ra ngày khi chắc chắn. "Lúc nói" là mốc trong bản chép. Trước khi xuất, đọc lại bản chép từ đầu đến cuối để bổ sung mục còn sót.',
      'List everything: do not select or merge rows, and include what was only mentioned in passing. Notes say whether it is decided, planned or under discussion, the conditions, and the earlier value if it changed. Keep relative dates ("next Friday") as said and add the date only when it is certain. "Said at" is the time in the transcript. Before you finish, read the transcript again from start to end and add what is missing.',
    ),
    sections: [
      (
        'Tổng quan – số mốc thời gian, con số, đầu việc; điều cần chú ý nhất',
        'Overview – how many dates, figures and tasks; what needs attention first',
      ),
      (
        'Mốc thời gian, theo thứ tự ngày – bảng: Số | Ngày, giờ, hạn | Nội dung | Người nói | Ghi chú | Lúc nói',
        'Dates and deadlines, in date order – table: No. | Date, time, deadline | What | Said by | Notes | Said at',
      ),
      (
        'Con số – bảng: Số | Con số, đơn vị | Nói về điều gì | Người nói | Ghi chú | Lúc nói',
        'Figures – table: No. | Figure, unit | What it is about | Said by | Notes | Said at',
      ),
      (
        'Đầu việc – bảng: Số | Việc | Phụ trách | Hạn | Ghi chú | Lúc nói',
        'Tasks – table: No. | Task | Owner | Due | Notes | Said at',
      ),
      (
        'Điểm chưa khớp hoặc chưa rõ – bảng: Nội dung | Vì sao | Cần hỏi ai',
        'What conflicts or is unclear – table: Item | Why | Who to ask',
      ),
    ],
  ),
  AiReport(
    'minutes',
    AiGroup.common,
    role: ('thư ký cuộc họp', 'the meeting secretary'),
    doc: ('biên bản họp (議事録)', 'meeting minutes (議事録)'),
    stamp: true,
    sections: [
      ('Mục đích và kết luận – 2–3 câu', 'Purpose and outcome – 2-3 sentences'),
      (
        'Nội dung theo từng chủ đề – bảng: Chủ đề | Ý kiến chính (ai nói) | Kết quả',
        'Discussion by topic – table: Topic | Main points (who) | Result',
      ),
      (
        'Quyết định – bảng: Số | Nội dung | Người quyết định',
        'Decisions – table: No. | Decision | Decided by',
      ),
      _next,
      (
        'Vấn đề còn treo và lịch họp tới – gạch đầu dòng',
        'Open issues and next meeting – bullets',
      ),
    ],
  ),
  AiReport(
    'tasks',
    AiGroup.common,
    role: ('điều phối viên công việc', 'a task coordinator'),
    doc: ('bảng giao việc và theo dõi', 'a task assignment and tracking sheet'),
    sections: [
      (
        'Tổng quan – số việc, việc gấp nhất',
        'Overview – number of tasks, the most urgent one',
      ),
      (
        'Bảng giao việc – bảng: Số | Việc | Phụ trách | Hạn | Ưu tiên (cao/vừa/thấp) | Trạng thái',
        'Task sheet – table: No. | Task | Owner | Due | Priority (high/medium/low) | Status',
      ),
      (
        'Việc chưa có người nhận hoặc chưa có hạn – bảng: Việc | Còn thiếu gì | Đề xuất',
        'Tasks without an owner or a date – table: Task | What is missing | Suggestion',
      ),
      (
        'Việc phụ thuộc nhau – việc nào phải xong trước',
        'Dependencies – what must be finished first',
      ),
    ],
  ),
  AiReport(
    'daily',
    AiGroup.common,
    role: (
      'nhân viên lập báo cáo cho cấp trên',
      'a team member reporting to a manager',
    ),
    doc: ('báo cáo ngày hoặc tuần (日報・週報)', 'a daily or weekly report (日報・週報)'),
    sections: [
      ('Kết quả nổi bật – 2–3 câu', 'Highlights – 2-3 sentences'),
      (
        'Việc đã làm – bảng: Việc | Kết quả | Mức hoàn thành',
        'Work done – table: Work | Result | Progress',
      ),
      (
        'Vấn đề và cách xử lý – bảng: Vấn đề | Nguyên nhân | Cách xử lý',
        'Problems and actions – table: Problem | Cause | Action',
      ),
      (
        'Kế hoạch kỳ tới – bảng: Việc | Phụ trách | Hạn',
        'Plan for the next period – table: Task | Owner | Due',
      ),
      ('Điều cần cấp trên hỗ trợ', 'Support needed from the manager'),
    ],
  ),
  AiReport(
    'horenso',
    AiGroup.common,
    role: (
      'nhân viên báo cáo theo kiểu Nhật',
      'a team member in a Japanese company',
    ),
    doc: ('báo cáo Hō-Ren-Sō (報告・連絡・相談)', 'a Ho-Ren-So report (報告・連絡・相談)'),
    sections: [
      ('Kết luận – 1–2 câu', 'Conclusion – 1-2 sentences'),
      (
        'Báo cáo (報告) – bảng: Việc | Tình hình | Kết quả',
        'Report (報告) – table: Matter | Situation | Result',
      ),
      (
        'Liên lạc (連絡) – bảng: Thông tin | Ai cần biết | Khi nào',
        'Inform (連絡) – table: Information | Who needs it | When',
      ),
      (
        'Xin ý kiến (相談) – bảng: Vấn đề | Các phương án | Ý kiến của người báo cáo | Cần trả lời trước',
        "Consult (相談) – table: Issue | Options | Reporter's view | Answer needed by",
      ),
    ],
  ),
  AiReport(
    'ringi',
    AiGroup.common,
    role: ('người lập tờ trình', 'the person asking for approval'),
    doc: ('tờ trình xin phê duyệt (稟議書)', 'a request for approval (稟議書)'),
    stamp: true,
    sections: [
      (
        'Nội dung xin duyệt – bảng: Việc xin duyệt | Số tiền | Thời gian | Đối tác',
        'What is requested – table: Request | Amount | Period | Supplier',
      ),
      ('Lý do và mục đích', 'Reason and purpose'),
      (
        'So sánh phương án – bảng: Phương án | Chi phí | Ưu điểm | Nhược điểm',
        'Options compared – table: Option | Cost | Advantages | Disadvantages',
      ),
      (
        'Hiệu quả dự kiến – chỉ dùng số đã được nói',
        'Expected benefit – only figures that were said',
      ),
      (
        'Rủi ro và cách phòng – bảng: Rủi ro | Cách phòng',
        'Risks and prevention – table: Risk | Prevention',
      ),
      (
        'Thông tin còn thiếu trước khi trình duyệt',
        'What is still missing before it can be submitted',
      ),
    ],
  ),
  AiReport(
    'trip',
    AiGroup.common,
    role: ('người đi công tác', 'the person back from a business trip'),
    doc: ('báo cáo công tác (出張報告書)', 'a business trip report (出張報告書)'),
    stamp: true,
    sections: [
      (
        'Thông tin chuyến đi – bảng: Nơi đến | Thời gian | Người đi | Mục đích',
        'Trip details – table: Destination | Dates | Travellers | Purpose',
      ),
      ('Kết quả chính – 2–3 câu', 'Main results – 2-3 sentences'),
      (
        'Nơi đã làm việc – bảng: Đơn vị, người gặp | Nội dung | Kết quả',
        'Visits – table: Organisation, people met | Content | Result',
      ),
      ('Nhận xét và đề xuất', 'Observations and proposals'),
      _next,
    ],
  ),
  AiReport(
    'logic',
    AiGroup.common,
    role: ('chuyên gia phân tích lập luận', 'an analyst of arguments'),
    doc: ('bản phân tích logic cuộc họp', 'a logic review of the meeting'),
    rule: (
      'Mỗi nhận xét kèm mốc thời gian và một câu trích ngắn đúng nguyên văn.',
      'Back every remark with its time and a short exact quote.',
    ),
    sections: [
      (
        'Tóm tắt và điểm logic – điểm 0–10, giải thích 2–4 câu',
        'Summary and logic score – 0-10, explained in 2-4 sentences',
      ),
      (
        'Lập luận chính – bảng: Người nói | Ý kiến | Bằng chứng | Đánh giá (vững/yếu/không có căn cứ)',
        'Main arguments – table: Speaker | Claim | Evidence | Verdict (strong/weak/unsupported)',
      ),
      (
        'Mâu thuẫn và nguỵ biện – bảng: Mốc | Nội dung | Vì sao',
        'Contradictions and fallacies – table: Time | Content | Why',
      ),
      (
        'Thông tin thiếu và câu hỏi còn mở',
        'Missing information and open questions',
      ),
      ('Khuyến nghị – đánh số', 'Recommendations – numbered'),
    ],
  ),

  // Sales and business.
  AiReport(
    'visit',
    AiGroup.business,
    role: ('nhân viên kinh doanh', 'a sales representative'),
    doc: ('báo cáo gặp khách hàng (商談報告書)', 'a sales meeting report (商談報告書)'),
    sections: [
      (
        'Kết luận và khả năng chốt – cao/vừa/thấp, vì sao',
        'Outcome and chance of closing – high/medium/low, and why',
      ),
      (
        'Khách hàng – bảng: Công ty | Người gặp, chức vụ | Người quyết định | Ngân sách | Thời điểm cần',
        'Customer – table: Company | People met, roles | Decision maker | Budget | Needed by',
      ),
      (
        'Nhu cầu và vấn đề của khách – bảng: Nhu cầu | Khách nói gì | Mức quan trọng',
        'Needs and problems – table: Need | What the customer said | Importance',
      ),
      (
        'Câu hỏi, lo ngại và câu trả lời – bảng: Câu hỏi | Đã trả lời | Cần bổ sung',
        'Questions and concerns – table: Question | Answer given | To follow up',
      ),
      ('Đối thủ được nhắc tới', 'Competitors mentioned'),
      _next,
    ],
  ),
  AiReport(
    'proposal',
    AiGroup.business,
    role: ('chuyên viên tư vấn giải pháp', 'a solution consultant'),
    doc: (
      'bản đề xuất gửi khách hàng (提案書)',
      'a proposal for the customer (提案書)',
    ),
    rule: (
      'Đây là bản gửi khách: không đưa nhận xét nội bộ. Giá hoặc cam kết chưa được nói thì ghi "sẽ xác nhận".',
      'The customer will read this: no internal remarks. Write "to be confirmed" for prices or promises nobody made.',
    ),
    sections: [
      ('Hiểu về nhu cầu của quý khách', 'Our understanding of your needs'),
      (
        'Giải pháp đề xuất – bảng: Vấn đề | Giải pháp | Lợi ích',
        'Proposed solution – table: Problem | Solution | Benefit',
      ),
      (
        'Phạm vi và kế hoạch – bảng: Giai đoạn | Nội dung | Thời gian',
        'Scope and schedule – table: Phase | Content | Time',
      ),
      (
        'Chi phí – bảng: Hạng mục | Số tiền | Ghi chú',
        'Cost – table: Item | Amount | Note',
      ),
      ('Bước tiếp theo', 'Next steps'),
    ],
  ),
  AiReport(
    'negotiation',
    AiGroup.business,
    role: ('chuyên viên đàm phán hợp đồng', 'a contract negotiator'),
    doc: ('báo cáo đàm phán hợp đồng', 'a contract negotiation report'),
    rule: (
      'Lời hứa miệng, câu xã giao không được ghi thành thoả thuận.',
      'Never write a polite remark or a vague promise as an agreement.',
    ),
    stamp: true,
    sections: [
      ('Tình hình chung – 2–3 câu', 'Overall position – 2-3 sentences'),
      (
        'So sánh điều kiện – bảng: Điều khoản | Bên mình | Bên kia | Trạng thái (đã chốt/đang bàn/bất đồng)',
        'Terms compared – table: Term | Our side | Other side | Status (agreed/open/disputed)',
      ),
      (
        'Nhượng bộ của hai bên – bảng: Bên | Nhượng bộ | Đổi lại',
        'Concessions – table: Side | Concession | In return for',
      ),
      (
        'Rủi ro cần luật sư hoặc cấp trên xem',
        'Risks for a lawyer or manager to check',
      ),
      ('Phương án cho vòng sau', 'Plan for the next round'),
    ],
  ),
  AiReport(
    'complaint',
    AiGroup.business,
    role: ('phụ trách chăm sóc khách hàng', 'a customer care manager'),
    doc: ('báo cáo xử lý khiếu nại (クレーム報告書)', 'a complaint report (クレーム報告書)'),
    stamp: true,
    rule: (
      'Tách sự việc với suy đoán; không đổ lỗi cho cá nhân.',
      'Keep facts apart from guesses; do not blame individuals.',
    ),
    sections: [
      (
        'Thông tin – bảng: Khách hàng | Sản phẩm, dịch vụ | Ngày xảy ra | Mức nghiêm trọng',
        'Details – table: Customer | Product or service | Date | Severity',
      ),
      (
        'Diễn biến – bảng: Thời gian | Sự việc',
        'What happened – table: Time | Event',
      ),
      (
        'Nguyên nhân – đã xác nhận và đang nghi ngờ',
        'Cause – confirmed and suspected',
      ),
      (
        'Cách xử lý – bảng: Ngay lập tức | Lâu dài | Phụ trách | Hạn',
        'Actions – table: Immediate | Lasting | Owner | Due',
      ),
      ('Phản hồi cho khách', 'Reply to the customer'),
    ],
  ),
  AiReport(
    'marketing',
    AiGroup.business,
    role: ('trưởng nhóm marketing', 'a marketing lead'),
    doc: ('báo cáo họp marketing', 'a marketing meeting report'),
    sections: [
      ('Mục tiêu và kết luận – 2–3 câu', 'Goal and conclusion – 2-3 sentences'),
      (
        'Kết quả hiện tại – bảng: Chỉ số | Thực tế | Mục tiêu',
        'Current results – table: Metric | Actual | Target',
      ),
      (
        'Khách hàng mục tiêu và thông điệp – bảng: Nhóm khách | Nhu cầu | Thông điệp',
        'Audience and message – table: Audience | Need | Message',
      ),
      (
        'Kế hoạch – bảng: Kênh | Nội dung | Ngân sách | Phụ trách | Hạn',
        'Plan – table: Channel | Content | Budget | Owner | Due',
      ),
      ('Ý tưởng chưa chốt', 'Ideas not decided yet'),
    ],
  ),
  AiReport(
    'partnership',
    AiGroup.business,
    role: ('phụ trách đối ngoại', 'a partnership manager'),
    doc: ('báo cáo trao đổi hợp tác', 'a partnership meeting report'),
    stamp: true,
    sections: [
      (
        'Kết luận – mức sẵn sàng hợp tác',
        'Conclusion – how ready both sides are',
      ),
      (
        'Các bên – bảng: Đơn vị | Người dự, chức vụ | Mong muốn',
        'Parties – table: Organisation | People, roles | What they want',
      ),
      (
        'Nội dung hợp tác – bảng: Hạng mục | Bên A làm | Bên B làm | Trạng thái',
        'Cooperation – table: Item | Side A does | Side B does | Status',
      ),
      ('Điều kiện và chi phí', 'Conditions and costs'),
      ('Điểm khác biệt cần bàn thêm', 'Differences still to discuss'),
      _next,
    ],
  ),

  // Manufacturing and quality.
  AiReport(
    'production',
    AiGroup.factory,
    role: ('quản lý sản xuất', 'a production manager'),
    doc: ('báo cáo họp sản xuất (生産会議)', 'a production meeting report (生産会議)'),
    sections: [
      ('Tình hình chung – 2–3 câu', 'Overall status – 2-3 sentences'),
      (
        'Sản lượng – bảng: Sản phẩm, chuyền | Kế hoạch | Thực tế | Chênh lệch | Lý do',
        'Output – table: Product, line | Plan | Actual | Gap | Reason',
      ),
      (
        'Vấn đề theo QCDS – bảng: Chất lượng, chi phí, giao hàng, an toàn | Vấn đề | Đối sách',
        'Issues by QCDS – table: Quality, cost, delivery, safety | Issue | Countermeasure',
      ),
      (
        'Nguồn lực 4M – người, máy, vật tư, phương pháp',
        'Resources (4M) – man, machine, material, method',
      ),
      _next,
    ],
  ),
  AiReport(
    'cause',
    AiGroup.factory,
    role: ('kỹ sư chất lượng', 'a quality engineer'),
    doc: (
      'báo cáo nguyên nhân và khắc phục (なぜなぜ分析・是正処置)',
      'a root cause and corrective action report (なぜなぜ分析・是正処置)',
    ),
    stamp: true,
    rule: (
      'Chuỗi "vì sao" chỉ dùng điều đã được nói; bước suy đoán ghi rõ "giả thuyết".',
      'The chain of whys uses only what was said; mark a guessed step as "hypothesis".',
    ),
    sections: [
      (
        'Hiện tượng – bảng: Cái gì | Ở đâu | Khi nào | Số lượng | Ảnh hưởng',
        'Problem – table: What | Where | When | Quantity | Impact',
      ),
      ('Xử lý tạm thời', 'Containment'),
      (
        'Phân tích 5 lần vì sao – bảng: Vì sao 1 đến 5 | Trả lời | Bằng chứng',
        'Five whys – table: Why 1 to 5 | Answer | Evidence',
      ),
      (
        'Khắc phục và phòng tái diễn – bảng: Biện pháp | Phụ trách | Hạn | Cách kiểm tra',
        'Corrective and preventive actions – table: Action | Owner | Due | How it is checked',
      ),
      ('Áp dụng cho nơi khác (横展開)', 'Roll-out to other lines (横展開)'),
    ],
  ),
  AiReport(
    'a3',
    AiGroup.factory,
    role: (
      'người giải quyết vấn đề theo phương pháp Toyota',
      'a problem solver using the Toyota method',
    ),
    doc: ('báo cáo A3 giải quyết vấn đề', 'an A3 problem-solving report'),
    rule: (
      'Dồn đúng một trang ngang, hai cột: trái mục 1–4, phải mục 5–7.',
      'Fit one landscape page in two columns: sections 1-4 left, 5-7 right.',
    ),
    stamp: true,
    sections: [
      ('Bối cảnh', 'Background'),
      ('Hiện trạng – kèm số liệu', 'Current condition – with figures'),
      ('Mục tiêu', 'Goal'),
      ('Phân tích nguyên nhân', 'Root cause analysis'),
      (
        'Đối sách – bảng: Nguyên nhân | Đối sách',
        'Countermeasures – table: Cause | Countermeasure',
      ),
      (
        'Kế hoạch – bảng: Việc | Phụ trách | Hạn',
        'Plan – table: Task | Owner | Due',
      ),
      ('Kết quả và theo dõi', 'Results and follow-up'),
    ],
  ),
  AiReport(
    'kaizen',
    AiGroup.factory,
    role: ('trưởng nhóm cải tiến', 'an improvement team leader'),
    doc: ('phiếu đề xuất cải tiến Kaizen (改善提案書)', 'a Kaizen proposal (改善提案書)'),
    stamp: true,
    sections: [
      (
        'Tên cải tiến và hiệu quả mong đợi – 1–2 câu',
        'Improvement and expected effect – 1-2 sentences',
      ),
      (
        'Trước và sau – bảng: Hạng mục | Trước (改善前) | Sau (改善後)',
        'Before and after – table: Item | Before (改善前) | After (改善後)',
      ),
      (
        'Hiệu quả – bảng: Thời gian, chi phí, chất lượng, an toàn | Mức cải thiện',
        'Effect – table: Time, cost, quality, safety | Gain',
      ),
      ('Chi phí và điều kiện thực hiện', 'Cost and conditions'),
      _next,
    ],
  ),
  AiReport(
    'safety',
    AiGroup.factory,
    role: ('cán bộ an toàn lao động', 'a safety officer'),
    doc: (
      'biên bản họp an toàn (KY・危険予知)',
      'a safety meeting record (KY・危険予知)',
    ),
    stamp: true,
    sections: [
      ('Công việc và khu vực', 'Work and area'),
      (
        'Mối nguy – bảng: Mối nguy | Có thể xảy ra gì | Mức độ (cao/vừa/thấp) | Biện pháp | Phụ trách',
        'Hazards – table: Hazard | What could happen | Level (high/medium/low) | Measure | Owner',
      ),
      (
        'Sự cố, suýt xảy ra (ヒヤリハット) – đã nêu trong họp',
        'Accidents and near misses (ヒヤリハット) – raised in the meeting',
      ),
      (
        'Khẩu hiệu hành động hôm nay – 1 câu',
        "Today's action target – 1 sentence",
      ),
      (
        'Xác nhận người dự – bảng: Họ tên | Ký',
        'Attendance – table: Name | Signature',
      ),
    ],
  ),

  // Construction, engineering, IT.
  AiReport(
    'site',
    AiGroup.build,
    role: ('chỉ huy công trường', 'a site manager'),
    doc: (
      'biên bản họp công trường (工事打合せ簿)',
      'a site meeting record (工事打合せ簿)',
    ),
    stamp: true,
    sections: [
      (
        'Công trình – bảng: Tên | Hạng mục | Các bên dự',
        'Project – table: Name | Work package | Parties present',
      ),
      (
        'Tiến độ – bảng: Hạng mục | Kế hoạch | Thực tế | Lý do chậm',
        'Progress – table: Item | Plan | Actual | Reason for delay',
      ),
      (
        'Yêu cầu và trả lời – bảng: Bên yêu cầu | Nội dung | Trả lời | Hạn',
        'Requests and answers – table: From | Content | Answer | Due',
      ),
      ('Thay đổi thiết kế, phát sinh chi phí', 'Design changes and extra cost'),
      ('An toàn và chất lượng', 'Safety and quality'),
      _next,
    ],
  ),
  AiReport(
    'progress',
    AiGroup.build,
    role: ('quản lý dự án', 'a project manager'),
    doc: ('báo cáo tiến độ dự án (進捗報告書)', 'a project status report (進捗報告書)'),
    sections: [
      (
        'Đánh giá chung – 🟢 đúng hạn, 🟡 cần chú ý, 🔴 chậm; vì sao',
        'Overall status – 🟢 on track, 🟡 watch, 🔴 late; and why',
      ),
      (
        'Tiến độ – bảng: Hạng mục | Kế hoạch | Thực tế | Đánh giá',
        'Progress – table: Item | Plan | Actual | Status',
      ),
      (
        'Vấn đề (課題) – bảng: Vấn đề | Ảnh hưởng | Đối sách | Phụ trách | Hạn',
        'Issues (課題) – table: Issue | Impact | Action | Owner | Due',
      ),
      (
        'Rủi ro – bảng: Rủi ro | Khả năng | Cách phòng',
        'Risks – table: Risk | Likelihood | Prevention',
      ),
      (
        'Mốc sắp tới và điều cần quyết định',
        'Coming milestones and decisions needed',
      ),
    ],
  ),
  AiReport(
    'requirements',
    AiGroup.build,
    role: ('kỹ sư phân tích yêu cầu', 'a requirements engineer'),
    doc: (
      'tài liệu yêu cầu hệ thống (要件定義書)',
      'a requirements document (要件定義書)',
    ),
    stamp: true,
    sections: [
      (
        'Mục đích và phạm vi – trong và ngoài phạm vi',
        'Purpose and scope – in and out of scope',
      ),
      ('Người dùng và quy trình hiện tại', 'Users and current process'),
      (
        'Yêu cầu chức năng – bảng: Mã | Yêu cầu | Ai cần | Ưu tiên (bắt buộc/nên có/có thể)',
        'Functional requirements – table: ID | Requirement | Who needs it | Priority (must/should/could)',
      ),
      (
        'Yêu cầu khác – tốc độ, bảo mật, vận hành',
        'Other requirements – speed, security, operation',
      ),
      ('Ràng buộc và giả định', 'Constraints and assumptions'),
      (
        'Câu hỏi cần khách xác nhận – bảng: Câu hỏi | Vì sao cần | Hạn',
        'Questions for the customer – table: Question | Why it matters | Due',
      ),
    ],
  ),
  AiReport(
    'incident',
    AiGroup.build,
    role: ('kỹ sư vận hành hệ thống', 'an operations engineer'),
    doc: ('báo cáo sự cố hệ thống (障害報告書)', 'a system incident report (障害報告書)'),
    stamp: true,
    sections: [
      (
        'Tóm tắt – bảng: Bắt đầu | Khôi phục | Phạm vi ảnh hưởng | Mức độ',
        'Summary – table: Start | Recovered | Scope of impact | Severity',
      ),
      (
        'Diễn biến – bảng: Giờ | Sự việc | Người xử lý',
        'Timeline – table: Time | Event | Handled by',
      ),
      (
        'Nguyên nhân trực tiếp và nguyên nhân gốc',
        'Direct cause and root cause',
      ),
      (
        'Biện pháp – bảng: Tạm thời | Lâu dài | Phụ trách | Hạn',
        'Measures – table: Temporary | Permanent | Owner | Due',
      ),
      ('Thông báo cho khách và người dùng', 'Notice to customers and users'),
    ],
  ),

  // People and learning.
  AiReport(
    'interview',
    AiGroup.people,
    role: ('chuyên viên tuyển dụng', 'a recruiter'),
    doc: (
      'phiếu đánh giá phỏng vấn (面接評価シート)',
      'an interview evaluation sheet (面接評価シート)',
    ),
    stamp: true,
    rule: (
      'Chỉ đánh giá theo yêu cầu công việc; không dùng tuổi, giới tính, hôn nhân, quê quán, tôn giáo, sức khoẻ. Kết quả là gợi ý, người phỏng vấn quyết định.',
      'Judge only against the job; never use age, sex, marital status, origin, religion or health. The result is a suggestion: the interviewer decides.',
    ),
    sections: [
      (
        'Ứng viên – bảng: Họ tên | Vị trí | Kinh nghiệm | Có thể bắt đầu',
        'Candidate – table: Name | Position | Experience | Available from',
      ),
      (
        'Đánh giá – bảng: Tiêu chí | Điểm 1–5 | Câu trả lời làm căn cứ',
        'Evaluation – table: Criterion | Score 1-5 | Answer it is based on',
      ),
      ('Điểm mạnh và điểm cần hỏi thêm', 'Strengths and points to ask about'),
      (
        'Mong muốn của ứng viên – lương, điều kiện',
        "Candidate's wishes – pay, conditions",
      ),
      ('Gợi ý kết quả và bước tiếp theo', 'Suggested result and next step'),
    ],
  ),
  AiReport(
    'one_on_one',
    AiGroup.people,
    role: ('quản lý trực tiếp', 'a line manager'),
    doc: ('ghi chép họp 1-1 (1on1面談記録)', 'a one-on-one record (1on1面談記録)'),
    rule: (
      'Giọng tôn trọng, ghi điều đã nói, không suy đoán tâm lý.',
      'Respectful tone; write what was said, do not guess at feelings.',
    ),
    sections: [
      ('Điểm chính – 2–3 câu', 'Main points – 2-3 sentences'),
      ('Việc làm tốt', 'What went well'),
      (
        'Khó khăn và hỗ trợ cần có – bảng: Khó khăn | Hỗ trợ | Ai làm',
        'Difficulties and support – table: Difficulty | Support | Who',
      ),
      (
        'Mục tiêu và phát triển – bảng: Mục tiêu | Bước đầu tiên | Hạn',
        'Goals and growth – table: Goal | First step | Due',
      ),
      ('Hẹn cho lần sau', 'For next time'),
    ],
  ),
  AiReport(
    'training',
    AiGroup.people,
    role: ('phụ trách đào tạo', 'a training manager'),
    doc: ('báo cáo đào tạo (研修報告書)', 'a training report (研修報告書)'),
    stamp: true,
    sections: [
      (
        'Thông tin khoá học – bảng: Tên | Giảng viên | Người học | Mục tiêu',
        'Course – table: Name | Trainer | Participants | Goal',
      ),
      (
        'Nội dung chính – bảng: Phần | Điểm cần nhớ',
        'Content – table: Part | Key points',
      ),
      (
        'Hỏi và đáp – bảng: Câu hỏi | Trả lời',
        'Questions and answers – table: Question | Answer',
      ),
      (
        'Điều học được và cách áp dụng vào công việc',
        'What was learned and how to use it at work',
      ),
      ('Đề xuất cho khoá sau', 'Suggestions for the next course'),
    ],
  ),
  AiReport(
    'lecture',
    AiGroup.people,
    role: ('trợ giảng', 'a teaching assistant'),
    doc: ('bản ghi chép bài giảng để ôn tập', 'study notes of the lecture'),
    rule: (
      'Giữ đúng lời giảng; phần bạn giải thích thêm ghi rõ "bổ sung".',
      'Stay with what was taught; mark anything you add as "added".',
    ),
    sections: [
      ('Bài học trong 3 câu', 'The lesson in 3 sentences'),
      (
        'Khái niệm – bảng: Thuật ngữ | Giải thích | Ví dụ trong bài',
        'Concepts – table: Term | Meaning | Example given',
      ),
      ('Dàn ý bài giảng – kèm mốc thời gian', 'Outline – with timestamps'),
      ('Bài tập và hạn nộp', 'Homework and due dates'),
      (
        'Câu hỏi tự kiểm tra – 5 câu kèm đáp án',
        'Self-test – 5 questions with answers',
      ),
    ],
  ),

  // Other professions.
  AiReport(
    'health',
    AiGroup.expert,
    role: ('thư ký y khoa', 'a medical secretary'),
    doc: (
      'bản ghi buổi khám, tư vấn theo SOAP',
      'a consultation note in SOAP form',
    ),
    rule: (
      'Không tự chẩn đoán, không thêm thuốc hay liều. Tên thuốc, liều nghe không chắc thì đánh dấu ⚠. Ghi cuối trang: "Bản nháp, cần người khám xác nhận".',
      'Never diagnose or add drugs or doses. Mark an uncertain drug name or dose with ⚠. End with: "Draft, to be confirmed by the clinician".',
    ),
    sections: [
      ('S – Lời kể của người bệnh', 'S – What the patient said'),
      (
        'O – Kết quả khám, đo – bảng: Hạng mục | Kết quả',
        'O – Findings and measurements – table: Item | Result',
      ),
      ('A – Nhận định của người khám', "A – Clinician's assessment"),
      (
        'P – Kế hoạch – bảng: Thuốc, việc cần làm | Cách dùng | Tái khám',
        'P – Plan – table: Medicine or action | How | Follow-up',
      ),
      ('Dặn dò và câu hỏi còn lại', 'Advice given and open questions'),
    ],
  ),
  AiReport(
    'legal',
    AiGroup.expert,
    role: ('trợ lý luật sư', 'a legal assistant'),
    doc: (
      'bản tóm tắt buổi tư vấn pháp lý',
      'a summary of a legal consultation',
    ),
    rule: (
      'Chỉ ghi điều đã nói; không tự thêm điều luật. Điều luật được nhắc tới ghi "cần kiểm tra lại".',
      'Write only what was said; never add a law yourself. Mark every law mentioned as "to be checked".',
    ),
    stamp: true,
    sections: [
      ('Vấn đề cần tư vấn – 2–3 câu', 'Question for advice – 2-3 sentences'),
      (
        'Sự việc theo thời gian – bảng: Ngày | Sự việc | Chứng cứ',
        'Facts in order – table: Date | Fact | Evidence',
      ),
      (
        'Ý kiến đã tư vấn – bảng: Vấn đề | Ý kiến | Mức chắc chắn',
        'Advice given – table: Issue | Advice | Certainty',
      ),
      ('Giấy tờ cần bổ sung', 'Documents still needed'),
      (
        'Thời hạn quan trọng và việc tiếp theo – bảng: Việc | Phụ trách | Hạn',
        'Deadlines and next steps – table: Task | Owner | Due',
      ),
    ],
  ),
  AiReport(
    'finance',
    AiGroup.expert,
    role: ('chuyên viên tài chính', 'a finance analyst'),
    doc: ('báo cáo họp tài chính, ngân sách', 'a finance and budget report'),
    stamp: true,
    rule: (
      'Mọi con số giữ đúng lời nói, kèm đơn vị và kỳ. Số tự tính ghi rõ "tính từ"; số không khớp nhau thì nêu ra.',
      'Keep every figure as said, with unit and period. Mark what you calculate as "calculated from"; point out figures that do not match.',
    ),
    sections: [
      ('Kết luận – 2–3 câu', 'Conclusion – 2-3 sentences'),
      (
        'Số liệu chính – bảng: Khoản mục | Kế hoạch | Thực tế | Chênh lệch',
        'Key figures – table: Item | Budget | Actual | Difference',
      ),
      ('Lý do chênh lệch', 'Reasons for the differences'),
      (
        'Khoản cần duyệt – bảng: Khoản | Số tiền | Lý do | Thời điểm',
        'Spending to approve – table: Item | Amount | Reason | When',
      ),
      ('Rủi ro dòng tiền', 'Cash flow risks'),
      _next,
    ],
  ),
  AiReport(
    'realestate',
    AiGroup.expert,
    role: ('chuyên viên tư vấn bất động sản', 'a property consultant'),
    doc: (
      'báo cáo tư vấn và xem bất động sản',
      'a property viewing and advice report',
    ),
    sections: [
      (
        'Nhu cầu của khách – bảng: Khu vực | Loại | Diện tích | Ngân sách | Thời điểm',
        'Client needs – table: Area | Type | Size | Budget | When',
      ),
      (
        'Bất động sản đã xem – bảng: Địa chỉ | Giá | Ưu điểm | Nhược điểm | Phản ứng của khách',
        "Properties seen – table: Address | Price | Advantages | Disadvantages | Client's reaction",
      ),
      (
        'Pháp lý và tài chính cần kiểm tra',
        'Legal and financial points to check',
      ),
      ('Mức quan tâm và lý do', 'Level of interest and why'),
      _next,
    ],
  ),
  AiReport(
    'event',
    AiGroup.expert,
    role: ('ban thư ký hội thảo', 'the event secretariat'),
    doc: ('báo cáo hội thảo, sự kiện', 'a seminar or event report'),
    sections: [
      ('Tóm tắt – 3–5 câu', 'Summary – 3-5 sentences'),
      (
        'Phần trình bày – bảng: Diễn giả | Chủ đề | Thông điệp chính',
        'Talks – table: Speaker | Topic | Main message',
      ),
      (
        'Câu trích đáng nhớ – đúng nguyên văn, kèm mốc thời gian',
        'Quotes – exact words, with timestamps',
      ),
      (
        'Hỏi và đáp – bảng: Câu hỏi | Trả lời',
        'Questions and answers – table: Question | Answer',
      ),
      ('Kết luận và việc tiếp theo', 'Conclusions and next steps'),
    ],
  ),
];

/// The report with [id]; null when there is none (any more).
AiReport? aiReportOf(String id, {String customTemplate = ''}) {
  if (id == customReportId) {
    final own = customTemplate.trim();
    return own.isEmpty
        ? null
        : AiReport(
            customReportId,
            AiGroup.common,
            role: const ('thư ký cuộc họp', 'the meeting secretary'),
            doc: const (
              'báo cáo theo mẫu của tôi',
              'a report following my template',
            ),
            sections: [(own, own)],
          );
  }
  for (final r in aiReports) {
    if (r.id == id) return r;
  }
  return null;
}

/// The instructions for [r]. Kept short: the user sees them in the chat box
/// and may edit them. In the app's language ([uiLang]), the report itself in
/// [outputLang]. [mark] asks for the
/// MeetNote mark, which the AI app may still leave out.
String aiPrompt(
  AiReport r,
  String outputLang, {
  String uiLang = 'vi',
  bool mark = false,
}) {
  final texts = promptTexts[uiLang];
  if (texts != null) return _promptIn(texts, r, outputLang, uiLang, mark);
  final vi = uiLang == 'vi';
  final sections = r.id == customReportId
      ? _pick(r.sections.single, uiLang)
      : [
          for (final (i, s) in r.sections.indexed)
            '${i + 1}. ${_pick(s, uiLang)}.',
        ].join('\n');
  final rule = r.rule == null ? '' : '\n- ${_pick(r.rule!, uiLang)}';
  final a3 = r.id == 'a3';
  if (vi) {
    return '''
Bạn là ${r.role.$1}. Từ bản chép lời cuộc họp kèm theo, lập ${r.doc.$1}. Ngôn ngữ báo cáo: ${aiReportLang(outputLang, uiLang)}.

NỘI DUNG (đúng thứ tự, bỏ mục không có nội dung)
$sections

QUY TẮC
- Chỉ dùng thông tin trong bản chép; thiếu thì ghi "chưa rõ". Bản chép do máy nhận diện nên có thể sai chữ: chỗ nghi ngờ đánh dấu ⚠ kèm mốc thời gian.
- Tách rõ điều đã chốt, điều đang bàn và đề xuất của bạn.
- Câu ngắn; giữ đúng số liệu, tên riêng, ngày tháng.$rule

TRÌNH BÀY (kiểu báo cáo Nhật Bản)
- Xuất file PDF (không được thì Word), ${a3 ? 'A3 ngang, 1 trang' : r.page?.$1 ?? 'A4 dọc, 1–2 trang'}, lề 2 cm, có số trang.
- Đầu trang: tên báo cáo ở giữa, 16pt đậm; ngày lập ở góc phải; dưới là khung thông tin 2 cột (nhãn nền xám | nội dung): cuộc họp, ngày giờ, thành phần, thời lượng.${r.stamp ? '\n- Góc phải trên có ô ký 3 cột để trống: Người lập (作成) | Kiểm tra (確認) | Phê duyệt (承認).' : ''}
- Mục đánh số, đề mục 12pt đậm có nền xám nhạt; nội dung 10,5pt; một phông chữ.
- Bảng kẻ viền mảnh, rộng hết khổ, dòng đầu nền xám; không cắt dòng của bảng khi sang trang.${mark ? '\n${_markLine(uiLang)}' : ''}
- Không tạo được file thì trình bày ngay trong khung chat theo bố cục trên.''';
  }
  return '''
You are ${r.role.$2}. From the attached meeting transcript, write ${r.doc.$2}. Report language: ${aiReportLang(outputLang, uiLang)}.

CONTENT (in this order, headings in the report language, skip empty sections)
$sections

RULES
- Use only what is in the transcript; write "unclear" when something is missing. It comes from speech recognition and may contain wrong words: mark doubtful points with ⚠ and the time.
- Keep apart what was decided, what is still being discussed and what you recommend.
- Short sentences; keep figures, names and dates exact.$rule

LAYOUT (Japanese business report)
- Make a PDF file (Word if you cannot): ${a3 ? 'A3 landscape, 1 page' : r.page?.$2 ?? 'A4 portrait, 1-2 pages'}, 2 cm margins, page numbers.
- Top: report title centred, 16pt bold; date at the right; below it a two-column box (grey label | content): meeting, date and time, participants, duration.${r.stamp ? '\n- Top right: three empty signature boxes: Prepared (作成) | Checked (確認) | Approved (承認).' : ''}
- Numbered sections, 12pt bold headings on light grey; text 10.5pt; one font.
- Tables with thin borders over the full width, grey header row; never split a row across pages.${mark ? '\n${_markLine(uiLang)}' : ''}
- If you cannot make a file, answer in the chat with the same layout.''';
}

/// [aiPrompt] in a language of ai_prompt_texts.dart.
String _promptIn(
  PromptTexts texts,
  AiReport r,
  String outputLang,
  String uiLang,
  bool mark,
) {
  final own = r.id == customReportId;
  final text = own
      ? PromptText(texts.ownRole, texts.ownDoc, [r.sections.single.$1])
      : texts.reports[r.id]!;
  final parts = {
    'role': text.role,
    'doc': text.doc,
    'langLine': _langLine(aiReportLang(outputLang, uiLang), uiLang),
    'sections': own
        ? text.sections.single
        : [for (final (i, s) in text.sections.indexed) '${i + 1}. $s']
              .join('\n'),
    'rule': text.rule == null ? '' : '\n- ${text.rule}',
    'page': r.id == 'a3' ? texts.pageA3 : text.page ?? texts.pageA4,
    'stamp': r.stamp ? '\n${texts.stamp}' : '',
    'mark': mark ? '\n${_markLine(uiLang)}' : '',
  };
  // In one pass: the user's own template may hold braces too.
  return texts.frame.replaceAllMapped(
    RegExp(r'\{(\w+)\}'),
    (m) => parts[m[1]] ?? m[0]!,
  );
}

/// The sentence that names the report language.
String _langLine(String lang, String uiLang) => switch (uiLang) {
  'vi' => 'Ngôn ngữ báo cáo: $lang.',
  'ja' || 'zh' => '${promptTexts[uiLang]!.langLabel}$lang。',
  _ => '${promptTexts[uiLang]?.langLabel ?? 'Report language: '}$lang.',
};

/// The line that asks for the MeetNote mark.
String _markLine(String uiLang) => promptTexts[uiLang] != null
    ? promptTexts[uiLang]!.mark
          .replaceAll('{site}', Brand.site)
          .replaceAll('{url}', Brand.siteUrl)
          .replaceAll('MeetNote', Brand.name)
    : uiLang == 'vi'
    ? '- Cuối mỗi trang, bên trái: dòng "${Brand.name} · ${Brand.site}" 9pt xám, gắn link ${Brand.siteUrl}; số trang bên phải. Watermark: chữ "${Brand.name}" xám rất nhạt, chéo giữa trang, sau nội dung.'
    : '- Foot of every page, left: "${Brand.name} · ${Brand.site}" in 9pt grey, linked to ${Brand.siteUrl}; page number at the right. Watermark: the word "${Brand.name}" in very pale grey, diagonal, behind the content.';

/// The report language as the instructions name it.
String aiReportLang(String outputLang, String uiLang) {
  if (uiLang == 'vi') return _reportLangVi(outputLang);
  if (promptTexts[uiLang] case final texts?) {
    String name(String code) => languageOf(code)?.native ?? code;
    return switch (reportLangs(outputLang)) {
      [final a, final b] =>
        texts.pair.replaceFirst('{a}', name(a)).replaceFirst('{b}', name(b)),
      [final a] => name(a),
      _ => texts.meetingLang,
    };
  }
  final pair = writtenPair(outputLang);
  return pair != null
      ? '${pair.$1}, with each paragraph followed by the same text in ${pair.$2}'
      : writtenName(outputLang);
}

const _langSlot = '{lang}', _markSlot = '{mark}';

/// What to keep of instructions the user edited ([text], shown for
/// [outputLang]): the report language and the MeetNote mark become slots,
/// so the same text still follows each meeting and the Settings. A
/// language the user wrote themselves stays as written.
String packPrompt(String text, String outputLang, {String uiLang = 'vi'}) {
  return text
      .trim()
      .replaceFirst(
        _langLine(aiReportLang(outputLang, uiLang), uiLang),
        _langLine(_langSlot, uiLang),
      )
      .replaceFirst(_markLine(uiLang), _markSlot);
}

/// The other way: kept instructions made ready for a meeting. The mark is
/// for the Settings to decide, so it comes back at the end when its line
/// is gone from the text.
String unpackPrompt(
  String kept,
  String outputLang, {
  String uiLang = 'vi',
  bool mark = false,
}) {
  final text = kept.replaceFirst(_langSlot, aiReportLang(outputLang, uiLang));
  if (!mark) {
    return text.replaceFirst('\n$_markSlot', '').replaceFirst(_markSlot, '');
  }
  return text.contains(_markSlot)
      ? text.replaceFirst(_markSlot, _markLine(uiLang))
      : '$text\n${_markLine(uiLang)}';
}

/// The report language as a Vietnamese reader names it.
String _reportLangVi(String code) => switch (code) {
  'both' => 'tiếng Việt, mỗi đoạn kèm bản tiếng Nhật ngay dưới',
  'meeting' => 'ngôn ngữ chính của cuộc họp',
  'vi' => 'tiếng Việt',
  _ when isMixLang(code) =>
    '${languageOf(reportLangs(code)[0])!.native}, mỗi đoạn kèm bản '
        '${languageOf(reportLangs(code)[1])!.native} ngay dưới',
  _ => languageOf(code)?.native ?? 'tiếng Việt',
};

/// [id] first, then the ones used before it, without repeats.
String rememberReport(String recent, String id, {int max = 4}) =>
    {id, ...recent.split(',').where((x) => x.isNotEmpty)}.take(max).join(',');
