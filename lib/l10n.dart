import 'l10n_en.dart';
import 'settings.dart';

/// Interface strings in Vietnamese, Japanese and English.
/// English lives in l10n_en.dart; a key missing there falls back to Vietnamese.
String t(String key) {
  final lang = Settings.instance.effectiveUiLang;
  if (lang == 'en') {
    final en = enStrings[key];
    if (en != null) return en;
  }
  return (_strings[key]?[lang == 'ja' ? 1 : 0]) ?? key;
}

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
    'Không nhận diện được lời nói trong file.',
    '音声から発話を認識できませんでした。',
  ],
  // Settings screen
  'ui_lang': ['Ngôn ngữ giao diện', '表示言語'],
  'meeting_lang': ['Ngôn ngữ cuộc họp', '会議の言語'],
  'lang_auto': ['Tự động / trộn Việt-Nhật', '自動 / 日越混在'],
  'lang_vi': ['Tiếng Việt', 'ベトナム語'],
  'lang_ja': ['Tiếng Nhật', '日本語'],
  'lang_en': ['Tiếng Anh', '英語'],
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
  'auto_process': ['Tự xử lý sau khi ghi âm', '録音後に自動で処理'],
  'auto_process_desc': [
    'Tắt nếu muốn tự chọn chế độ trước khi phân tích.',
    '分析前にモードを選びたい場合はオフ。',
  ],
  'recommendations': ['Đề xuất', '提言'],
  'choose_mode': ['Chọn chế độ phân tích', '分析モードを選択'],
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
  'about_text': [
    'Ghi âm, chép lời, tách người nói, tổng hợp và đánh giá logic cuộc họp tiếng Việt và tiếng Nhật.',
    'ベトナム語・日本語の会議を録音し、文字起こし・話者分離・要約・論理評価を行います。',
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
  'drive_android_only': [
    'Đồng bộ Google Drive hiện chỉ có trên điện thoại Android. Trên máy tính, hãy dùng sao lưu ra file ở trên.',
    'Google ドライブ同期は現在 Android 版のみです。PC では上のファイルバックアップをご利用ください。',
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
  'drive_desktop_later': [
    'Bản Windows chưa kết nối được Google Drive (Google cần một loại đăng nhập riêng cho máy tính, sẽ thêm sau). Hiện tại dữ liệu trên máy tính nằm trong thư mục Tài liệu › MeetNote.',
    'Windows 版はまだ Google ドライブに接続できません（パソコン用の別のログイン方式が必要で、後日追加します）。現在、パソコンのデータは「ドキュメント › MeetNote」フォルダーにあります。',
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
};
