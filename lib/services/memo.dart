/// The meeting record in tables: a document anyone can send after any
/// meeting (team, client, partner, school, family...): a block with when,
/// where, why and who; a short conclusion; then decisions, what changed
/// against the previous version, who is involved and their roles, what
/// each party takes on and its limits, what was agreed, risks and open
/// questions, a checklist of what is still open (priority, owner,
/// deadline), the next meeting and a sign-off table for the printed copy.
/// Points carry the transcript line they come from.
/// Nothing in it is tied to a kind of meeting or a number of parties: the
/// model fills only what the meeting talked about.
///
/// It is made on request with one AI call and kept in the meeting's
/// analysis under 'memo', so it is not paid for again and it syncs with the
/// meeting. Running the analysis again drops it (it would no longer match).
library;

import 'dart:convert';

import 'package:archive/archive.dart';

import '../models.dart';
import '../projects.dart';
import '../settings.dart';
import '../languages.dart';
import 'condense.dart' show contextLimit;
import 'export.dart' show meetingMarkdown;
import 'llm.dart';
import 'prompts.dart' show transcriptForPrompt;

String _s(Object? v) => v == null ? '' : '$v'.trim();
List _list(Object? v) => v is List ? v : const [];

Map<String, dynamic> _str() => {'type': 'string'};
Map<String, dynamic> _obj(Map<String, dynamic> p) => {
  'type': 'object',
  'properties': p,
  'required': p.keys.toList(),
  'additionalProperties': false,
};
Map<String, dynamic> _int() => {'type': 'integer'};
Map<String, dynamic> _arr(Map<String, dynamic> item) => {
  'type': 'array',
  'items': item,
};

/// The memo's shape (all keys required, as Claude structured outputs needs).
/// seg is the transcript line (1-based) a point comes from, 0 when none.
final Map<String, dynamic> memoSchema = _obj({
  'title': _str(),
  'info': _obj({
    'place': _str(),
    'purpose': _str(),
    'attendees': _str(),
    'absent': _str(),
    'recorder': _str(),
  }),
  'conclusion': _str(),
  'decisions': _arr(_obj({'text': _str(), 'by': _str(), 'seg': _int()})),
  'changes': _arr(
    _obj({'item': _str(), 'before': _str(), 'after': _str(), 'seg': _int()}),
  ),
  'parties': _arr(_obj({'group': _str(), 'name': _str(), 'role': _str()})),
  'abilities': _arr(_obj({'party': _str(), 'can': _str(), 'cannot': _str()})),
  'rules': _arr(_obj({'topic': _str(), 'text': _str(), 'seg': _int()})),
  'risks': _arr(
    _obj({
      'kind': {
        'type': 'string',
        'enum': ['risk', 'question'],
      },
      'text': _str(),
      'seg': _int(),
    }),
  ),
  'todo': _arr(
    _obj({
      'priority': {
        'type': 'string',
        'enum': ['high', 'medium', 'low'],
      },
      'task': _str(),
      'owner': _str(),
      'due': _str(),
      'seg': _int(),
    }),
  ),
  'next_meeting': _str(),
});

const memoSchemaHint = """
Reply with one JSON object only:
{"title":"","info":{"place":"","purpose":"","attendees":"","absent":"","recorder":""},"conclusion":"","decisions":[{"text":"","by":"","seg":0}],"changes":[{"item":"","before":"","after":"","seg":0}],"parties":[{"group":"","name":"","role":""}],"abilities":[{"party":"","can":"","cannot":""}],"rules":[{"topic":"","text":"","seg":0}],"risks":[{"kind":"risk","text":"","seg":0}],"todo":[{"priority":"high","task":"","owner":"","due":"","seg":0}],"next_meeting":""}""";

