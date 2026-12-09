import 'l10n_de.dart';
import 'l10n_en.dart';
import 'l10n_es.dart';
import 'l10n_ko.dart';
import 'l10n_pt.dart';
import 'l10n_zh.dart';
import 'settings.dart';

/// Interface strings. Vietnamese and Japanese live here; every other
/// language has its own file (l10n_en.dart, l10n_ko.dart, ...). A key
/// missing in another language falls back to English, then Vietnamese.
String t(String key) {
  final lang = Settings.instance.effectiveUiLang;
  if (lang == 'vi' || lang == 'ja') {
    return (_strings[key]?[lang == 'ja' ? 1 : 0]) ?? key;
  }
  return otherStrings[lang]?[key] ?? enStrings[key] ?? _strings[key]?[0] ?? key;
}

/// Interface strings for languages other than Vietnamese and Japanese.
const Map<String, Map<String, String>> otherStrings = {
  'en': enStrings,
  'ko': koStrings,
  'zh': zhStrings,
  'de': deStrings,
  'es': esStrings,
  'pt': ptStrings,
};

/// Every key that has a Vietnamese/Japanese string (used by tests).
Iterable<String> get l10nKeys => _strings.keys;

const Map<String, List<String>> _strings = {
  'app_title': ['Ghi chú cuộc họp', '会議ノート'],
  'meetings': ['Cuộc họp', '会議'],
  'no_meetings': [
    'Chưa có cuộc họp nào.\nBấm nút ghi âm để bắt đầu.',
    'まだ会議がありません。\n録音ボタンで開始します。',
  ],
  'record': ['Ghi âm', '録音'],
  'import_audio': ['Nhập file ghi âm', '音声ファイルを読み込む'],
  'settings': ['Cài đặt', '設定'],
  'recording': ['Đang ghi âm', '録音中'],
  'paused': ['Tạm dừng', '一時停止中'],
  'pause': ['Tạm dừng', '一時停止'],
  'resume': ['Tiếp tục', '再開'],
  'stop_and_process': ['Dừng & tổng hợp', '停止して要約'],
  'discard': ['Huỷ bản ghi', '録音を破棄'],
  'discard_confirm': ['Huỷ bản ghi này?', 'この録音を破棄しますか？'],
  'notif_text': [
    'Đang ghi âm cuộc họp. Chạm để mở app.',
    '会議を録音しています。タップして開く。',
  ],
  'processing_notif': ['Đang xử lý cuộc họp', '会議を処理しています'],
  'processing_notif_text': [
    'Đang chép lời và tổng hợp. Có thể tắt màn hình.',
    '文字起こしと要約中です。画面を消しても大丈夫です。',
  ],
  'mic_denied': ['Cần quyền micro để ghi âm.', '録音にはマイクの許可が必要です。'],
  'mic_denied_settings': [
    'MeetNote chưa được phép dùng micro. Nếu trước đó bạn đã bấm "Không cho phép", Android sẽ không hỏi lại: hãy mở Cài đặt → Quyền → Micro → Cho phép, rồi bấm Thử lại.',
    'マイクの使用が許可されていません。以前「許可しない」を選んだ場合は再確認されません。設定 → 権限 → マイク → 許可 にしてから「再試行」を押してください。',
  ],
  'open_app_settings': ['Mở Cài đặt', '設定を開く'],
  'mic_lost_title': ['Micro không thu được tiếng', 'マイクの音声が届いていません'],
  'mic_lost_call': [
    'Đang có cuộc gọi nên Android tạm lấy micro. Đoạn này không được ghi; app sẽ ghi tiếp khi cuộc gọi kết thúc.',
    '通話中のためAndroidがマイクを使用しています。この間は録音されず、通話が終わると再開します。',
  ],
  'mic_lost_silenced': [
    'Một app khác đang dùng micro nên MeetNote không thu được tiếng. Hãy đóng app đó.',
    '他のアプリがマイクを使用しているため録音できていません。そのアプリを閉じてください。',
  ],
  'mic_lost_no_signal': [
    'Micro không gửi âm thanh. Kiểm tra công tắc "Truy cập micro" trong bảng nhanh, hoặc app khác đang dùng micro.',
    'マイクから音が届きません。クイックパネルの「マイクへのアクセス」や他のアプリの使用を確認してください。',
  ],
  'quiet_mic_only_win': [
    'Không nghe thấy tiếng. Đang chỉ ghi micro, nên giọng người khác trong cuộc họp online (phát ra loa hoặc tai nghe) không được ghi. Bấm "Ghi lại với Cả hai" để ghi cả âm thanh máy.',
    '音が聞こえません。マイクのみ録音中のため、オンライン会議の相手の声（スピーカーやヘッドホンの音）は録音されません。「両方で録り直す」を押してPCの音も録音してください。',
  ],
  'quiet_mic': [
    'Micro gần như không thu được tiếng. Kiểm tra micro mặc định trong Cài đặt âm thanh của Windows.',
    'マイクの音がほとんど入っていません。Windowsのサウンド設定で既定のマイクを確認してください。',
  ],
  'quiet_both': [
    'Không nghe thấy tiếng từ micro lẫn âm thanh máy. Kiểm tra cuộc họp đang phát ra loa hoặc tai nghe mặc định của Windows (biểu tượng loa trên thanh tác vụ), và micro mặc định.',
    'マイクからもPCの音からも何も聞こえません。会議の音がWindowsの既定のスピーカー／ヘッドホンから出ているか（タスクバーのスピーカーアイコン）と、既定のマイクを確認してください。',
  ],
  'quiet_system_win': [
    'Không thu được âm thanh máy. Kiểm tra cuộc họp đang phát ra loa hoặc tai nghe mặc định của Windows (biểu tượng loa trên thanh tác vụ).',
    'PCの音が録音できていません。会議の音がWindowsの既定のスピーカー／ヘッドホンから出ているか確認してください（タスクバーのスピーカーアイコン）。',
  ],
  'quiet_system_android': [
    'Không thu được âm thanh máy. Android không cho ghi tiếng cuộc gọi Zoom, Teams, Meet; với cuộc gọi hãy bật loa ngoài và dùng "Cả hai" hoặc "Chỉ micro".',
    '端末の音が録音できていません。AndroidではZoom・Teams・Meetの通話音声は録音できません。通話はスピーカーにして「両方」か「マイクのみ」を使ってください。',
  ],
  'quiet_restart': ['Ghi lại với Cả hai', '両方で録り直す'],
  'quiet_restart_confirm': [
    'Bản ghi hiện tại sẽ bị xoá và ghi lại từ đầu với micro + âm thanh máy. Tiếp tục?',
    '現在の録音を削除し、マイク＋PCの音で最初から録り直します。よろしいですか？',
  ],
  'mic_gaps_title': ['Đoạn không ghi được tiếng:', '録音できなかった区間：'],
  'gap_call': ['cuộc gọi', '通話'],
  'gap_silenced': ['app khác dùng micro', '他アプリが使用'],
  'gap_no_signal': ['mất tín hiệu micro', 'マイク信号なし'],
  'keep_screen': ['Có thể tắt màn hình, app vẫn ghi âm.', '画面を消しても録音は続きます。'],
  'status_recorded': ['Chưa xử lý', '未処理'],
  'status_transcribing': ['Đang nhận diện giọng nói', '文字起こし中'],
  'status_analyzing': ['Đang tổng hợp', '分析中'],
  'status_done': ['Hoàn tất', '完了'],
  'status_error': ['Lỗi', 'エラー'],
  'step_upload': ['Đang tải âm thanh lên…', '音声をアップロード中…'],
  'step_transcribe': ['Đang nhận diện giọng nói…', '文字起こし中…'],
  'step_terms': ['Đang rà thuật ngữ và tên riêng…', '用語・固有名詞を確認中…'],
  'step_analyze': ['Đang phân tích logic & tổng hợp…', '論理分析と要約中…'],
  'tab_summary': ['Tóm tắt', '要約'],
  'tab_logic': ['Logic', '論理'],
  'tab_timeline': ['Timeline', 'タイムライン'],
  'tab_transcript': ['Bản ghi', '文字起こし'],
  'summary': ['Tóm tắt', '要約'],
  'key_points': ['Ý chính', '要点'],
  'decisions': ['Quyết định', '決定事項'],
  'action_items': ['Việc cần làm', 'アクションアイテム'],
  'owner': ['Phụ trách', '担当'],
  'due': ['Hạn', '期限'],
  'logic_score': ['Điểm logic', '論理スコア'],
  'arguments': ['Luận điểm', '主張'],
  'evidence': ['Căn cứ', '根拠'],
  'verdict_strong': ['Vững', '強い'],
  'verdict_weak': ['Yếu', '弱い'],
  'verdict_unsupported': ['Thiếu căn cứ', '根拠なし'],
  'contradictions': ['Mâu thuẫn', '矛盾'],
  'fallacies': ['Lỗi lập luận', '論理的誤謬'],
  'gaps': ['Thiếu sót & rủi ro', '欠落・リスク'],
  'open_questions': ['Câu hỏi còn bỏ ngỏ', '未解決の質問'],
  'none': ['Không có', 'なし'],
  'not_analyzed': ['Chưa có kết quả tổng hợp.', 'まだ分析結果がありません。'],
  'process_now': ['Xử lý ngay', '今すぐ処理'],
  'retry': ['Thử lại', '再試行'],
  'reanalyze': ['Phân tích lại', '再分析'],
  'retranscribe': ['Nhận diện lại giọng nói', '文字起こしをやり直す'],
  'rename_speakers': ['Đặt tên người nói', '話者の名前を設定'],
  'rename': ['Đổi tên cuộc họp', '会議名を変更'],
  'share': ['Chia sẻ báo cáo', 'レポートを共有'],
  'ask_title': ['Hỏi các cuộc họp', '会議に質問'],
  'ask_hint': [
    'Ví dụ: Dự án đã chốt giá thế nào? Còn việc gì chưa xong?',
    '例: 価格はどう決まった？未完了のタスクは？',
  ],
  'ask_send': ['Hỏi', '質問'],
  'ask_scope': [
    'Trả lời từ báo cáo của {n} cuộc họp gần nhất ({scope}).',
    '直近 {n} 件の会議のレポートから回答します（{scope}）。',
  ],
  'ask_all': ['tất cả', 'すべて'],
  'ask_no_reports': [
    'Chưa có cuộc họp nào được phân tích ở đây.',
    'ここには分析済みの会議がありません。',
  ],
  'ask_sources': ['Nguồn', '出典'],
  'ask_open_items': ['Việc còn mở', '未完了のタスク'],
  'share_docx': ['Xuất file Word (.docx)', 'Word ファイル (.docx) で共有'],
  'share_pdf': ['Xuất file PDF', 'PDF ファイルで共有'],
  'send_email': ['Gửi biên bản qua email', '議事録をメールで送る'],
  'calendar_link': ['Lấy tên và người tham dự từ lịch', 'カレンダーから会議名と参加者を取得'],
  'calendar_link_desc_android': [
    'Đọc lịch trên điện thoại (Google, Outlook…) để đặt tên cuộc họp theo sự kiện đang diễn ra lúc ghi âm và ghi lại người được mời. Không gửi lịch đi đâu.',
    '端末のカレンダー（Google、Outlook など）を読み、録音時の予定名を会議名にし、招待者を記録します。カレンダーはどこにも送信しません。',
  ],
  'calendar_link_desc_desktop': [
    'Đăng nhập Google Calendar (chỉ đọc) để đặt tên cuộc họp theo sự kiện lúc ghi âm và ghi lại người được mời. Dùng chung OAuth client Desktop với Sao lưu Google Drive.',
    'Google カレンダー（読み取りのみ）にログインし、録音時の予定名を会議名にして招待者を記録します。Google ドライブのバックアップと同じデスクトップ OAuth クライアントを使います。',
  ],
  'calendar_denied': ['Chưa được phép đọc lịch.', 'カレンダーへのアクセスが許可されていません。'],
  'calendar_not_setup': [
    'Chưa có OAuth client Desktop: thiết lập trong Sao lưu & khôi phục trước.',
    'デスクトップ OAuth クライアントがありません。先にバックアップと復元で設定してください。',
  ],
  'calendar_failed': [
    'Không đọc được lịch. Thử kết nối lại trong Cài đặt.',
    'カレンダーを読めませんでした。設定で再接続してください。',
  ],
  'link_event': ['Liên kết sự kiện lịch', 'カレンダーの予定と関連付け'],
  'storage_section': ['Dung lượng trên máy', '端末の容量'],
  'storage_used': [
    'Các cuộc họp chiếm {total}, trong đó âm thanh {audio}.',
    '会議の使用量 {total}（うち音声 {audio}）。',
  ],
  'audio_keep': [
    'Xoá âm thanh khỏi máy khi đã sao lưu lên Drive',
    'Drive にバックアップ済みの音声を端末から削除',
  ],
  'audio_keep_desc': [
    'Chỉ xoá file âm thanh của cuộc họp đã xử lý xong và đã có bản mới nhất trên Drive. Bản ghi chữ và tóm tắt vẫn ở trên máy; tải lại âm thanh bất cứ lúc nào trong cuộc họp.',
    '処理済みで、最新版が Drive にある会議の音声ファイルだけを削除します。文字起こしと要約は端末に残り、音声は会議画面からいつでも再ダウンロードできます。',
  ],
  'keep_never': ['Không xoá', '削除しない'],
  'keep_days': ['Cuộc họp cũ hơn {n} ngày', '{n} 日より前の会議'],
  'free_now': ['Giải phóng ngay', '今すぐ空ける'],
  'freed': ['Đã giải phóng {size}.', '{size} を空けました。'],
  'audio_on_drive': [
    'Âm thanh đã chuyển lên Drive để tiết kiệm dung lượng.',
    '容量節約のため、音声は Drive にあります。',
  ],
  'audio_restore': ['Tải lại âm thanh', '音声を再ダウンロード'],
  'audio_restoring': [
    'Đang tải âm thanh từ Drive… Bạn cứ dùng app.',
    'Drive から音声をダウンロード中… そのまま操作できます。',
  ],
  'audio_restore_failed': [
    'Không tải lại được âm thanh từ Drive.',
    'Drive から音声をダウンロードできませんでした。',
  ],
  'no_events': ['Không có sự kiện nào trong ngày này.', 'この日の予定はありません。'],
  'attendees': ['Người tham dự', '参加者'],
  'calendar_off': [
    'Hãy bật "Lấy tên và người tham dự từ lịch" trong Cài đặt > Phân tích trước.',
    '先に 設定 > 分析 の「カレンダーから会議名と参加者を取得」をオンにしてください。',
  ],
  'email_to': ['Gửi đến', '宛先'],
  'email_to_hint': ['email cách nhau bởi dấu phẩy', 'メールアドレスをカンマ区切りで'],
  'email_attach': ['Đính kèm', '添付'],
  'attach_pdf': ['PDF', 'PDF'],
  'attach_docx': ['Word', 'Word'],
  'attach_none': ['Không', 'なし'],
  'send': ['Gửi', '送る'],
  'email_attached': [
    'Biên bản đầy đủ trong file đính kèm.',
    '詳しい議事録は添付ファイルをご覧ください。',
  ],
  'email_making': [
    'Đang chuẩn bị email… Bạn cứ dùng app, xong sẽ tự mở ứng dụng email.',
    'メールを準備中… そのまま操作できます。準備ができるとメールアプリが開きます。',
  ],
  'email_manual': [
    'Đã mở email. Kéo file trong thư mục vừa mở vào email để đính kèm. Toàn bộ nội dung đã được chép, dán vào nếu bị cắt.',
    'メールを開きました。開いたフォルダーのファイルをメールにドラッグして添付してください。本文全体をコピーしたので、途中で切れていたら貼り付けてください。',
  ],
  'email_none': ['Không tìm thấy ứng dụng email trên máy.', 'メールアプリが見つかりません。'],
  'pdf_making': [
    'Đang tạo PDF… Bạn cứ dùng app, xong sẽ tự mở chia sẻ.',
    'PDF を作成中… そのまま操作できます。完成すると共有画面が開きます。',
  ],
  'pdf_failed': [
    'Không tạo được PDF. Lần đầu cần mạng để tải phông chữ (khoảng 1-6 MB).',
    'PDF を作成できませんでした。初回はフォントのダウンロード（約1〜6 MB）にネット接続が必要です。',
  ],
  'share_ics': ['Đưa việc cần làm vào lịch (.ics)', 'タスクをカレンダーへ (.ics)'],
  'ics_none': [
    'Chưa có việc cần làm nào có ngày hạn rõ ràng (ví dụ 15/12/2026).',
    '期限日が明確なタスクがありません（例: 2026/12/15）。',
  ],
  'delete': ['Xoá', '削除'],
  'delete_confirm': ['Xoá cuộc họp này và file ghi âm?', 'この会議と音声ファイルを削除しますか？'],
  'cancel': ['Huỷ', 'キャンセル'],
  'save': ['Lưu', '保存'],
  'ok': ['OK', 'OK'],
  'speaker': ['Người nói', '話者'],
  'missing_stt_key': [
    'Chưa nhập API key cho dịch vụ nhận diện giọng nói. Vào Cài đặt.',
    '文字起こしサービスのAPIキーが未設定です。設定を開いてください。',
  ],
  'missing_llm_key': [
    'Chưa nhập API key cho AI tổng hợp. Vào Cài đặt.',
    '要約AIのAPIキーが未設定です。設定を開いてください。',
  ],
  'no_speech': [
    'Không phát hiện giọng nói trong bản ghi, nên app không gửi đi chép lời (tránh AI tự bịa nội dung). Nếu bạn có nói, hãy kiểm tra micro rồi bấm Thử lại.',
    '録音から話し声が検出されませんでした（AIが内容を作り出さないよう、文字起こしに送っていません）。話していた場合はマイクを確認して再試行してください。',
  ],
  // Settings screen
  'ui_lang': ['Ngôn ngữ giao diện', '表示言語'],
  'meeting_lang': ['Ngôn ngữ cuộc họp', '会議の言語'],
  'lang_auto': ['Tự động / trộn Việt-Nhật', '自動 / 日越混在'],
  'lang_system': ['Theo ngôn ngữ của máy', '端末の言語に合わせる'],
  'output_lang': ['Ngôn ngữ báo cáo', 'レポートの言語'],
  'lang_both': ['Song ngữ Việt + Nhật', 'ベトナム語＋日本語'],
  'plan': ['Chế độ sử dụng AI', 'AIの利用プラン'],
  'plan_free': ['Miễn phí (chỉ Gemini)', '無料（Geminiのみ）'],
  'plan_paid': ['Có phí (tự chọn hãng AI)', '有料（AIを選択）'],
  'plan_free_desc': [
    'Chỉ cần 1 key Gemini miễn phí (aistudio.google.com → Get API key). Gemini nghe và tổng hợp. Giới hạn số lượt mỗi ngày; Google có thể dùng dữ liệu gói miễn phí để cải thiện dịch vụ.',
    '無料のGeminiキー1つだけ（aistudio.google.com → Get API key）。Geminiが文字起こしと要約を行います。1日の回数に上限あり。無料枠のデータはGoogleが改善に使う場合があります。',
  ],
  'plan_paid_desc': [
    'Dùng hãng bạn chọn và trả theo mức dùng. App ước tính chi phí theo bảng giá niêm yết; số chính xác xem ở trang thanh toán của hãng.',
    '選んだAIを従量課金で使います。料金は公開価格からの概算です。正確な額は各社の請求ページで確認してください。',
  ],
  'plan_auto_note': [
    'Hãng đã chọn chưa có key nên app đang dùng {p}.',
    '選択したAIのキーがないため{p}を使用中です。',
  ],
  'presets': ['Gợi ý kết hợp AI (chạm để chọn)', 'おすすめの組み合わせ（タップで選択）'],
  'preset_balanced': [
    'Cân bằng: AssemblyAI + Gemini',
    'バランス：AssemblyAI + Gemini',
  ],
  'preset_balanced_desc': [
    'Tách người nói Việt-Nhật tốt, tổng hợp rẻ. Hợp dùng hằng ngày; AssemblyAI tặng \$50 cho tài khoản mới.',
    '日越の話者分離に強く、要約は安価。日常向け。AssemblyAIは新規に\$50付与。',
  ],
  'preset_quality': [
    'Chất lượng cao: AssemblyAI + Claude',
    '高品質：AssemblyAI + Claude',
  ],
  'preset_quality_desc': [
    'Đánh giá logic kỹ nhất. Hợp cuộc họp quan trọng, đàm phán.',
    '論理分析が最も丁寧。重要な会議・交渉向け。',
  ],
  'preset_gemini': ['Một key: Gemini trả phí', 'キー1つ：Gemini有料'],
  'preset_gemini_desc': [
    'Gemini vừa nghe vừa tổng hợp, không giới hạn lượt/ngày như gói miễn phí. Rẻ và dễ cài nhất.',
    'Geminiが文字起こしと要約の両方。無料枠の回数制限なし。最も安く簡単。',
  ],
  'preset_openai': ['AssemblyAI + OpenAI', 'AssemblyAI + OpenAI'],
  'preset_openai_desc': [
    'Dùng khi bạn đã có tài khoản OpenAI. Đắt nhất trong các gợi ý.',
    'OpenAIのアカウントがある場合に。最も高価。',
  ],
  'cost_per_hour_short': ['≈ {cost}/giờ họp', '≈ 会議1時間 {cost}'],
  'preset_needs_key': ['cần key {p}', '{p}のキーが必要'],
  'cost_section': ['Chi phí & giới hạn', '費用と上限'],
  'free_today': [
    'Hôm nay đã dùng {used}/{limit} lượt Gemini miễn phí. Còn khoảng {meetings} cuộc họp. Lượt mới lúc {time}.',
    '本日 Gemini無料枠 {used}/{limit} 回使用。あと約{meetings}件の会議。{time}にリセット。',
  ],
  'free_limit': ['Số lượt Gemini miễn phí mỗi ngày', 'Gemini無料枠（1日の回数）'],
  'free_limit_help': [
    'Mỗi cuộc họp dùng khoảng 3 lượt. Xem đúng số lượt của bạn ở aistudio.google.com/rate-limit.',
    '会議1件で約3回。正確な上限は aistudio.google.com/rate-limit で確認。',
  ],
  'month_spent': [
    'Tháng này đã dùng khoảng {spent} (hôm nay {today}).',
    '今月の概算 {spent}（本日 {today}）。',
  ],
  'budget_left': [
    'Ngân sách còn {left} ≈ {hours} giờ họp nữa.',
    '予算残り {left} ≈ 会議あと{hours}時間。',
  ],
  'cost_per_hour': [
    'Chi phí ước tính: khoảng {cost} cho mỗi giờ họp.',
    '概算費用：会議1時間あたり約{cost}。',
  ],
  'credit_left': [
    '{p}: còn {left} ≈ {hours} giờ họp',
    '{p}：残り {left} ≈ 会議{hours}時間',
  ],
  'credit_spent': ['{p}: tháng này {spent}', '{p}：今月 {spent}'],
  'monthly_budget': [
    'Ngân sách mỗi tháng (USD, 0 = không giới hạn)',
    '月の予算（USD、0＝無制限）',
  ],
  'daily_meetings': [
    'Số cuộc họp tối đa mỗi ngày (0 = không giới hạn)',
    '1日の会議数の上限（0＝無制限）',
  ],
  'meetings_today': ['Hôm nay đã xử lý {n} cuộc họp.', '本日 {n} 件の会議を処理。'],
  'credit_field': ['Số dư {p} hiện tại (USD)', '{p} の現在の残高（USD）'],
  'credit_help': [
    'Nhập số dư đang thấy trên trang của hãng; app trừ dần theo mức dùng. Để trống = không theo dõi.',
    '各社のページに表示されている残高を入力。使うたびに差し引きます。空欄＝追跡しない。',
  ],
  'unlimited': ['không giới hạn', '無制限'],
  'limit_free_day': [
    'Đã dùng hết lượt Gemini miễn phí hôm nay. Lượt mới có lúc {time}. Bạn có thể đợi, hoặc chuyển sang chế độ Có phí trong Cài đặt.',
    '本日のGemini無料枠を使い切りました。{time}にリセットされます。待つか、設定で有料プランに切り替えてください。',
  ],
  'limit_meetings_day': [
    'Đã đạt giới hạn {x} cuộc họp mỗi ngày bạn đặt. Tăng giới hạn trong Cài đặt → Chi phí & giới hạn.',
    '設定した1日{x}件の上限に達しました。設定→費用と上限で変更できます。',
  ],
  'limit_budget': [
    'Đã dùng hết ngân sách tháng {x}. Tăng ngân sách trong Cài đặt → Chi phí & giới hạn.',
    '今月の予算{x}を使い切りました。設定→費用と上限で変更できます。',
  ],
  'limit_credit': [
    'Số dư {x} đã hết theo ước tính. Nạp thêm rồi cập nhật số dư trong Cài đặt → Chi phí & giới hạn.',
    '{x}の残高が概算で尽きました。チャージ後、設定→費用と上限で残高を更新してください。',
  ],
  'stt_provider': ['Nhận diện giọng nói', '文字起こし'],
  'llm_provider': ['AI tổng hợp & đánh giá logic', '要約・論理分析AI'],
  'api_keys': ['API key (lưu mã hoá trên máy)', 'APIキー（端末内に暗号化保存）'],
  'models': ['Model (để trống = mặc định)', 'モデル（空欄＝既定）'],
  'glossary': ['Ngữ cảnh / thuật ngữ', '背景・用語集'],
  'glossary_hint': [
    'Tên công ty, dự án, người tham gia… giúp AI hiểu đúng',
    '会社名・プロジェクト名・参加者など',
  ],
  'key_saved': ['Đã lưu', '保存しました'],
  'key_check': ['Kiểm tra key', 'キーを確認'],
  'key_unsaved': ['Chưa lưu', '未保存'],
  'key_ok_unsaved': ['Bấm Lưu để dùng key này.', 'このキーを使うには「保存」を押してください。'],
  'key_remove_confirm': [
    'Xoá API key {x}? App sẽ không dùng được dịch vụ này cho đến khi bạn nhập key mới.',
    '{x} の API キーを削除しますか？新しいキーを入力するまでこのサービスは使えません。',
  ],
  'retranscribe_confirm': [
    'Nhận diện lại giọng nói? Bản ghi chữ hiện tại (cả những chỗ bạn đã sửa) sẽ được thay bằng bản mới, và lượt nhận diện mới sẽ tính phí API.',
    '文字起こしをやり直しますか？現在の文字起こし（手で直した箇所も含む）は新しいものに置き換わり、API 料金がかかります。',
  ],
  'clear_all_confirm': ['Xoá hết danh sách này?', 'この一覧をすべて削除しますか？'],
  'sample_removed': ['Đã xoá mẫu giọng.', '音声サンプルを削除しました。'],
  'undo': ['Hoàn tác', '元に戻す'],
  'key_get': ['Lấy API key {x}', '{x}のAPIキーを取得'],
  'key_ok': ['Key hợp lệ, kết nối được', 'キーは有効です（接続OK）'],
  'stt_assemblyai_note': [
    'AssemblyAI: tách người nói tốt, hỗ trợ trộn Việt-Nhật.',
    'AssemblyAI：話者分離に強く、日越混在に対応。',
  ],
  'stt_gemini_note': [
    'Gemini: một key dùng cho cả nhận diện và tổng hợp.',
    'Gemini：1つのキーで文字起こしと要約の両方。',
  ],
  'imported': ['Đã nhập file', '読み込みました'],
  'analysis_section': ['Phân tích', '分析'],
  'analysis_mode': ['Chế độ phân tích', '分析モード'],
  'mode_quick': ['Nhanh', 'クイック'],
  'mode_deep': ['Sâu', '詳細'],
  'mode_expert': ['Chuyên sâu', 'エキスパート'],
  'mode_quick_desc': [
    'Tóm tắt ngắn, vài luận điểm chính. Nhanh và rẻ nhất.',
    '短い要約と主要な主張のみ。最速・最安。',
  ],
  'mode_deep_desc': [
    'Đầy đủ: mọi luận điểm, mâu thuẫn, lỗi lập luận, timeline chi tiết.',
    '標準：すべての主張・矛盾・誤謬と詳細なタイムライン。',
  ],
  'mode_expert_desc': [
    'Như chuyên gia: kiểm tra căn cứ–lập luận–phản biện, giả định ẩn, rủi ro, đề xuất. Chậm và tốn hơn.',
    '専門家レベル：根拠・論拠・反論、隠れた前提、リスク、提言。時間と費用が増えます。',
  ],
  'meeting_type': ['Loại cuộc họp', '会議の種類'],
  'type_general': ['Chung', '一般'],
  'type_project': ['Dự án / tiến độ', 'プロジェクト・進捗'],
  'type_sales': ['Bán hàng / khách hàng', '営業・顧客'],
  'type_brainstorm': ['Brainstorm ý tưởng', 'ブレインストーミング'],
  'type_interview': ['Phỏng vấn', '面接'],
  'type_training': ['Đào tạo / bài giảng', '研修・講義'],
  'type_negotiation': ['Đàm phán', '交渉'],
  'type_standup': ['Giao ban / standup', '朝会・定例'],
  'type_one_on_one': ['1-1 (quản lý và nhân viên)', '1on1'],
  'type_custom': ['Mẫu riêng của tôi', '自分のテンプレート'],
  'meeting_type_help': [
    'Mẫu tóm tắt mặc định cho cuộc họp mới. Có thể đổi riêng cho từng cuộc họp (khi ghi âm hoặc trong menu của cuộc họp).',
    '新しい会議の既定の要約テンプレート。会議ごとに変更できます（録音中または会議のメニューから）。',
  ],
  'custom_template': ['Mẫu tóm tắt riêng của tôi', '自分の要約テンプレート'],
  'custom_template_hint': [
    'Dùng cho loại "Mẫu riêng của tôi". Ví dụ: Tóm tắt theo 3 mục Tiến độ, Rủi ro, Ngân sách. Liệt kê riêng những việc cần giám đốc duyệt.',
    '「自分のテンプレート」で使います。例：進捗・リスク・予算の3項目で要約。部長の承認が必要な事項を別に列挙。',
  ],
  'custom_template_empty': [
    'Chưa có mẫu riêng: viết mẫu trong Cài đặt > Phân tích.',
    'テンプレートが未作成です：設定 > 分析 で書いてください。',
  ],
  'auto_process': ['Tự xử lý sau khi ghi âm', '録音後に自動で処理'],
  'auto_process_desc': [
    'Tắt nếu muốn tự chọn chế độ trước khi phân tích.',
    '分析前にモードを選びたい場合はオフ。',
  ],
  'recommendations': ['Đề xuất', '提言'],
  'choose_mode': ['Chọn chế độ phân tích', '分析モードを選択'],
  'rerun_note': [
    'Kết quả hiện tại sẽ được thay bằng bản mới, và lượt chạy mới sẽ tính phí API.',
    '現在の結果は新しいものに置き換わり、新しい実行には API 料金がかかります。',
  ],
  'speaker_names_hint': [
    'Đặt tên thật cho từng người nói. Sau đó bấm Phân tích lại để AI dùng tên này.',
    '各話者に名前を付けます。その後「再分析」でAIに反映されます。',
  ],
  // Battery / microphone
  'status_recording': ['Đang ghi âm', '録音中'],
  'interrupted': [
    'Bản ghi bị gián đoạn (app bị tắt). Phần đã ghi vẫn được giữ.',
    '録音が中断されました（アプリ終了）。録音済みの部分は保存されています。',
  ],
  'processing_interrupted': [
    'Việc xử lý bị gián đoạn (app bị tắt). Bấm Thử lại để làm tiếp.',
    '処理が中断されました（アプリ終了）。「再試行」で続行します。',
  ],
  'battery_title': ['Giữ app ghi âm khi tắt màn hình', '画面オフでも録音を続ける'],
  'battery_body': [
    'Nhiều hãng điện thoại cho app "ngủ" để tiết kiệm pin, làm dừng bản ghi dài.\n\n'
        '1. Bấm "Cho phép" để bỏ tối ưu pin cho MeetNote (đủ cho Pixel, Sony, Motorola, Nokia).\n'
        '2. Thêm một bước tùy hãng:\n'
        '• Samsung: Cài đặt → Pin → Giới hạn sử dụng nền → Ứng dụng không bao giờ ngủ → thêm MeetNote. Gỡ MeetNote khỏi "Ứng dụng ngủ sâu" nếu có.\n'
        '• Xiaomi / Redmi / POCO: Cài đặt → Ứng dụng → MeetNote → Tiết kiệm pin → Không hạn chế, và bật "Tự khởi động".\n'
        '• OPPO / realme / OnePlus: Cài đặt → Pin → MeetNote → Cho phép hoạt động nền.\n'
        '• vivo: Cài đặt → Pin → Mức tiêu thụ nền cao → bật cho MeetNote.\n'
        '• Huawei / Honor: Cài đặt → Pin → Khởi chạy ứng dụng → MeetNote → Quản lý thủ công, bật cả 3 mục.',
    '多くのメーカーは電池節約のためアプリをスリープさせ、長い録音が止まることがあります。\n\n'
        '1.「許可」を押してMeetNoteの電池最適化を解除します（Pixel・Sony・Motorola・Nokiaはこれで十分）。\n'
        '2. メーカーごとの追加手順：\n'
        '• Samsung：設定 → バッテリー → バックグラウンドでの使用制限 → スリープさせないアプリ → MeetNoteを追加。「ディープスリープ中のアプリ」にある場合は外す。\n'
        '• Xiaomi / Redmi / POCO：設定 → アプリ → MeetNote → バッテリーセーバー → 制限なし、「自動起動」をオン。\n'
        '• OPPO / realme / OnePlus：設定 → バッテリー → MeetNote → バックグラウンド動作を許可。\n'
        '• vivo：設定 → バッテリー → バックグラウンドでの高電力消費 → MeetNoteをオン。\n'
        '• Huawei / Honor：設定 → バッテリー → アプリ起動 → MeetNote → 手動で管理、3項目すべてオン。',
  ],
  'allow': ['Cho phép', '許可'],
  'later': ['Để sau', '後で'],
  'battery_ok': ['Không bị giới hạn pin', '電池の制限なし'],
  'battery_limited': [
    'Có thể bị tắt khi chạy nền — bấm để sửa',
    'バックグラウンドで停止の恐れ — タップして修正',
  ],
  'recording_section': ['Ghi âm', '録音'],
  'mic_mode': ['Chế độ micro', 'マイクモード'],
  'mic_room': ['Phòng họp (thu cả bàn)', '会議室（テーブル全体）'],
  'mic_near': ['Nói gần (1 người, lọc ồn)', '近距離（1人・ノイズ除去）'],
  'mic_room_desc': [
    'Dùng micro thu xa, giữ giọng người ngồi xa. Đặt điện thoại giữa bàn.',
    '遠くの声も拾う設定。スマホをテーブル中央に置いてください。',
  ],
  'mic_near_desc': [
    'Lọc ồn và tiếng vang, hợp khi nói gần điện thoại.',
    'ノイズとエコーを除去。スマホの近くで話す場合に。',
  ],
  'audio_quality': ['Chất lượng âm thanh', '音質'],
  'quality_standard': [
    'Tiêu chuẩn (file nhỏ, đủ cho nhận diện)',
    '標準（小さいファイル）',
  ],
  'quality_high': ['Cao (48 kHz, file lớn hơn)', '高音質（48 kHz）'],
  'sound_source': ['Nguồn ghi', '録音する音'],
  'source_mic': ['Chỉ micro', 'マイクのみ'],
  'source_system': ['Âm thanh máy', '端末の音'],
  'source_both': ['Cả hai', '両方'],
  'source_mic_desc': [
    'Họp trực tiếp: chỉ thu giọng trong phòng qua micro.',
    '対面の会議：マイクで部屋の声だけを録音します。',
  ],
  'source_system_desc_win': [
    'Ghi mọi âm thanh máy tính đang phát ra loa hoặc tai nghe: Zoom, Teams, Slack, Google Meet, lớp học online trên trình duyệt… Không cần cài thêm gì. Giọng của bạn không được ghi.',
    'PCがスピーカーやヘッドホンに流す音をすべて録音：Zoom、Teams、Slack、Google Meet、ブラウザのオンライン授業など。追加設定は不要。自分の声は録音されません。',
  ],
  'source_both_desc_win': [
    'Họp online có phát biểu: ghi âm thanh máy (người khác) và micro (bạn) cùng lúc. Nên đeo tai nghe để không bị vọng tiếng.',
    '発言するオンライン会議向け：PCの音（相手）とマイク（自分）を同時に録音。エコーを防ぐためヘッドホン推奨。',
  ],
  'source_system_desc_android': [
    'Ghi âm thanh các app khác đang phát: lớp học, video bài giảng, YouTube, trình duyệt. Android sẽ hỏi "Bắt đầu ghi hoặc truyền" mỗi lần, hãy chọn Toàn bộ màn hình. Lưu ý: Android không cho ghi tiếng cuộc gọi Zoom, Teams, Meet; với cuộc gọi hãy bật loa ngoài và dùng "Cả hai" hoặc "Chỉ micro".',
    '他のアプリが再生する音を録音：オンライン授業、講義動画、YouTube、ブラウザ。毎回「録画またはキャストを開始」と聞かれるので「画面全体」を選んでください。注意：AndroidではZoom・Teams・Meetの通話音声は録音できません。通話はスピーカーにして「両方」か「マイクのみ」を使ってください。',
  ],
  'source_both_desc_android': [
    'Ghi âm thanh app khác (bài giảng, video) và micro cùng lúc. Tiếng cuộc gọi Zoom, Teams, Meet chỉ được ghi qua micro khi bật loa ngoài.',
    '他のアプリの音（講義・動画）とマイクを同時に録音。Zoom・Teams・Meetの通話音声はスピーカー出力時にマイク経由でのみ録音されます。',
  ],
  'source_unsupported': [
    'Máy này chưa hỗ trợ ghi âm thanh máy (cần Android 10 trở lên).',
    'この端末は端末の音の録音に未対応です（Android 10以上が必要）。',
  ],
  'system_audio_denied': [
    'Chưa cho phép ghi âm thanh máy. Bấm Thử lại và chọn "Bắt đầu" (Toàn bộ màn hình), hoặc đổi Nguồn ghi sang "Chỉ micro" trong Cài đặt.',
    '端末の音の録音が許可されませんでした。再試行して「開始」（画面全体）を選ぶか、設定で録音する音を「マイクのみ」に変更してください。',
  ],
  'system_audio_failed': [
    'Không ghi được âm thanh máy. Kiểm tra loa/tai nghe đang bật rồi thử lại.',
    '端末の音を録音できませんでした。スピーカー/ヘッドホンを確認して再試行してください。',
  ],
  'bt_mic': ['Dùng micro tai nghe Bluetooth', 'Bluetoothヘッドセットのマイクを使う'],
  'bt_mic_desc': [
    'Tai nghe Bluetooth thu qua kênh gọi thoại, chỉ 8–16 kHz nên nhận diện kém hơn micro điện thoại. Chỉ bật khi không thể đặt điện thoại gần người nói. Tắt để luôn dùng micro của điện thoại.',
    'Bluetoothは通話用回線（8〜16 kHz）のため、スマホのマイクより認識精度が下がります。スマホを話者の近くに置けない場合だけオンにしてください。',
  ],
  'auto_glossary': ['Tự rút kinh nghiệm', '経験から自動で学習'],
  'auto_glossary_desc': [
    'App ghi nhớ thuật ngữ, tên người, chỗ bạn sửa trong bản ghi và góp ý của bạn, rồi tự áp dụng cho các buổi họp sau.',
    '用語・人名・文字起こしの修正・フィードバックを記憶し、次回以降の会議に自動で反映します。',
  ],
  'learned_terms': ['Thuật ngữ đã học', '学習した用語'],
  'learned_terms_desc': [
    'Mỗi dòng một thuật ngữ. Xoá dòng sai rồi bấm Lưu.',
    '1行に1語。間違いは削除して保存してください。',
  ],
  'clear_all': ['Xoá hết', 'すべて削除'],
  'unverified': ['chưa xác minh', '未確認'],
  'unverified_hint': [
    'Không tìm thấy câu trích này trong bản ghi. Hãy nghe lại trước khi dùng.',
    'この引用は文字起こしに見つかりません。使う前に音声で確認してください。',
  ],
  'verified_count': ['Trích dẫn khớp với bản ghi', '文字起こしと一致した引用'],
  'edit_segment': ['Sửa câu', '発言を修正'],
  'original_text': ['Bản gốc', '元の認識結果'],
  'edited_reanalyze': [
    'Đã lưu. Chọn "Phân tích lại" để cập nhật báo cáo.',
    '保存しました。「再分析」でレポートを更新できます。',
  ],
  'stale_report': [
    'Bản ghi đã sửa sau lần phân tích. Phân tích lại để báo cáo khớp.',
    '分析後に文字起こしが修正されました。再分析でレポートを更新します。',
  ],
  'cited_line': ['Câu được trích trong bản ghi', '文字起こしの引用箇所'],
  'unseen_numbers': ['Số không thấy trong bản ghi', '文字起こしにない数字'],
  'unseen_hint': [
    'AI viết số này nhưng không ai nói nó trong cuộc họp. Có thể AI tự tính hoặc bịa, hãy kiểm tra lại.',
    'AIが書いた数字ですが、会議中に誰も言っていません。計算または創作の可能性があるので確認してください。',
  ],
  'unseen_count': ['{n} ý có số lạ', '不明な数字 {n}件'],
  'delete_line': ['Xoá câu', '行を削除'],
  'merge_next': ['Gộp với câu sau', '次の行と結合'],
  'split_line': ['Tách câu', '行を分割'],
  'split_hint': [
    'Chạm vào chỗ cần tách. Phần sau thành một câu mới, rồi chọn người nói cho nó.',
    '分割する位置をタップしてください。後半は新しい行になり、話者を選べます。',
  ],
  'split_here': ['Tách ở đây', 'ここで分割'],
  'terms_in_meeting': ['Thuật ngữ trong buổi họp', 'この会議の用語'],
  'learning_section': ['Tự học', '自動学習'],
  'learned_fixes': ['Chỗ hay nghe nhầm', 'よくある聞き間違い'],
  'learned_fixes_desc': [
    'Mỗi dòng: chữ sai → chữ đúng. App học từ những câu bạn sửa và tự sửa ở các buổi sau.',
    '1行に「誤り → 正しい」。あなたの修正から学び、次回から自動で直します。',
  ],
  'known_people': ['Người tham gia đã biết', '既知の参加者'],
  'lessons': ['Góp ý đã ghi nhớ', '記憶したフィードバック'],
  'lessons_desc': [
    'Mỗi dòng một góp ý. AI làm theo những góp ý này ở mọi lần phân tích sau.',
    '1行に1件。今後の分析はこれに従います。',
  ],
  'learned_fix': ['Đã ghi nhớ', '記憶しました'],
  'fixed_more': ['Đã sửa thêm {n} chỗ giống vậy.', '同じ誤りを{n}か所直しました。'],
  'forget': ['Bỏ ghi nhớ', '取り消す'],
  'step_voices': ['Đang nhận giọng người tham gia…', '声で参加者を識別中…'],
  'people': ['Người tham gia', '参加者'],
  'people_hint': [
    'Lưu những người hay họp cùng bạn. Thu giọng mẫu để app tự nhận ra ai đang nói. Người chưa có giọng mẫu vẫn được AI đoán theo nội dung.',
    'よく会議に出る人を登録します。声のサンプルがあれば話者を自動で識別します。サンプルがない人は内容から推測します。',
  ],
  'add_person': ['Thêm người', '人を追加'],
  'person_name': ['Tên', '名前'],
  'person_note': ['Vai trò, công ty (không bắt buộc)', '役職・会社（任意）'],
  'delete_person_confirm': [
    'Xoá người này và giọng mẫu?',
    'この人と声のサンプルを削除しますか？',
  ],
  'voice_samples': ['Giọng mẫu', '声のサンプル'],
  'voice_count': ['{n} mẫu giọng', '声サンプル {n} 件'],
  'no_voice': ['Chưa có giọng mẫu', '声のサンプルなし'],
  'record_sample': ['Thu giọng mẫu', '声を録音'],
  'sample_from_app': ['Thu trong app', 'アプリで録音'],
  'sample_from_meeting': ['Từ cuộc họp', '会議から'],
  'sample_read_hint': [
    'Đọc to, tự nhiên khoảng 15–20 giây ở nơi yên tĩnh. Chọn ngôn ngữ bạn hay nói khi họp rồi đọc đoạn dưới đây (thay … bằng tên của bạn):',
    '静かな場所で、15〜20秒ほど自然に読み上げてください。会議でよく話す言語を選び、下の文章を読みます（…はご自分の名前に）：',
  ],
  'sample_next': ['Đoạn khác', '別の文章'],
  'sample_tips_title': ['Mẹo để app nhận giọng chính xác', '正しく識別するコツ'],
  'sample_tips': [
    'Cầm máy cách miệng khoảng 20–30 cm, như khi họp.\nNói bằng giọng bình thường, không cần đọc chậm hay to quá.\nTránh tiếng quạt, nhạc, người khác nói chen.\nNên thu 2–3 mẫu (mỗi lần một đoạn khác). Người nói cả hai thứ tiếng nên có thêm mẫu tiếng Nhật.\nSau cuộc họp, bấm “Đặt tên người nói” trong báo cáo để lưu giọng của một người trong cuộc họp làm mẫu.',
    '会議のときのように、端末を口から20〜30 cmほど離します。\nいつもの声で話してください。ゆっくり・大声にする必要はありません。\n扇風機、音楽、他の人の声が入らないようにします。\n2〜3件（毎回違う文章で）録音するのがおすすめです。両方の言語を話す人はベトナム語のサンプルも追加しましょう。\n会議の後、レポートの「話者の名前を設定」からその人の声をサンプルとして保存することもできます。',
  ],
  'sample_more_hint': [
    'Nên có 2–3 mẫu giọng cho mỗi người để nhận diện chính xác hơn.',
    '識別精度を上げるため、1人につき2〜3件の声サンプルがおすすめです。',
  ],
  'voice_where': [
    'Mở menu (nút 3 gạch, góc trái màn hình chính) › Người tham gia › chọn hoặc thêm người › Thu giọng mẫu. App có sẵn đoạn văn mẫu để đọc.',
    'ホーム画面左上のメニュー（三本線）› 参加者 › 人を選ぶか追加 › 声を録音。読み上げ用の文章が用意されています。',
  ],
  'sample_start': ['Bắt đầu thu', '録音開始'],
  'sample_stop': ['Xong', '完了'],
  'sample_too_short': ['Hãy nói ít nhất 5 giây.', '5秒以上話してください。'],
  'sample_saved': ['Đã lưu giọng mẫu', '声のサンプルを保存しました'],
  'voice_model': ['Nhận diện theo giọng', '声による識別'],
  'voice_model_missing': [
    'Cần tải mô hình nhận giọng một lần (28 MB). Sau đó mọi việc chạy trên máy, không gửi giọng nói đi đâu.',
    '声の識別モデル（28 MB）を一度だけダウンロードします。その後は端末内で処理し、音声は送信しません。',
  ],
  'voice_model_ready': [
    'Sẵn sàng. Giọng được so trên máy, không gửi đi đâu.',
    '準備完了。声は端末内で照合され、送信されません。',
  ],
  'download': ['Tải', 'ダウンロード'],
  'voice_auto': ['Tự nhận người nói theo giọng', '声で話者を自動識別'],
  'by_voice': ['nhận theo giọng {p}%', '声で識別 {p}%'],
  'by_ai': ['AI đoán theo nội dung', '内容から推測'],
  'by_user': ['bạn đã xác nhận', '確認済み'],
  'speakers_title': ['Người nói trong cuộc họp', 'この会議の話者'],
  'speakers_hint': [
    'Chọn người đã lưu hoặc gõ tên mới. Hai nhãn cùng một tên sẽ được gộp làm một người.',
    '登録済みの人を選ぶか、新しい名前を入力します。同じ名前の話者は1人にまとめます。',
  ],
  'save_voice_to_profile': ['Lưu giọng này vào hồ sơ', 'この声をプロフィールに保存'],
  'manage_people': ['Quản lý người tham gia', '参加者を管理'],
  'change_speaker': ['Đổi người nói cho câu này', 'この発言の話者を変更'],
  'new_speaker': ['Người nói khác (mới)', '別の話者（新規）'],
  'voice_updated': ['Đã cập nhật hồ sơ giọng nói', '声のプロフィールを更新しました'],
  'needs_model_first': [
    'Hãy tải mô hình nhận giọng trước.',
    '先に声の識別モデルをダウンロードしてください。',
  ],
  'speaker_guess_banner': [
    'Tên có dấu ? là AI đoán từ nội dung. Bấm biểu tượng thẻ tên để xác nhận.',
    '「?」付きの名前は内容からの推測です。名札アイコンで確認してください。',
  ],
  'play_from_here': ['Phát từ đây', 'ここから再生'],
  'grp_language': ['Ngôn ngữ', '言語'],
  'grp_ai': ['Gói & dịch vụ AI', 'プランとAIサービス'],
  'grp_voice': ['Người tham gia & giọng nói', '参加者と声'],
  'grp_keys': ['API key & sao lưu', 'APIキーとバックアップ'],
  'grp_context': ['Ngữ cảnh & từ điển', '背景・辞書'],
  'expand_all': ['Mở tất cả', 'すべて開く'],
  'collapse_all': ['Đóng tất cả', 'すべて閉じる'],
  'about_section': ['Giới thiệu', 'このアプリについて'],
  'version': ['Phiên bản', 'バージョン'],
  'update_check': ['Kiểm tra bản mới', '更新を確認'],
  'update_latest': ['Bạn đang dùng bản mới nhất.', '最新版を使用しています。'],
  'update_available': [
    'Đã có bản MeetNote mới (build {n}).',
    'MeetNote の新しい版があります（build {n}）。',
  ],
  'update_download': ['Tải về', 'ダウンロード'],
  'update_manual': [
    'Bản này được build thủ công nên không tự kiểm tra bản mới.',
    '手動ビルドのため更新は確認できません。',
  ],
  'about_text': [
    'Ghi âm, chép lời, tách người nói, tổng hợp và đánh giá logic cuộc họp bằng nhiều ngôn ngữ.',
    '多言語の会議を録音し、文字起こし・話者分離・要約・論理評価を行います。',
  ],
  'speaker_guess': ['AI đoán từ nội dung, hãy kiểm tra', '内容からの推測です。確認してください'],
  'feedback': ['Góp ý cho AI', 'AIにフィードバック'],
  'feedback_hint': [
    'Điều gì chưa đúng? Ví dụ: "Đây là câu đùa, không phải lập luận".',
    '何が違いますか？例:「冗談であり主張ではない」',
  ],
  'feedback_saved': [
    'Đã ghi nhớ. Từ lần phân tích sau, AI sẽ làm theo góp ý này.',
    '記憶しました。次回の分析から反映されます。',
  ],
  'fb_misread': ['Hiểu sai ý người nói', '発言の意図を誤解'],
  'fb_not_fallacy': ['Không phải lỗi lập luận', '論理の誤りではない'],
  'fb_too_long': ['Tóm tắt quá dài', '要約が長すぎる'],
  'fb_too_short': ['Thiếu chi tiết', '詳細が足りない'],
  'fb_missed': ['Bỏ sót ý quan trọng', '重要な点が抜けている'],
  'dictionary': ['Từ điển Nhật – Việt', '日越辞書'],
  'dict_lookup': ['Tra từ điển', '辞書で調べる'],
  'dict_open': ['Mở từ điển', '辞書を開く'],
  'dict_search_hint': [
    'Gõ chữ Nhật, kana, tiếng Việt hoặc tiếng Anh',
    '日本語・かな・ベトナム語・英語で入力',
  ],
  'dict_no_result': ['Không tìm thấy trong từ điển.', '辞書に見つかりません。'],
  'dict_unavailable': [
    'Bản cài đặt này chưa có từ điển. Hãy cài bản APK mới nhất.',
    'このビルドには辞書が入っていません。最新のAPKをインストールしてください。',
  ],
  'dict_add_term': ['Thêm vào thuật ngữ đã học', '学習済み用語に追加'],
  'dict_term_added': ['Đã thêm vào thuật ngữ', '用語に追加しました'],
  'dict_examples': ['Câu ví dụ (Tatoeba)', '例文 (Tatoeba)'],
  'han_viet': ['Hán Việt', '漢越音'],
  'dict_sources': ['Nguồn dữ liệu từ điển', '辞書データの出典'],
  'dict_status': ['Đã cài', '収録'],
  'dict_settings_desc': [
    'Tra từ ngoại tuyến, cách đọc, âm Hán Việt. AI dùng từ điển để hiểu và dịch thuật ngữ tiếng Nhật thống nhất.',
    'オフライン辞書・読み・漢越音。AIは日本語の用語を理解し、一貫して訳すために使います。',
  ],
  'dict_sources_desc': [
    'Từ điển được ghép từ các nguồn mở dưới đây và được cập nhật mỗi khi có bản APK mới.',
    '以下のオープンデータから作成し、新しいAPKごとに更新します。',
  ],
  'license': ['Giấy phép', 'ライセンス'],
  'dict_name': ['Tên riêng', '固有名'],
  'err_bad_key': [
    'API key bị từ chối (sai, hết hạn hoặc chưa bật dịch vụ). Vào Cài đặt để kiểm tra key.',
    'APIキーが拒否されました（誤り・期限切れ・未有効化）。設定でキーを確認してください。',
  ],
  'err_quota': [
    'Đã hết hạn mức hoặc gửi quá nhiều yêu cầu. Đợi một lúc rồi bấm Thử lại, hoặc kiểm tra số dư tài khoản.',
    '利用上限に達したか、リクエストが多すぎます。少し待って再試行するか、残高を確認してください。',
  ],
  'err_server': [
    'Máy chủ của nhà cung cấp đang lỗi. Bản ghi âm vẫn được giữ, hãy thử lại sau.',
    'プロバイダーのサーバーエラーです。録音は保存されています。後で再試行してください。',
  ],
  'err_network': [
    'Không kết nối được mạng. Kiểm tra Internet rồi bấm Thử lại. Bản ghi âm vẫn được giữ.',
    'ネットワークに接続できません。接続を確認して再試行してください。録音は保存されています。',
  ],
  'err_too_long': [
    'Cuộc họp quá dài cho một lần phân tích. Hãy thử chế độ Nhanh hoặc đổi sang mô hình khác.',
    '会議が長すぎて1回で分析できません。「クイック」モードか別のモデルをお試しください。',
  ],
  'ai_meaning': ['Nghĩa do AI ghi', 'AIによる意味'],
  'term_meanings': ['Nghĩa thuật ngữ (AI)', '用語の意味 (AI)'],
  'term_meanings_desc': [
    'Mỗi dòng: thuật ngữ = 【cách đọc】 nghĩa. AI ghi ở mỗi buổi họp, bạn sửa được. Từ điển và các lần phân tích sau dùng những nghĩa này.',
    '1行に「用語 = 【読み】 意味」。会議ごとにAIが記録し、編集できます。辞書と今後の分析で使います。',
  ],
  'doubt_sound': ['Nghe giống', '同音の可能性'],
  'doubt_unknown': ['Từ lạ', '辞書にない語'],
  'doubt_unsure': ['Nghe không rõ', '聞き取りが不確か'],
  'doubt_count': ['{n} câu nên nghe lại', '{n}行を確認してください'],
  'doubt_only': ['Chỉ câu cần xem', '要確認のみ'],
  'doubt_ok': ['Đã kiểm tra, câu này đúng', '確認済み（正しい）'],
  'record_failed': [
    'Không bắt đầu ghi âm được. Hãy kiểm tra quyền micro rồi thử lại.',
    '録音を開始できませんでした。マイクの権限を確認して再試行してください。',
  ],
  // Projects
  'projects': ['Dự án', 'プロジェクト'],
  'all_meetings': ['Tất cả cuộc họp', 'すべての会議'],
  'project_none': ['Chưa phân loại', '未分類'],
  'project_new': ['Dự án mới', '新しいプロジェクト'],
  'project_new_sub': ['Thêm dự án con', 'サブプロジェクトを追加'],
  'project_name': ['Tên dự án', 'プロジェクト名'],
  'project_move': ['Chuyển dự án này vào…', 'このプロジェクトを移動…'],
  'project_top': ['Cấp cao nhất', '最上位'],
  'project_delete_q': ['Xoá dự án "{p}"?', '「{p}」を削除しますか？'],
  'project_delete_desc': [
    'Cuộc họp và dự án con bên trong được chuyển lên dự án cha. Không cuộc họp nào bị xoá.',
    '中の会議とサブプロジェクトは親に移ります。会議は削除されません。',
  ],
  'projects_empty': [
    'Chưa có dự án. Bấm biểu tượng thư mục ở trên để tạo, tối đa 3 cấp, ví dụ Công ty › Dự án › Hạng mục.',
    'プロジェクトはまだありません。上のフォルダアイコンで作成できます（最大3階層。例: 会社 › プロジェクト › 作業項目）。',
  ],
  'move_to_project': ['Chuyển vào dự án', 'プロジェクトへ移動'],
  'moved_to': ['Đã chuyển vào {p}', '{p} に移動しました'],
  'moved_out': ['Đã chuyển về Chưa phân loại', '未分類に戻しました'],
  'search': ['Tìm kiếm', '検索'],
  'search_hint': ['Tìm trong tiêu đề, tóm tắt, bản ghi…', 'タイトル・要約・文字起こしを検索…'],
  'no_results': ['Không có cuộc họp nào phù hợp.', '該当する会議はありません。'],
  // Google Drive
  'drive_backup': ['Sao lưu & khôi phục', 'バックアップと復元'],
  'drive_section': ['Google Drive', 'Google ドライブ'],
  'drive_intro_desktop': [
    'Đồng bộ dữ liệu trên máy tính này với Google Drive của bạn: file ghi âm gốc, bản ghi lời, phân tích, báo cáo. Dùng cùng tài khoản với điện thoại thì hai máy thấy cuộc họp của nhau. App gửi thẳng lên Drive của bạn, không qua máy chủ nào khác.',
    'この PC のデータ（元の録音、文字起こし、分析、レポート）を Google ドライブと同期します。スマホと同じアカウントなら両方の会議が見られます。データはあなたのドライブに直接送られ、他のサーバーは経由しません。',
  ],
  'backup_intro': [
    'Dữ liệu được lưu trên điện thoại. Bạn có thể sao lưu ra một file ngay trên máy, không cần tài khoản nào, hoặc đồng bộ với Google Drive.',
    'データは端末に保存されます。アカウント不要で端末にファイルとしてバックアップするか、Google ドライブと同期できます。',
  ],
  'local_backup': ['Sao lưu trên điện thoại', '端末にバックアップ'],
  'local_backup_desc': [
    'Gói mọi cuộc họp (ghi âm, bản ghi, phân tích, báo cáo), dự án, người tham gia và giọng mẫu, thuật ngữ thành một file .zip. Lưu vào thư mục Download/MeetNote, hoặc chia sẻ sang thẻ nhớ, USB, máy tính, Zalo… Khôi phục được trên máy này hoặc máy mới. API key không nằm trong file.',
    '会議（録音・文字起こし・分析・レポート）、プロジェクト、参加者と声のサンプル、用語を1つの .zip にまとめます。Download/MeetNote に保存するか、SDカード・USB・PC などへ共有できます。この端末でも新しい端末でも復元できます。API キーは含まれません。',
  ],
  'backup_to_downloads': ['Sao lưu vào thư mục Download', 'Download フォルダに保存'],
  'backup_share': ['Lưu / gửi đi…', '保存・共有…'],
  'backup_working': ['Đang tạo file sao lưu', 'バックアップを作成中'],
  'backup_saved': ['Đã lưu bản sao lưu: {p}', 'バックアップを保存しました: {p}'],
  'backup_failed': ['Không tạo được bản sao lưu.', 'バックアップを作成できませんでした。'],
  'backup_last': ['Lần sao lưu gần nhất', '最終バックアップ'],
  'data_folder': ['Thư mục lưu dữ liệu', 'データの保存先'],
  'data_folder_desc': [
    'Cuộc họp, bản ghi âm, người và dự án được lưu ở đây. Nên chọn thư mục không đồng bộ OneDrive.',
    '会議・録音・人物・プロジェクトをここに保存します。OneDrive と同期しないフォルダをおすすめします。',
  ],
  'data_folder_change': ['Đổi thư mục…', 'フォルダを変更…'],
  'data_folder_busy': [
    'Đợi ghi âm và xử lý xong rồi hãy đổi thư mục.',
    '録音と処理が終わってから変更してください。',
  ],
  'data_folder_confirm': [
    'Chép dữ liệu sang {p}? Thư mục cũ vẫn được giữ nguyên. Sau đó MeetNote sẽ đóng, mở lại là dùng thư mục mới.',
    '{p} にデータをコピーしますか？元のフォルダはそのまま残ります。その後 MeetNote が終了するので、もう一度開いてください。',
  ],
  'data_folder_use_existing': [
    '{p} đã có dữ liệu MeetNote. Dùng dữ liệu ở đó? MeetNote sẽ đóng, mở lại là dùng thư mục này.',
    '{p} には MeetNote のデータがあります。それを使いますか？MeetNote が終了するので、もう一度開いてください。',
  ],
  'data_folder_copying': ['Đang chép dữ liệu…', 'データをコピー中…'],
  'data_folder_failed': [
    'Không chép được dữ liệu, vẫn dùng thư mục cũ.',
    'コピーできませんでした。元のフォルダを使い続けます。',
  ],
  'data_folder_open': ['Mở thư mục', 'フォルダを開く'],
  'continue': ['Tiếp tục', '続ける'],
  'backup_daily': ['Tự sao lưu mỗi ngày', '毎日自動バックアップ'],
  'backup_daily_desc': [
    'Khi mở app, nếu đã qua một ngày, app lưu một bản vào Download/MeetNote và giữ 3 bản mới nhất. File có ghi âm nên có thể lớn.',
    'アプリ起動時、前回から1日経っていれば Download/MeetNote に保存し、最新3件を残します。録音を含むため大きくなることがあります。',
  ],
  'restore': ['Khôi phục', '復元'],
  'restore_q': ['Khôi phục từ file sao lưu?', 'バックアップから復元しますか？'],
  'restore_desc': [
    'App thêm cuộc họp chưa có trên máy và cập nhật những cuộc họp mà bản sao lưu mới hơn. Dự án và thuật ngữ được gộp lại. Không có gì trên máy bị xoá.',
    '端末にない会議を追加し、バックアップの方が新しい会議を更新します。プロジェクトと用語は統合されます。端末のデータは削除されません。',
  ],
  'restore_done': [
    'Đã khôi phục: thêm {a}, cập nhật {u}, giữ nguyên {k} file.',
    '復元しました: 追加 {a}、更新 {u}、そのまま {k} ファイル。',
  ],
  'restore_not_backup': [
    'File này không phải bản sao lưu của MeetNote.',
    'MeetNote のバックアップファイルではありません。',
  ],
  'restore_failed': ['Không khôi phục được.', '復元できませんでした。'],
  'drive_intro': [
    'Đồng bộ tự động với Google Drive của bạn, và khôi phục khi đổi điện thoại: cài app, kết nối cùng tài khoản, mọi cuộc họp sẽ được tải về. App gửi thẳng lên Drive của bạn, không qua máy chủ nào khác.',
    'データは端末に保存されます。Google ドライブに接続すると、バックアップ・同期ができ、機種変更時も同じアカウントで接続すれば会議がすべて復元されます。データはあなたのドライブに直接送られ、他のサーバーは経由しません。',
  ],
  'drive_account': ['Tài khoản', 'アカウント'],
  'drive_connect': ['Kết nối Google Drive', 'Google ドライブに接続'],
  'drive_connect_failed': [
    'Không kết nối được Google Drive.',
    'Google ドライブに接続できませんでした。',
  ],
  'drive_not_setup': [
    'Google Drive chưa được thiết lập cho app này nên chưa kết nối được. Người build app cần tạo OAuth client trong Google Cloud (xem README, mục Cài đặt Google Drive). Mọi tính năng khác vẫn dùng bình thường, dữ liệu vẫn lưu trên điện thoại.',
    'このアプリでは Google ドライブがまだ設定されていないため接続できません。ビルド担当者が Google Cloud で OAuth クライアントを作成する必要があります（README の「Google ドライブの設定」）。他の機能は通常どおり使え、データは端末に保存されます。',
  ],
  'drive_client_needed': [
    'Để bản Windows đăng nhập được Google, cần một OAuth client loại "Desktop app" trong Google Cloud (làm một lần, miễn phí, khoảng 5 phút).',
    'Windows 版で Google にログインするには、Google Cloud に「デスクトップ アプリ」型の OAuth クライアントが必要です（1 回だけ、無料、約 5 分）。',
  ],
  'drive_client_steps': [
    '1. Mở console.cloud.google.com, chọn project đã tạo cho MeetNote (hoặc tạo mới) và bật Google Drive API.\n2. Google Auth Platform › Data access: thêm scope drive.file và drive.appdata.\n3. Google Auth Platform › Audience: bấm "Publish app" để chuyển sang In production (hai scope trên không cần Google duyệt). Nếu để Testing, Google bắt đăng nhập lại mỗi 7 ngày.\n4. Clients › Create client › loại Desktop app, đặt tên MeetNote Windows, bấm Create rồi Download JSON.\n5. Bấm nút dưới đây và chọn file JSON vừa tải.',
    '1. console.cloud.google.com で MeetNote 用のプロジェクトを選び（または作成し）、Google Drive API を有効にします。\n2. Google Auth Platform › データアクセス: drive.file と drive.appdata を追加します。\n3. Google Auth Platform › 対象: 「アプリを公開」で本番環境にします（この 2 つは審査不要）。テストのままだと 7 日ごとに再ログインが必要です。\n4. クライアント › クライアントを作成 › 種類「デスクトップ アプリ」、名前 MeetNote Windows で作成し、JSON をダウンロードします。\n5. 下のボタンでその JSON ファイルを選びます。',
  ],
  'drive_client_pick': [
    'Chọn file JSON của OAuth client',
    'OAuth クライアントの JSON を選択',
  ],
  'drive_client_bad': [
    'File này không phải OAuth client loại Desktop app của Google.',
    'このファイルは Google のデスクトップ アプリ用 OAuth クライアントではありません。',
  ],
  'drive_client_rejected': [
    'Google từ chối OAuth client này. Kiểm tra đã bật Google Drive API và client là loại Desktop app, rồi chọn lại file JSON.',
    'Google がこの OAuth クライアントを拒否しました。Google Drive API が有効で、種類がデスクトップ アプリか確認し、JSON を選び直してください。',
  ],
  'drive_disconnect': ['Ngắt kết nối', '接続を解除'],
  'drive_disconnect_desc': [
    'App ngừng đồng bộ. Dữ liệu trên điện thoại và bản sao trên Drive vẫn giữ nguyên.',
    '同期を停止します。端末とドライブのデータはそのまま残ります。',
  ],
  'drive_mode_folder': [
    'Thư mục "MeetNote" trong Drive',
    'ドライブの「MeetNote」フォルダ',
  ],
  'drive_mode_folder_desc': [
    'Bạn mở được file trên Drive, ví dụ đọc báo cáo report.md trên máy tính. App chỉ thấy file do chính app tạo.',
    'ドライブでファイルを開けます（例: PC で report.md を読む）。アプリは自分で作ったファイルにしかアクセスしません。',
  ],
  'drive_mode_hidden': ['Vùng ẩn của app trong Drive', 'ドライブ内のアプリ専用領域'],
  'drive_mode_hidden_desc': [
    'File không hiện trong Drive, chỉ app đọc được. Vẫn tính vào dung lượng Drive.',
    'ドライブには表示されず、アプリだけが読めます。容量は消費します。',
  ],
  'drive_sync_now': ['Đồng bộ ngay', '今すぐ同期'],
  'drive_syncing': ['Đang đồng bộ Google Drive', 'Google ドライブと同期中'],
  'drive_last_sync': ['Lần đồng bộ gần nhất', '最終同期'],
  'drive_error': ['Lần đồng bộ trước bị lỗi:', '前回の同期でエラー:'],
  'drive_signin_needed': [
    'Cần cho phép truy cập Drive lại. Bấm Ngắt kết nối rồi kết nối lại.',
    'ドライブへのアクセス許可が必要です。接続を解除してから再接続してください。',
  ],
  'drive_options': ['Tuỳ chọn', 'オプション'],
  'drive_auto': ['Tự đồng bộ', '自動同期'],
  'drive_auto_desc': [
    'Khi mở app và sau mỗi cuộc họp được xử lý xong.',
    'アプリ起動時と、会議の処理が終わるたびに同期します。',
  ],
  'drive_wifi': ['Chỉ tự đồng bộ khi có Wi-Fi', 'Wi-Fi 接続時のみ自動同期'],
  'drive_what': ['Những gì được sao lưu', 'バックアップ対象'],
  'drive_what_desc': [
    '• File ghi âm, bản ghi lời, kết quả phân tích và báo cáo report.md của từng cuộc họp\n• Cây dự án và cuộc họp nào thuộc dự án nào\n• Thuật ngữ, chỗ hay nghe nhầm, tên người, góp ý cho AI, nghĩa thuật ngữ\n• Hồ sơ người nói, khi app có\n\nAPI key KHÔNG được sao lưu. Trên điện thoại mới bạn cần nhập lại key.\nCuộc họp xoá trên điện thoại cũng bị xoá trên Drive. Ở chế độ thư mục, file vào Thùng rác của Drive và được giữ 30 ngày.',
    '• 各会議の録音・文字起こし・分析結果・report.md\n• プロジェクトツリーと会議の所属\n• 用語・誤認識の修正・人名・AIへのフィードバック・用語の意味\n• 話者プロフィール（対応時）\n\nAPI キーはバックアップされません。新しい端末で再入力してください。\n端末で削除した会議はドライブからも削除されます。フォルダ方式ではドライブのゴミ箱に30日間残ります。',
  ],
  'live_stt': ['Chép lời trực tiếp khi đang họp', '会議中のリアルタイム文字起こし'],
  'live_off': ['Tắt (chép sau khi ghi xong)', 'オフ（録音後に文字起こし）'],
  'live_off_desc': [
    'Ghi âm xong mới gửi cả file đi chép lời, như trước.',
    '録音後にファイル全体を文字起こしします（従来の方式）。',
  ],
  'live_gemini_desc': [
    'Dùng key Gemini. Chữ hiện ngay khi đang nói. Gemini không tách người nói khi chép trực tiếp, nên họp xong app nhóm các câu theo giọng trên điện thoại (cần tải mô hình giọng nói ở mục Người tham gia). Khoảng \$0.7/giờ (ước tính).',
    'Gemini キーを使用。話している最中に文字が表示されます。リアルタイムでは話者を分けないため、会議後に端末上で声ごとにまとめます（参加者画面で音声モデルのダウンロードが必要）。約 \$0.7/時（推定）。',
  ],
  'live_assemblyai_desc': [
    'Dùng key AssemblyAI. Có tách người nói ngay khi đang họp. Khoảng \$0.30/giờ.',
    'AssemblyAI キーを使用。会議中に話者も分けます。約 \$0.30/時。',
  ],
  'live_soniox_desc': [
    'Cần key Soniox (soniox.com). Có tách người nói, giỏi câu trộn Việt Nhật. Khoảng \$0.12/giờ.',
    'Soniox キーが必要（soniox.com）。話者分離あり、日越混在の文に強い。約 \$0.12/時。',
  ],
  'live_no_key': [
    'Chưa có key {p}: cuộc họp sẽ được chép sau khi ghi xong như trước.',
    '{p} のキーがありません。録音後に従来どおり文字起こしします。',
  ],
  'live_on': ['Đang chép trực tiếp · {p}', 'リアルタイム文字起こし中 · {p}'],
  'live_offline': [
    'Mất kết nối, vẫn đang ghi âm. Phần bị thiếu sẽ được chép sau khi họp xong.',
    '接続が切れましたが録音は続いています。抜けた部分は会議後に文字起こしします。',
  ],
  'live_waiting': [
    'Chữ sẽ hiện ở đây khi có người nói.',
    '話し始めるとここに文字が表示されます。',
  ],
  'live_notif_text': [
    'Đang ghi âm và chép lời trực tiếp. Chạm để xem.',
    '録音とリアルタイム文字起こし中。タップで表示。',
  ],
  'step_gaps': ['Đang chép bù phần bị mất kết nối…', '接続が切れた部分を文字起こし中…'],
  'notif_step': ['Bước {n}/{total}:', 'ステップ {n}/{total}:'],
  'notif_done_title': ['Báo cáo cuộc họp đã xong', '会議レポートができました'],
  'notif_done_text': [
    'Chạm để xem tóm tắt, logic và timeline.',
    'タップして要約・論理・タイムラインを表示。',
  ],
  'notif_error_title': ['Xử lý cuộc họp bị lỗi', '会議の処理でエラー'],
  'notif_retry_online': [
    'Bản ghi lời không bị mất. App sẽ tự thử lại khi có mạng.',
    '文字起こしは失われていません。ネット接続が戻ると自動で再試行します。',
  ],
  'notif_tap_retry': [
    'Bản ghi lời không bị mất. Chạm để mở và bấm Thử lại.',
    '文字起こしは失われていません。タップして「再試行」を押してください。',
  ],
  'llm_auto_switch': ['Tự chuyển AI khi lỗi', 'エラー時にAIを自動切替'],
  'llm_auto_switch_desc': [
    'Nếu AI đã chọn lỗi (hết tiền, key sai, hết lượt, quá tải), app tự thử AI khác có key theo thứ tự Gemini → OpenAI → Claude thay vì dừng. AI vừa lỗi được để cuối hàng trong 30 phút.',
    '選択したAIがエラー（残高不足・キー誤り・上限・混雑）の場合、停止せずにキーのある別のAIを Gemini → OpenAI → Claude の順に試します。エラーになったAIは30分間、最後に回します。',
  ],
  'llm_order_note': ['Thứ tự thử: {list}', '試す順番: {list}'],
  'llm_switched': [
    '{x} bị lỗi nên app đã tự chuyển sang {p}.',
    '{x}がエラーのため、{p}に自動で切り替えました。',
  ],
  'fast_report': ['Báo cáo nhanh', '高速レポート'],
  'fast_report_desc': [
    'Chia báo cáo thành 3 phần chạy cùng lúc, phần nào xong hiện trước. Tóm tắt, timeline và rà thuật ngữ dùng model nhanh; đánh giá logic vẫn dùng model chính. Gói miễn phí vẫn gửi 1 yêu cầu để tiết kiệm lượt.',
    'レポートを3つに分けて同時に作成し、できた部分から表示します。要約・タイムライン・用語確認は高速モデル、論理評価はメインモデルを使います。無料プランは回数節約のため1回のリクエストのままです。',
  ],
  'fast_models': [
    'Model nhanh (để trống = dùng model chính)',
    '高速モデル（空欄＝メインモデル）',
  ],
  'part_pending': ['Đang viết phần này…', 'この部分を作成中…'],
  'timings': ['Thời gian xử lý', '処理時間'],
  'time_transcribe': ['Chép lời', '文字起こし'],
  'time_voices': ['Nhận giọng', '声の識別'],
  'time_terms': ['Thuật ngữ', '用語'],
  'time_summary': ['Tóm tắt', '要約'],
  'time_logic': ['Logic', '論理'],
  'time_timeline': ['Timeline', 'タイムライン'],
  'time_analysis': ['Phân tích', '分析'],
  'time_total': ['Tổng', '合計'],
  'storage_full_start': [
    'Bộ nhớ máy chỉ còn đủ ghi khoảng {min} phút. Hãy xoá bớt file hoặc ảnh rồi thử lại.',
    '端末の空き容量では約{min}分しか録音できません。ファイルや写真を削除してから再試行してください。',
  ],
  'storage_low_title': ['Bộ nhớ máy sắp đầy', '端末の空き容量が少なくなっています'],
  'storage_low': [
    'Bộ nhớ chỉ đủ ghi thêm khoảng {min} phút. Khi gần đầy, app sẽ tự dừng và giữ phần đã ghi.',
    'あと約{min}分で容量がいっぱいになります。その前に録音を自動で止め、録音済みの部分を保存します。',
  ],
  'storage_stopped_title': ['Đã dừng ghi vì bộ nhớ đầy', '容量不足のため録音を停止しました'],
  'storage_stopped': [
    'Phần đã ghi được giữ lại và đang được xử lý. Hãy giải phóng bộ nhớ trước cuộc họp sau.',
    '録音済みの部分は保存され、処理を続けています。次の会議の前に空き容量を増やしてください。',
  ],
  'err_timeout': [
    'AI trả lời quá lâu nên bị hết giờ chờ. Bản ghi vẫn được giữ. Hãy bấm Thử lại, chọn chế độ Nhanh hoặc đổi mô hình.',
    'AIの応答に時間がかかりすぎてタイムアウトしました。録音は保存されています。再試行するか、「クイック」モードや別のモデルをお試しください。',
  ],
  'step_compress': ['Đang nén file ghi âm cho nhẹ…', '録音ファイルを圧縮中…'],
  'chat_app': ['Phân tích bằng app Claude / Gemini', 'Claude / Gemini アプリで分析'],
  'chat_app_hint': [
    'Đã chép lời nhắc phân tích. Hãy chọn app Claude hoặc Gemini. File bản ghi đã kèm sẵn lời nhắc; nếu app không tự phân tích, dán lời nhắc vào ô chat.',
    '分析の指示をコピーしました。Claude か Gemini アプリを選び、ファイルを添付して、必要なら指示を貼り付けてください。',
  ],
  'draft_summary': ['Tóm tắt tạm', '暫定要約'],
  'draft_summary_desc': [
    'AI ghi chú trong lúc họp, khoảng 10 phút một lần. Báo cáo đầy đủ có ngay sau khi dừng ghi.',
    '会議中に約10分ごとにAIが作成したメモです。完全なレポートは録音停止後すぐに作成されます。',
  ],
  'live_notes': ['Ghi chú dần trong lúc họp', '会議中に少しずつメモ'],
  'live_notes_desc': [
    'Khi chép lời trực tiếp, cứ ~10 phút model nhanh rà thuật ngữ, tên người và ghi tóm tắt tạm. Họp xong chỉ còn đoạn cuối phải rà. Khoảng 6 yêu cầu mỗi giờ; chỉ ở gói trả phí.',
    'リアルタイム文字起こし中、約10分ごとに高速モデルが用語・人名を確認し暫定要約を作成します。会議後は最後の部分だけ確認します。1時間に約6リクエスト。有料プランのみ。',
  ],
  'analyse_when': ['Phân tích khi nào', '分析のタイミング'],
  'analyse_live': ['Dần dần trong lúc họp (mỗi ~10 phút)', '会議中に少しずつ（約10分ごと）'],
  'analyse_after': ['Sau khi họp xong', '会議の後'],
  'analyse_after_desc': [
    'Không gửi gì cho AI trong lúc họp. Bấm dừng ghi rồi app mới rà thuật ngữ cả buổi và viết báo cáo, chậm hơn một chút nhưng không tốn yêu cầu trong lúc họp.',
    '会議中はAIに何も送りません。録音停止後に全体の用語確認とレポート作成を行います。少し遅くなりますが、会議中のリクエストはありません。',
  ],
  'analyse_live_needs': [
    'Cần bật "Chép lời trực tiếp" ở trên thì mới phân tích được trong lúc họp; nếu đang tắt, app sẽ phân tích sau khi họp xong.',
    '会議中の分析には上の「リアルタイム文字起こし」が必要です。オフの場合は会議後に分析します。',
  ],
  'step_overview': ['Đang nắm bức tranh toàn cảnh cuộc họp…', '会議の全体像を把握中…'],
  'time_overview': ['Toàn cảnh', '全体像'],
  'overview': ['Bức tranh toàn cảnh', '全体像'],
  'overview_goal': ['Mục đích', '目的'],
  'overview_flow': ['Diễn biến', '流れ'],
  'overview_outcome': ['Kết quả', '結果'],
  'overview_conclusions': ['Kết luận chính', '主な結論'],
  'decision_changed': ['Đã thay đổi trong cuộc họp', '会議中に変更'],
  'decision_tentative': ['Tạm thời', '暫定'],
  'step_condense': ['Bản ghi quá dài: đang ghi chú từng phần…', 'パートごとにメモ作成中…'],
  'bug_report': ['Gửi báo lỗi', '不具合を報告'],
  'bug_report_desc': [
    'Gom nhật ký lỗi, phiên bản, máy, các bước xử lý và AI đã dùng vào một file (không có key, âm thanh hay nội dung họp), lưu vào Download/MeetNote rồi mở bảng chia sẻ để bạn gửi đi. App không tự gửi đi đâu.',
    'エラーログ・バージョン・端末・処理の各ステップ・使ったAIを1つのファイルにまとめ（キー・音声・会議内容は含みません）、Download/MeetNote に保存して共有画面を開きます。アプリが自動で送信することはありません。',
  ],
  'bug_saved': ['Đã lưu báo lỗi: {path}', '不具合レポートを保存しました: {path}'],
  // Transcript feedback
  'tf_question': ['Bản chép lời này có đúng không?', 'この文字起こしは正確ですか？'],
  'tf_good': ['Đúng', '正確'],
  'tf_bad': ['Có lỗi', '誤りあり'],
  'tf_report': ['Báo lỗi', '不具合を報告'],
  'tf_thanks': ['Cảm ơn bạn đã đánh giá!', '評価ありがとうございます！'],
  'tf_title': ['Báo lỗi chép lời', '文字起こしの不具合を報告'],
  'tf_kind_invented': ['AI bịa lời không ai nói', 'AIが話していない内容を作った'],
  'tf_kind_missed': ['Thiếu lời / nghe sót', '発話の抜け・聞き漏れ'],
  'tf_kind_words': ['Sai từ', '単語の誤り'],
  'tf_kind_speaker': ['Sai người nói', '話者の誤り'],
  'tf_kind_other': ['Lỗi khác', 'その他'],
  'tf_note': ['Mô tả thêm (không bắt buộc)', '詳細（任意）'],
  'tf_with_text': [
    'Kèm nội dung chép lời (có nội dung cuộc họp)',
    '文字起こしの内容を添付（会議内容を含みます）',
  ],
  'tf_send': ['Lưu và chia sẻ', '保存して共有'],
  'tf_desc': [
    'App lưu báo cáo vào máy (không có key hay file âm thanh) rồi mở bảng chia sẻ để bạn gửi qua email, Zalo... App không tự gửi đi đâu.',
    'レポートを端末に保存し（キーや音声ファイルは含みません）、共有画面を開きます。アプリが自動で送信することはありません。',
  ],
  'step_saving': ['Đang lưu bản ghi…', '録音を保存中…'],
  'stopped_processing': [
    'Đã lưu cuộc họp. Đang phân tích ở nền, bạn cứ làm việc khác, xong sẽ báo ngay.',
    '会議を保存しました。バックグラウンドで分析中です。ほかの作業をどうぞ、終わったらお知らせします。',
  ],
  'stopped_saved': ['Đã lưu cuộc họp.', '会議を保存しました。'],
  'processing_background': [
    'Chạy ở nền: bạn có thể rời màn hình này, xong sẽ báo.',
    'バックグラウンドで処理中：この画面を離れても大丈夫です。終わったらお知らせします。',
  ],
  'toast_done': ['Báo cáo cuộc họp đã xong.', '会議レポートができました。'],
  'toast_failed': ['Chưa phân tích xong:', '分析できませんでした：'],
  'view': ['Xem', '見る'],
  'new_badge': ['Mới', '新着'],
};
