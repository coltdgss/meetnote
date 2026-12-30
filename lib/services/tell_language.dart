/// Tells which of a few languages a line is in, by its most common words.
/// Only for lines whose letters do not give it away (see keep_meaning.dart).
library;

/// Short words people cannot do without, as they are spoken in meetings.
/// Vietnamese is listed without accents too: speech recognition writes them,
/// but short lines may hold none.
const _common = {
  'vi':
      'anh em chi toi ban minh va la thi co khong cho nay do nhe a vang da '
      'nhung trong cung ta cai ra vao len con hai ba xin chao cam on oi',
  'en':
      'the a an and is are was were to of in on for it this that we you i '
      'they he she be have has do does not no yes with at so but if will can '
      'what how okay ok thanks please let my your our',
  'de':
      'der die das und ist sind war zu von in auf für es wir sie ich ihr er '
      'nicht ein eine mit auch aber wenn dann ja nein haben hat wird kann was '
      'wie bitte danke den dem noch',
  'es':
      'el la los las y es son era de en que para por con no sí si un una lo '
      'se su pero más cuando como qué está están tenemos hay gracias muy',
  'pt':
      'o a os as e é são era de do da em no na que para por com não sim um '
      'uma se seu mas mais quando como está estão temos tem obrigado muito '
      'isso você nós',
  'fr':
      'le la les et est sont de du des en que qui pour par avec ne pas oui '
      'non un une se son mais plus quand comme on nous vous je il elle ce '
      'cette merci très',
  'it':
      'il lo la gli le e è sono di del della in che per con non sì no un una '
      'si suo ma più quando come abbiamo ha grazie molto questo noi',
  'nl':
      'de het een en is zijn was van in op voor dat dit we wij je ik niet '
      'geen met ook maar als dan ja nee hebben heeft wordt kan wat hoe',
  'pl':
      'i w z na do to jest są nie tak że się jak ale co my wy ja on ona dla '
      'od po czy już mamy dziękuję proszę',
  'tr':
      'bir ve bu da de için ile ne var yok evet hayır ama çok daha biz siz '
      'ben o gibi olarak olan teşekkürler lütfen',
  'sv':
      'och är det en ett i på för att vi ni jag inte ja nej med också men om '
      'då har kan vad hur tack som den',
  'id':
      'dan yang di ke dari untuk ini itu dengan tidak ada kita saya anda '
      'akan sudah bisa apa bagaimana ya terima kasih tapi juga',
  'ms':
      'dan yang di ke dari untuk ini itu dengan tidak ada kita saya anda '
      'akan sudah boleh apa bagaimana ya terima kasih tetapi juga ialah',
  'tl':
      'ang ng sa na at ay mga ito po ako ikaw siya kami tayo hindi oo wala '
      'may ano paano salamat kung pero din',
};

final Map<String, Set<String>> _words = {
  for (final e in _common.entries) e.key: e.value.split(' ').toSet(),
};

/// Characters only one side writes: Japanese forms, and Chinese ones
/// (simplified, or words of everyday Chinese speech).
const _onlyJa = '々〆込働峠畑枠匂対応発売円気広図実変単戦残続経済検験権険拡処両歩毎絵様県読観価関';
const _onlyZh =
    '的了是我們们你他她這这那個个嗎吗呢吧啊沒没什麼么會会說说還还對对後发發開开問问'
    '题題時时間间東东車车長长門门請请謝谢讓让從从進进過过現现樣样點点';

final _word = RegExp(r'\p{L}+', unicode: true);

/// How likely [text] is in each language it could be in; empty when nothing
/// tells.
Map<String, double> tellLanguage(String text) {
  final out = <String, double>{};
  var ja = 0, zh = 0;
  for (final c in text.split('')) {
    if (_onlyJa.contains(c)) ja++;
    if (_onlyZh.contains(c)) zh++;
  }
  if (ja + zh > 0) {
    out['ja'] = ja / (ja + zh);
    out['zh'] = zh / (ja + zh);
  }
  final said = [for (final m in _word.allMatches(text.toLowerCase())) m[0]!];
  if (said.isEmpty) return out;
  for (final e in _words.entries) {
    final hits = said.where(e.value.contains).length;
    if (hits > 0) out[e.key] = hits / said.length;
  }
  return out;
}