String memoSystemPrompt(String outputLang, {required bool hasPrevious}) {
  final pair = writtenPair(outputLang);
  final lang = pair != null
      ? 'Write every text value in ${pair.$1}, then " / ", then the same text in ${pair.$2}.'
      : 'Write every text value in ${writtenName(outputLang)}.';
  final before = hasPrevious
      ? 'The user gave the PREVIOUS VERSION of this document. "before" is what it said about the item (or "—" when it said nothing); "after" is how this meeting changed, settled or added to it. List every item the meeting changed or added; leave out items it did not touch.'
      : 'There is no previous version. "before" is how things stood before this meeting as people in it describe it ("—" when nobody said); "after" is what this meeting changed, settled or added.';
  return """
You turn a meeting of any kind (team, project, client, partner, supplier, interview, school, community, family...) into a meeting record that people can send around and print afterwards: short, factual, every line something a reader can act on. The transcript may be in any language or a mix; every line starts with [#N time], where N is the line number. $lang
Keep names of people and organisations, reference numbers, amounts, percentages and dates exactly as spoken. Use only what the meeting (and the previous version, when given) says; never invent a party, number, owner or deadline. When something was said to be unconfirmed, add "(to be confirmed)" in the document's language.
seg, wherever it appears, is the line number N where the point is said or settled; 0 when it comes only from the previous version.
- title: the subject of the meeting and the meeting date, for example "Website redesign plan (2026-12-18 meeting)". Use the names the meeting uses.
- info: place (room, city, or "online" and the tool) when said; purpose in one sentence; attendees: the people or parties who took part, comma-separated, with their organisation or role when known (use the speaker names given); absent: people said to be missing; recorder: who takes the minutes when said. "" for anything not known.
- conclusion: 1-3 sentences with the bottom line: what happens first, what was postponed or left open.
- decisions: each decision taken in the meeting, one per item, worded so it stands alone; by is who decided or agreed ("" when unclear).
- changes: $before item is a short label for the thing that changed (scope, plan, budget, schedule, owner, process, ...).
- parties: everyone involved, as many rows as there are: organisations, teams, roles or individuals, whichever level the meeting talks at. group is the side or category they belong to (for example the company, the team, "client side", "internal"); name is the party; role is what it does and how it connects to the others. When the meeting describes how something moves between parties (money, goods, information, approvals, people), add a row for it with group naming the flow and name like "A → B → C". Leave the list empty when the meeting has only one party and no roles to tell apart.
- abilities: for each party that took on something or has limits (and "All" for shared points): can is what it will do, may do or is responsible for; cannot is what it will not do, may not do, or must watch out for.
- rules: what was agreed for how things will work from now on (criteria, process, schedule, targets, communication, ...), one topic each. Do not repeat the decisions.
- risks: kind risk for a danger, dependency or concern raised; kind question for a question raised and not answered.
- todo: every task still to do: documents to send or sign, things to check, follow-ups. priority high when it blocks progress or has a near deadline; owner is the party or person; due is the deadline as said ("ASAP", a date, "before X"), or "" when none was said.
- next_meeting: date, time, place and topic of the next meeting when said, else "".
Leave a list empty when the meeting has nothing for it.""";
}

