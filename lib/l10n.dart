import 'settings.dart';

/// Interface strings in Vietnamese and Japanese.
String t(String key) {
  final lang = Settings.instance.uiLang;
  return (_strings[key]?[lang == 'ja' ? 1 : 0]) ?? key;
}

const Map<String, List<String>> _strings = {
  'app_title': ['Ghi chú cuộc họp', '会議ノート'],
  'meetings': ['Cuộc họp', '会議'],
  'no_meetings': [
    'Chưa có cuộc họp nào.\nBấm nút ghi âm để bắt đầu.',
    'まだ会議がありません。\n録音ボタンで開始します。'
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
    '会議を録音しています。タップして開く。'
  ],
  'mic_denied': [
    'Cần quyền micro để ghi âm.',
    '録音にはマイクの許可が必要です。'
  ],
  'keep_screen': [
    'Có thể tắt màn hình, app vẫn ghi âm.',
    '画面を消しても録音は続きます。'
  ],
  'status_recorded': ['Chưa xử lý', '未処理'],
  'status_transcribing': ['Đang nhận diện giọng nói', '文字起こし中'],
  'status_analyzing': ['Đang tổng hợp', '分析中'],
  'status_done': ['Hoàn tất', '完了'],
  'status_error': ['Lỗi', 'エラー'],
  'step_upload': ['Đang tải âm thanh lên…', '音声をアップロード中…'],
  'step_transcribe': ['Đang nhận diện giọng nói…', '文字起こし中…'],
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
  'not_analyzed': [
    'Chưa có kết quả tổng hợp.',
    'まだ分析結果がありません。'
  ],
  'process_now': ['Xử lý ngay', '今すぐ処理'],
  'retry': ['Thử lại', '再試行'],
  'reanalyze': ['Phân tích lại', '再分析'],
  'retranscribe': ['Nhận diện lại giọng nói', '文字起こしをやり直す'],
  'rename_speakers': ['Đặt tên người nói', '話者の名前を設定'],
  'rename': ['Đổi tên cuộc họp', '会議名を変更'],
  'share': ['Chia sẻ báo cáo', 'レポートを共有'],
  'delete': ['Xoá', '削除'],
  'delete_confirm': [
    'Xoá cuộc họp này và file ghi âm?',
    'この会議と音声ファイルを削除しますか？'
  ],
  'cancel': ['Huỷ', 'キャンセル'],
  'save': ['Lưu', '保存'],
  'ok': ['OK', 'OK'],
  'speaker': ['Người nói', '話者'],
  'missing_stt_key': [
    'Chưa nhập API key cho dịch vụ nhận diện giọng nói. Vào Cài đặt.',
    '文字起こしサービスのAPIキーが未設定です。設定を開いてください。'
  ],
  'missing_llm_key': [
    'Chưa nhập API key cho AI tổng hợp. Vào Cài đặt.',
    '要約AIのAPIキーが未設定です。設定を開いてください。'
  ],
  'no_speech': [
    'Không nhận diện được lời nói trong file.',
    '音声から発話を認識できませんでした。'
  ],
  // Settings screen
  'ui_lang': ['Ngôn ngữ giao diện', '表示言語'],
  'meeting_lang': ['Ngôn ngữ cuộc họp', '会議の言語'],
  'lang_auto': ['Tự động / trộn Việt-Nhật', '自動 / 日越混在'],
  'lang_vi': ['Tiếng Việt', 'ベトナム語'],
  'lang_ja': ['Tiếng Nhật', '日本語'],
  'output_lang': ['Ngôn ngữ báo cáo', 'レポートの言語'],
  'lang_both': ['Song ngữ Việt + Nhật', 'ベトナム語＋日本語'],
  'stt_provider': ['Nhận diện giọng nói', '文字起こし'],
  'llm_provider': ['AI tổng hợp & đánh giá logic', '要約・論理分析AI'],
  'api_keys': ['API key (lưu mã hoá trên máy)', 'APIキー（端末内に暗号化保存）'],
  'models': ['Model (để trống = mặc định)', 'モデル（空欄＝既定）'],
  'glossary': ['Ngữ cảnh / thuật ngữ', '背景・用語集'],
  'glossary_hint': [
    'Tên công ty, dự án, người tham gia… giúp AI hiểu đúng',
    '会社名・プロジェクト名・参加者など'
  ],
  'key_saved': ['Đã lưu', '保存しました'],
  'stt_assemblyai_note': [
    'AssemblyAI: tách người nói tốt, hỗ trợ trộn Việt-Nhật.',
    'AssemblyAI：話者分離に強く、日越混在に対応。'
  ],
  'stt_gemini_note': [
    'Gemini: một key dùng cho cả nhận diện và tổng hợp.',
    'Gemini：1つのキーで文字起こしと要約の両方。'
  ],
  'imported': ['Đã nhập file', '読み込みました'],
  'analysis_section': ['Phân tích', '分析'],
  'analysis_mode': ['Chế độ phân tích', '分析モード'],
  'mode_quick': ['Nhanh', 'クイック'],
  'mode_deep': ['Sâu', '詳細'],
  'mode_expert': ['Chuyên sâu', 'エキスパート'],
  'mode_quick_desc': [
    'Tóm tắt ngắn, vài luận điểm chính. Nhanh và rẻ nhất.',
    '短い要約と主要な主張のみ。最速・最安。'
  ],
  'mode_deep_desc': [
    'Đầy đủ: mọi luận điểm, mâu thuẫn, lỗi lập luận, timeline chi tiết.',
    '標準：すべての主張・矛盾・誤謬と詳細なタイムライン。'
  ],
  'mode_expert_desc': [
    'Như chuyên gia: kiểm tra căn cứ–lập luận–phản biện, giả định ẩn, rủi ro, đề xuất. Chậm và tốn hơn.',
    '専門家レベル：根拠・論拠・反論、隠れた前提、リスク、提言。時間と費用が増えます。'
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
    '分析前にモードを選びたい場合はオフ。'
  ],
  'recommendations': ['Đề xuất', '提言'],
  'choose_mode': ['Chọn chế độ phân tích', '分析モードを選択'],
  'speaker_names_hint': [
    'Đặt tên thật cho từng người nói. Sau đó bấm Phân tích lại để AI dùng tên này.',
    '各話者に名前を付けます。その後「再分析」でAIに反映されます。'
  ],
};
