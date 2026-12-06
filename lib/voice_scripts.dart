/// Short passages a person reads aloud when recording a voice sample.
///
/// Each takes about 15–20 seconds at a natural pace. They mix numbers,
/// names, questions and long vowels so the sample covers more of the
/// speaker's voice than a single greeting does. The language is chosen in
/// the recording dialog, separately from the interface language, because
/// people often read in the language they speak in meetings.
const Map<String, List<String>> voiceScripts = {
  'vi': [
    'Xin chào, tôi tên là … Hôm nay chúng ta sẽ trao đổi về tiến độ dự án, '
        'ngân sách và kế hoạch tháng tới. Tôi sẽ trình bày ngắn gọn, '
        'sau đó mọi người cùng góp ý.',
    'Theo báo cáo quý ba, doanh thu tăng khoảng mười hai phần trăm, '
        'nhưng chi phí vận chuyển cũng tăng. Chúng ta cần tìm cách tiết kiệm '
        'mà vẫn giữ được chất lượng dịch vụ cho khách hàng.',
    'Anh chị có câu hỏi gì không ạ? Nếu chưa rõ chỗ nào, cứ hỏi thẳng. '
        'Tôi muốn chốt lại ba việc chính: ai phụ trách, làm đến khi nào, '
        'và cần hỗ trợ gì từ phía công ty.',
    'Sáng thứ hai tuần sau, lúc chín giờ, đội kỹ thuật sẽ họp với đối tác '
        'Nhật Bản ở Hà Nội. Nhờ mọi người chuẩn bị tài liệu, số liệu '
        'và gửi trước cho tôi trước chiều thứ sáu.',
  ],
  'ja': [
    'こんにちは、…と申します。本日はプロジェクトの進捗、予算、来月の計画について'
        '話し合います。まず私から簡単に説明し、その後皆さんのご意見をお聞きします。',
    '第三四半期の報告によると、売上は約十二パーセント増えましたが、'
        '輸送費も上がっています。サービスの品質を保ちながら、'
        'コストを下げる方法を考える必要があります。',
    '何かご質問はありますか。分かりにくいところがあれば、遠慮なく聞いてください。'
        '最後に、担当者、締め切り、必要なサポートの三点を確認したいと思います。',
    '来週の月曜日、朝九時から、技術チームがハノイでベトナムのパートナーと'
        '打ち合わせをします。資料とデータは金曜日の午後までに送ってください。',
  ],
  'en': [
    "Hello, my name is … Today we will discuss the project's progress, the "
        "budget and next month's plan. I will give a short overview, and then "
        'everyone can share their thoughts.',
    'According to the third quarter report, revenue grew by about twelve '
        'percent, but shipping costs went up too. We need to find ways to save '
        'money while keeping the quality of our service.',
    'Does anyone have any questions? If something is unclear, please just '
        'ask. Finally, I would like to confirm three things: who is in charge, '
        'the deadline, and what support we need.',
  ],
};

/// The passage language that best fits the current settings.
String defaultScriptLang(String meetingLang, String uiLang) {
  if (voiceScripts.containsKey(meetingLang)) return meetingLang;
  if (voiceScripts.containsKey(uiLang)) return uiLang;
  return 'vi';
}