/// Plain text of a previous version the user picked: a Word file (.docx),
/// or any text file. Table cells are joined with " | ".
String previousVersionText(List<int> bytes, String name) {
  if (name.toLowerCase().endsWith('.docx')) {
    try {
      final zip = ZipDecoder().decodeBytes(bytes);
      final doc = zip.findFile('word/document.xml');
      if (doc == null) return '';
      final xml = utf8.decode(doc.content as List<int>, allowMalformed: true);
      final text = xml
          // A cell's last paragraph ends the cell, not the line.
          .replaceAll(RegExp(r'</w:p>\s*</w:tc>'), '</w:tc>')
          .replaceAll(RegExp(r'</w:tc>'), ' | ')
          .replaceAll(RegExp(r'</w:p>|</w:tr>|<w:br/>'), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&apos;', "'")
          .replaceAll('&amp;', '&')
          .replaceAll(RegExp(r'\n\s*\n+'), '\n');
      return [
        for (final l in text.split('\n'))
          l.replaceAll(RegExp(r'\s*\|\s*$'), '').trim(),
      ].where((l) => l.isNotEmpty).join('\n');
    } catch (_) {
      return '';
    }
  }
  return utf8.decode(bytes, allowMalformed: true).trim();
}

/// The memo saved for [m], or null.
Map<String, dynamic>? memoOf(Meeting m) {
  final v = m.analysis?['memo'];
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

/// The newest memo made for an earlier meeting in the same project as [m],
/// as Markdown, to use as the previous version; null when there is none.
({Meeting meeting, String text})? previousMemo(
  Meeting m,
  List<Meeting> all,
  ProjectTree tree,
) {
  final project = tree.projectOf(m.id);
  if (project == null) return null;
  final earlier = [
    for (final o in all)
      if (o.id != m.id &&
          o.createdAt.isBefore(m.createdAt) &&
          tree.projectOf(o.id) == project &&
          memoOf(o) != null)
        o,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  if (earlier.isEmpty) return null;
  return (
    meeting: earlier.first,
    text: memoMarkdown(memoOf(earlier.first)!, outputLang: 'en'),
  );
}

/// Makes the memo for [m]. [previous] is the text of the previous version
/// ('' for none). Long meetings send the report instead of the transcript.
/// The date and length come from the recording, not from the model, and
/// line numbers outside the transcript are dropped.
Future<Map<String, dynamic>> makeMemo(
  Analyzer analyzer,
  Meeting m, {
  required String outputLang,
  required List<String> chain,
  String previous = '',
  String glossary = '',
}) async {
  var source = transcriptForPrompt(m, glossary: glossary);
  if (source.length > contextLimit(chain) * 0.8 && m.analysis != null) {
    source =
        'MEETING REPORT (the transcript is too long to send):\n'
        '${meetingMarkdown(m)}';
  }
  final prev = previous.trim();
  final r = await analyzer.requestJson(
    system: memoSystemPrompt(outputLang, hasPrevious: prev.isNotEmpty),
    user: source,
    task: prev.isEmpty
        ? 'Write the meeting record for this meeting.'
        : 'PREVIOUS VERSION OF THE DOCUMENT:\n$prev\n\n'
              'Write the updated meeting record for this meeting.',
    schema: memoSchema,
    hint: memoSchemaHint,
    mode: 'deep',
  );
  final memo = <String, dynamic>{...r};
  for (final k in memoLists) {
    memo[k] = [
      for (final x in _list(r[k]))
        if (x is Map)
          {
            for (final e in x.entries)
              if (e.key != 'seg' || _segOk(e.value, m.segments.length))
                '${e.key}': e.value,
          },
    ];
  }
  final info = r['info'] is Map
      ? Map<String, dynamic>.from(r['info'] as Map)
      : <String, dynamic>{};
  final at = m.createdAt.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  info['date'] =
      '${at.year}-${two(at.month)}-${two(at.day)} '
      '${two(at.hour)}:${two(at.minute)} (${fmtTime(m.durationSec)})';
  return {
    ...memo,
    'info': info,
    'lang': outputLang,
    'made': DateTime.now().toIso8601String(),
    if (prev.isNotEmpty) 'fromPrevious': true,
  };
}

bool _segOk(Object? v, int lines) => v is num && v >= 1 && v <= lines;

/// The memo's lists, in the order they are shown.
const memoLists = [
  'decisions',
  'changes',
  'parties',
  'abilities',
  'rules',
  'risks',
  'todo',
];

/// Labels in the memo's own language (not the app's).
const _labels = <String, Map<String, String>>{
  'vi': {
    'conclusion': 'Kết luận',
    'info': 'Thông tin cuộc họp',
    'date': 'Ngày giờ',
    'place': 'Địa điểm',
    'purpose': 'Mục đích',
    'attendees': 'Tham dự',
    'absent': 'Vắng mặt',
    'recorder': 'Người ghi',
    'decisions': 'Quyết định',
    'decisions_cols': 'Quyết định|Người quyết định',
    'changes': 'Những gì thay đổi sau cuộc họp',
    'changes_cols': 'Hạng mục|Trước đây|Sau cuộc họp',
    'parties': 'Các bên liên quan và vai trò',
    'parties_cols': 'Nhóm|Bên liên quan|Vai trò / liên hệ',
    'abilities': 'Trách nhiệm và giới hạn của từng bên',
    'abilities_cols': 'Bên|Sẽ làm / được làm|Không làm / cần lưu ý',
    'rules': 'Những điều đã thống nhất',
    'risks': 'Rủi ro và câu hỏi còn bỏ ngỏ',
    'risk': 'Rủi ro',
    'question': 'Câu hỏi',
    'todo': 'Việc cần làm — checklist',
    'todo_cols': '☐|Ưu tiên|Việc cần làm|Phụ trách|Hạn',
    'prio': 'Cao|Trung bình|Thấp',
    'next_meeting': 'Cuộc họp tiếp theo',
    'signoff': 'Xác nhận',
    'signoff_cols': 'Bên / chức vụ|Họ tên|Chữ ký|Ngày',
    'line': 'dòng',
  },
  'ja': {
    'conclusion': '結論',
    'info': '会議情報',
    'date': '日時',
    'place': '場所',
    'purpose': '目的',
    'attendees': '出席者',
    'absent': '欠席者',
    'recorder': '記録者',
    'decisions': '決定事項',
    'decisions_cols': '決定事項|決定者',
    'changes': '会議で変わったこと',
    'changes_cols': '項目|以前|会議後',
    'parties': '関係者と役割',
    'parties_cols': '区分|関係者|役割・関係',
    'abilities': '関係者別の担当と制約',
    'abilities_cols': '関係者|行うこと・できること|行わないこと・注意',
    'rules': '合意事項',
    'risks': 'リスク・未解決の質問',
    'risk': 'リスク',
    'question': '質問',
    'todo': 'やること — チェックリスト',
    'todo_cols': '☐|優先度|やること|担当|期限',
    'prio': '高|中|低',
    'next_meeting': '次回の会議',
    'signoff': '確認',
    'signoff_cols': '所属・役職|氏名|署名|日付',
    'line': '行',
  },
  'en': {
    'conclusion': 'Conclusion',
    'info': 'Meeting details',
    'date': 'Date',
    'place': 'Place',
    'purpose': 'Purpose',
    'attendees': 'Attendees',
    'absent': 'Absent',
    'recorder': 'Minutes by',
    'decisions': 'Decisions',
    'decisions_cols': 'Decision|Decided by',
    'changes': 'What the meeting changed',
    'changes_cols': 'Item|Before|After the meeting',
    'parties': 'Who is involved and their roles',
    'parties_cols': 'Group|Party|Role / links',
    'abilities': 'What each party takes on and its limits',
    'abilities_cols': 'Party|Will do / may do|Will not do / watch out',
    'rules': 'What was agreed',
    'risks': 'Risks and open questions',
    'risk': 'Risk',
    'question': 'Question',
    'todo': 'To do — checklist',
    'todo_cols': '☐|Priority|To do|Owner|Due',
    'prio': 'High|Medium|Low',
    'next_meeting': 'Next meeting',
    'signoff': 'Sign-off',
    'signoff_cols': 'Party / role|Name|Signature|Date',
    'line': 'line',
  },
  'ko': {
    'conclusion': '결론',
    'info': '회의 정보',
    'date': '일시',
    'place': '장소',
    'purpose': '목적',
    'attendees': '참석자',
    'absent': '불참자',
    'recorder': '작성자',
    'decisions': '결정 사항',
    'decisions_cols': '결정 사항|결정자',
    'changes': '회의로 바뀐 점',
    'changes_cols': '항목|이전|회의 후',
    'parties': '관계자와 역할',
    'parties_cols': '구분|관계자|역할 / 관계',
    'abilities': '관계자별 담당과 한계',
    'abilities_cols': '관계자|할 일 / 할 수 있는 일|하지 않는 일 / 주의',
    'rules': '합의 사항',
    'risks': '위험 및 미해결 질문',
    'risk': '위험',
    'question': '질문',
    'todo': '할 일 — 체크리스트',
    'todo_cols': '☐|우선순위|할 일|담당|기한',
    'prio': '높음|보통|낮음',
    'next_meeting': '다음 회의',
    'signoff': '확인',
    'signoff_cols': '소속 / 직위|이름|서명|날짜',
    'line': '행',
  },
  'zh': {
    'conclusion': '結論',
    'info': '會議資訊',
    'date': '日期時間',
    'place': '地點',
    'purpose': '目的',
    'attendees': '出席者',
    'absent': '缺席者',
    'recorder': '記錄人',
    'decisions': '決定事項',
    'decisions_cols': '決定事項|決定者',
    'changes': '會議帶來的變更',
    'changes_cols': '項目|之前|會議後',
    'parties': '相關方與角色',
    'parties_cols': '類別|相關方|角色 / 關係',
    'abilities': '各方職責與限制',
    'abilities_cols': '相關方|負責 / 可做|不做 / 注意',
    'rules': '已達成的共識',
    'risks': '風險與待解問題',
    'risk': '風險',
    'question': '問題',
    'todo': '待辦事項 — 檢查清單',
    'todo_cols': '☐|優先|待辦事項|負責人|期限',
    'prio': '高|中|低',
    'next_meeting': '下次會議',
    'signoff': '確認',
    'signoff_cols': '單位 / 職稱|姓名|簽名|日期',
    'line': '行',
  },
  'de': {
    'conclusion': 'Ergebnis',
    'info': 'Besprechungsdaten',
    'date': 'Datum',
    'place': 'Ort',
    'purpose': 'Zweck',
    'attendees': 'Teilnehmende',
    'absent': 'Abwesend',
    'recorder': 'Protokoll',
    'decisions': 'Entscheidungen',
    'decisions_cols': 'Entscheidung|Entschieden von',
    'changes': 'Was sich durch das Meeting ändert',
    'changes_cols': 'Punkt|Vorher|Nach dem Meeting',
    'parties': 'Beteiligte und ihre Rollen',
    'parties_cols': 'Gruppe|Beteiligte|Rolle / Bezug',
    'abilities': 'Aufgaben und Grenzen der Beteiligten',
    'abilities_cols': 'Beteiligte|Übernimmt / darf|Übernimmt nicht / Hinweis',
    'rules': 'Vereinbarungen',
    'risks': 'Risiken und offene Fragen',
    'risk': 'Risiko',
    'question': 'Frage',
    'todo': 'Aufgaben — Checkliste',
    'todo_cols': '☐|Priorität|Aufgabe|Verantwortlich|Frist',
    'prio': 'Hoch|Mittel|Niedrig',
    'next_meeting': 'Nächstes Meeting',
    'signoff': 'Bestätigung',
    'signoff_cols': 'Partei / Funktion|Name|Unterschrift|Datum',
    'line': 'Zeile',
  },
  'es': {
    'conclusion': 'Conclusión',
    'info': 'Datos de la reunión',
    'date': 'Fecha',
    'place': 'Lugar',
    'purpose': 'Objetivo',
    'attendees': 'Asistentes',
    'absent': 'Ausentes',
    'recorder': 'Redactado por',
    'decisions': 'Decisiones',
    'decisions_cols': 'Decisión|Decidido por',
    'changes': 'Qué cambió con la reunión',
    'changes_cols': 'Punto|Antes|Después de la reunión',
    'parties': 'Partes implicadas y sus funciones',
    'parties_cols': 'Grupo|Parte|Función / relación',
    'abilities': 'Responsabilidades y límites de cada parte',
    'abilities_cols': 'Parte|Hará / puede hacer|No hará / atención',
    'rules': 'Acuerdos',
    'risks': 'Riesgos y preguntas abiertas',
    'risk': 'Riesgo',
    'question': 'Pregunta',
    'todo': 'Tareas — lista de control',
    'todo_cols': '☐|Prioridad|Tarea|Responsable|Plazo',
    'prio': 'Alta|Media|Baja',
    'next_meeting': 'Próxima reunión',
    'signoff': 'Conformidad',
    'signoff_cols': 'Parte / cargo|Nombre|Firma|Fecha',
    'line': 'línea',
  },
  'pt': {
    'conclusion': 'Conclusão',
    'info': 'Dados da reunião',
    'date': 'Data',
    'place': 'Local',
    'purpose': 'Objetivo',
    'attendees': 'Participantes',
    'absent': 'Ausentes',
    'recorder': 'Redigido por',
    'decisions': 'Decisões',
    'decisions_cols': 'Decisão|Decidido por',
    'changes': 'O que mudou com a reunião',
    'changes_cols': 'Item|Antes|Depois da reunião',
    'parties': 'Partes envolvidas e seus papéis',
    'parties_cols': 'Grupo|Parte|Papel / relação',
    'abilities': 'Responsabilidades e limites de cada parte',
    'abilities_cols': 'Parte|Fará / pode fazer|Não fará / atenção',
    'rules': 'Acordos',
    'risks': 'Riscos e perguntas em aberto',
    'risk': 'Risco',
    'question': 'Pergunta',
    'todo': 'Tarefas — checklist',
    'todo_cols': '☐|Prioridade|Tarefa|Responsável|Prazo',
    'prio': 'Alta|Média|Baixa',
    'next_meeting': 'Próxima reunião',
    'signoff': 'Confirmação',
    'signoff_cols': 'Parte / cargo|Nome|Assinatura|Data',
    'line': 'linha',
  },
  'fr': {
    'conclusion': 'Conclusion',
    'info': 'Informations sur la réunion',
    'date': 'Date',
    'place': 'Lieu',
    'purpose': 'Objectif',
    'attendees': 'Présents',
    'absent': 'Absents',
    'recorder': 'Rédigé par',
    'decisions': 'Décisions',
    'decisions_cols': 'Décision|Décidé par',
    'changes': 'Ce que la réunion a changé',
    'changes_cols': 'Point|Avant|Après la réunion',
    'parties': 'Parties concernées et leurs rôles',
    'parties_cols': 'Groupe|Partie|Rôle / lien',
    'abilities': 'Responsabilités et limites de chaque partie',
    'abilities_cols': 'Partie|Fera / peut faire|Ne fera pas / attention',
    'rules': 'Accords',
    'risks': 'Risques et questions ouvertes',
    'risk': 'Risque',
    'question': 'Question',
    'todo': 'Tâches — liste de contrôle',
    'todo_cols': '☐|Priorité|Tâche|Responsable|Échéance',
    'prio': 'Haute|Moyenne|Basse',
    'next_meeting': 'Prochaine réunion',
    'signoff': 'Validation',
    'signoff_cols': 'Partie / fonction|Nom|Signature|Date',
    'line': 'ligne',
  },
  'it': {
    'conclusion': 'Conclusione',
    'info': 'Dati della riunione',
    'date': 'Data',
    'place': 'Luogo',
    'purpose': 'Obiettivo',
    'attendees': 'Presenti',
    'absent': 'Assenti',
    'recorder': 'Redatto da',
    'decisions': 'Decisioni',
    'decisions_cols': 'Decisione|Decisa da',
    'changes': 'Che cosa è cambiato con la riunione',
    'changes_cols': 'Punto|Prima|Dopo la riunione',
    'parties': 'Parti coinvolte e i loro ruoli',
    'parties_cols': 'Gruppo|Parte|Ruolo / relazione',
    'abilities': 'Responsabilità e limiti di ogni parte',
    'abilities_cols': 'Parte|Farà / può fare|Non farà / attenzione',
    'rules': 'Accordi',
    'risks': 'Rischi e domande aperte',
    'risk': 'Rischio',
    'question': 'Domanda',
    'todo': 'Attività — lista di controllo',
    'todo_cols': '☐|Priorità|Attività|Responsabile|Scadenza',
    'prio': 'Alta|Media|Bassa',
    'next_meeting': 'Prossima riunione',
    'signoff': 'Conferma',
    'signoff_cols': 'Parte / ruolo|Nome|Firma|Data',
    'line': 'riga',
  },
  'id': {
    'conclusion': 'Kesimpulan',
    'info': 'Data rapat',
    'date': 'Tanggal',
    'place': 'Tempat',
    'purpose': 'Maksud',
    'attendees': 'Hadir',
    'absent': 'Tidak hadir',
    'recorder': 'Dicatat oleh',
    'decisions': 'Keputusan',
    'decisions_cols': 'Keputusan|Diputuskan oleh',
    'changes': 'Yang berubah karena rapat',
    'changes_cols': 'Butir|Sebelum|Setelah rapat',
    'parties': 'Pihak yang terlibat dan perannya',
    'parties_cols': 'Kelompok|Pihak|Peran / hubungan',
    'abilities': 'Tanggung jawab dan batasan setiap pihak',
    'abilities_cols':
        'Pihak|Akan / dapat melakukan|Tidak akan melakukan / perhatian',
    'rules': 'Kesepakatan',
    'risks': 'Risiko dan pertanyaan terbuka',
    'risk': 'Risiko',
    'question': 'Pertanyaan',
    'todo': 'Tugas — daftar periksa',
    'todo_cols': '☐|Prioritas|Tugas|Penanggung jawab|Tenggat',
    'prio': 'Tinggi|Sedang|Rendah',
    'next_meeting': 'Rapat berikutnya',
    'signoff': 'Pengesahan',
    'signoff_cols': 'Pihak / jabatan|Nama|Tanda tangan|Tanggal',
    'line': 'baris',
  },
  'nl': {
    'conclusion': 'Conclusie',
    'info': 'Gegevens van de vergadering',
    'date': 'Datum',
    'place': 'Plaats',
    'purpose': 'Doel',
    'attendees': 'Aanwezig',
    'absent': 'Afwezig',
    'recorder': 'Opgesteld door',
    'decisions': 'Besluiten',
    'decisions_cols': 'Besluit|Besloten door',
    'changes': 'Wat er door de vergadering is veranderd',
    'changes_cols': 'Punt|Voorheen|Na de vergadering',
    'parties': 'Betrokken partijen en hun rol',
    'parties_cols': 'Groep|Partij|Rol / relatie',
    'abilities': 'Verantwoordelijkheden en grenzen per partij',
    'abilities_cols': 'Partij|Doet / mag doen|Doet niet / let op',
    'rules': 'Afspraken',
    'risks': "Risico's en open vragen",
    'risk': 'Risico',
    'question': 'Vraag',
    'todo': 'Taken — checklist',
    'todo_cols': '☐|Prioriteit|Taak|Verantwoordelijke|Deadline',
    'prio': 'Hoog|Middel|Laag',
    'next_meeting': 'Volgende vergadering',
    'signoff': 'Akkoord',
    'signoff_cols': 'Partij / functie|Naam|Handtekening|Datum',
    'line': 'regel',
  },
  'pl': {
    'conclusion': 'Wniosek',
    'info': 'Dane spotkania',
    'date': 'Data',
    'place': 'Miejsce',
    'purpose': 'Cel',
    'attendees': 'Obecni',
    'absent': 'Nieobecni',
    'recorder': 'Protokół',
    'decisions': 'Decyzje',
    'decisions_cols': 'Decyzja|Kto zdecydował',
    'changes': 'Co zmieniło spotkanie',
    'changes_cols': 'Punkt|Przed|Po spotkaniu',
    'parties': 'Zaangażowane strony i ich role',
    'parties_cols': 'Grupa|Strona|Rola / relacja',
    'abilities': 'Obowiązki i ograniczenia każdej ze stron',
    'abilities_cols': 'Strona|Zrobi / może zrobić|Nie zrobi / uwaga',
    'rules': 'Ustalenia',
    'risks': 'Ryzyka i otwarte pytania',
    'risk': 'Ryzyko',
    'question': 'Pytanie',
    'todo': 'Zadania — lista kontrolna',
    'todo_cols': '☐|Priorytet|Zadanie|Odpowiedzialność|Termin',
    'prio': 'Wysoki|Średni|Niski',
    'next_meeting': 'Następne spotkanie',
    'signoff': 'Potwierdzenie',
    'signoff_cols': 'Strona / stanowisko|Imię i nazwisko|Podpis|Data',
    'line': 'wiersz',
  },
  'tr': {
    'conclusion': 'Sonuç',
    'info': 'Toplantı bilgileri',
    'date': 'Tarih',
    'place': 'Yer',
    'purpose': 'Amaç',
    'attendees': 'Katılanlar',
    'absent': 'Katılmayanlar',
    'recorder': 'Tutanağı tutan',
    'decisions': 'Kararlar',
    'decisions_cols': 'Karar|Karar veren',
    'changes': 'Toplantıyla neler değişti',
    'changes_cols': 'Konu|Önce|Toplantıdan sonra',
    'parties': 'İlgili taraflar ve rolleri',
    'parties_cols': 'Grup|Taraf|Rol / ilişki',
    'abilities': 'Her tarafın sorumlulukları ve sınırları',
    'abilities_cols': 'Taraf|Yapacak / yapabilir|Yapmayacak / dikkat',
    'rules': 'Anlaşmalar',
    'risks': 'Riskler ve açık sorular',
    'risk': 'Risk',
    'question': 'Soru',
    'todo': 'Görevler — kontrol listesi',
    'todo_cols': '☐|Öncelik|Görev|Sorumlu|Son tarih',
    'prio': 'Yüksek|Orta|Düşük',
    'next_meeting': 'Sonraki toplantı',
    'signoff': 'Onay',
    'signoff_cols': 'Taraf / unvan|Ad|İmza|Tarih',
    'line': 'satır',
  },
  'sv': {
    'conclusion': 'Slutsats',
    'info': 'Mötesuppgifter',
    'date': 'Datum',
    'place': 'Plats',
    'purpose': 'Syfte',
    'attendees': 'Närvarande',
    'absent': 'Frånvarande',
    'recorder': 'Antecknat av',
    'decisions': 'Beslut',
    'decisions_cols': 'Beslut|Beslutat av',
    'changes': 'Vad som ändrades genom mötet',
    'changes_cols': 'Punkt|Före|Efter mötet',
    'parties': 'Berörda parter och deras roller',
    'parties_cols': 'Grupp|Part|Roll / relation',
    'abilities': 'Varje parts ansvar och gränser',
    'abilities_cols': 'Part|Gör / får göra|Gör inte / observera',
    'rules': 'Överenskommelser',
    'risks': 'Risker och öppna frågor',
    'risk': 'Risk',
    'question': 'Fråga',
    'todo': 'Uppgifter — checklista',
    'todo_cols': '☐|Prioritet|Uppgift|Ansvarig|Senast',
    'prio': 'Hög|Medel|Låg',
    'next_meeting': 'Nästa möte',
    'signoff': 'Bekräftelse',
    'signoff_cols': 'Part / titel|Namn|Underskrift|Datum',
    'line': 'rad',
  },
};

/// Labels for the memo language [lang] (a bilingual one gives "vi / ja").
Map<String, String> memoLabels(String lang) {
  final known = [for (final l in reportLangs(lang)) ?_labels[l]];
  if (known.length > 1) {
    final a = known[0], b = known[1];
    return {
      for (final k in a.keys)
        k: a[k]!.contains('|')
            ? [
                for (final (j, c) in a[k]!.split('|').indexed)
                  c == '☐' ? c : '$c / ${b[k]!.split('|')[j]}',
              ].join('|')
            : '${a[k]} / ${b[k]}',
    };
  }
  return known.firstOrNull ??
      _labels[Settings.instance.effectiveUiLang] ??
      _labels['en']!;
}

/// The memo's language: its own, else [fallback].
String memoLang(Map memo, String fallback) =>
    _s(memo['lang']).isEmpty ? fallback : _s(memo['lang']);

/// The sections the memo has content for, in order, with their numbered
/// titles (empty sections get no number, so numbering has no gaps).
Map<String, String> memoSections(Map memo, Map<String, String> l) {
  final keys = [
    for (final k in memoLists.take(6))
      if (_list(memo[k]).isNotEmpty) k,
    if (_list(memo['todo']).isNotEmpty) 'todo',
    if (_s(memo['next_meeting']).isNotEmpty) 'next_meeting',
    'signoff',
  ];
  return {for (final (i, k) in keys.indexed) k: '${i + 1}. ${l[k]}'};
}

/// " (#12)" for a point from line 12, '' when it has none.
String segRef(Object? seg) => seg is num && seg > 0 ? ' (#${seg.toInt()})' : '';

/// Rows of the sign-off table: one per party (flows left out), else one
/// per attendee, else two blank rows; at most 8.
List<String> signoffNames(Map memo) {
  final parties = [
    for (final p in _list(memo['parties']))
      if (p is Map && _s(p['name']).isNotEmpty && !_s(p['name']).contains('→'))
        _s(p['name']),
  ];
  final info = memo['info'] is Map ? memo['info'] as Map : const {};
  final people = [
    for (final a in _s(info['attendees']).split(RegExp(r'[,、，;]')))
      if (a.trim().isNotEmpty) a.trim(),
  ];
  final names = (parties.isNotEmpty ? parties : people).toSet().toList();
  return names.isEmpty ? const ['', ''] : names.take(8).toList();
}

/// One table cell: no pipes or line breaks, '—' when empty.
String _cell(Object? v) {
  final s = _s(v).replaceAll('|', '／').replaceAll(RegExp(r'\s*\n\s*'), ' ');
  return s.isEmpty ? '—' : s;
}

String _row(Iterable<Object?> cells) => '| ${cells.map(_cell).join(' | ')} |';

String _table(String head, List<List<Object?>> rows) {
  final h = head.split('|');
  return [
    _row(h),
    '|${List.filled(h.length, '---').join('|')}|',
    for (final r in rows) _row(r),
  ].join('\n');
}

/// The memo as Markdown with pipe tables (also what the Word file is made
/// from). [outputLang] picks the labels when the memo has no 'lang'.
String memoMarkdown(Map<String, dynamic> memo, {String outputLang = 'vi'}) {
  final l = memoLabels(memoLang(memo, outputLang));
  final titles = memoSections(memo, l);
  final prio = l['prio']!.split('|');
  List<Map> maps(String k) => [
    for (final x in _list(memo[k]))
      if (x is Map) x,
  ];
  final b = StringBuffer();
  b.writeln('# ${_s(memo['title'])}');

  final info = memo['info'] is Map ? memo['info'] as Map : const {};
  final infoRows = [
    for (final k in [
      'date',
      'place',
      'purpose',
      'attendees',
      'absent',
      'recorder',
    ])
      if (_s(info[k]).isNotEmpty) [l[k], info[k]],
  ];
  if (infoRows.isNotEmpty) {
    b
      ..writeln()
      ..writeln('| ${l['info']} |  |')
      ..writeln('|---|---|')
      ..writeln([for (final r in infoRows) _row(r)].join('\n'));
  }
  if (_s(memo['conclusion']).isNotEmpty) {
    b
      ..writeln()
      ..writeln('**${l['conclusion']}: ${_s(memo['conclusion'])}**');
  }
  void section(String key, String body) {
    final title = titles[key];
    if (title == null) return;
    b
      ..writeln()
      ..writeln('## $title')
      ..writeln()
      ..writeln(body);
  }

  section(
    'decisions',
    _table(l['decisions_cols']!, [
      for (final d in maps('decisions'))
        ['${_s(d['text'])}${segRef(d['seg'])}', d['by']],
    ]),
  );
  section(
    'changes',
    _table(l['changes_cols']!, [
      for (final c in maps('changes'))
        [c['item'], c['before'], '${_s(c['after'])}${segRef(c['seg'])}'],
    ]),
  );
  section(
    'parties',
    _table(l['parties_cols']!, [
      for (final p in maps('parties')) [p['group'], p['name'], p['role']],
    ]),
  );
  section(
    'abilities',
    _table(l['abilities_cols']!, [
      for (final a in maps('abilities')) [a['party'], a['can'], a['cannot']],
    ]),
  );
  section(
    'rules',
    [
      for (final r in maps('rules'))
        _s(r['topic']).isEmpty
            ? '- ${_s(r['text'])}${segRef(r['seg'])}'
            : '- **${_s(r['topic'])}**: ${_s(r['text'])}${segRef(r['seg'])}',
    ].join('\n'),
  );
  section(
    'risks',
    [
      for (final r in maps('risks'))
        '- **${l[_s(r['kind']) == 'question' ? 'question' : 'risk']}**: '
            '${_s(r['text'])}${segRef(r['seg'])}',
    ].join('\n'),
  );
  section(
    'todo',
    _table(l['todo_cols']!, [
      for (final x in maps('todo'))
        [
          x['done'] == true ? '☑' : '☐',
          switch (_s(x['priority'])) {
            'high' => prio[0],
            'low' => prio[2],
            _ => prio[1],
          },
          '${_s(x['task'])}${segRef(x['seg'])}',
          x['owner'],
          x['due'],
        ],
    ]),
  );
  section('next_meeting', _s(memo['next_meeting']));
  // Blank cells for writing on the printed copy.
  final sign = l['signoff_cols']!.split('|');
  section(
    'signoff',
    [
      '| ${sign.join(' | ')} |',
      '|${List.filled(sign.length, '---').join('|')}|',
      for (final n in signoffNames(memo))
        '| ${n.isEmpty ? '' : _cell(n)} |  |  |  |',
    ].join('\n'),
  );
  return b.toString();
}
