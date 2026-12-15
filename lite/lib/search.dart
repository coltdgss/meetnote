import 'models.dart';
import 'store.dart';

const _accented =
    'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđäëïöüÿçñå';
const _plain =
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyydaeiouycna';
final _fold = {
  for (var i = 0; i < _accented.length; i++) _accented[i]: _plain[i],
};

/// [s] in small letters without accents, one character for one, so a
/// place found in it is the same place in [s]: "Họp" and "hop" match.
String foldForSearch(String s) {
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    final low = c.toLowerCase();
    final one = low.length == 1 ? low : c;
    b.write(_fold[one] ?? one);
  }
  return b.toString();
}

/// One line of one meeting where the words were found.
class SearchHit {
  const SearchHit(this.meeting, this.segment, this.at);
  final Meeting meeting;
  final Segment segment;

  /// Where the words start in the line's text.
  final int at;
}

/// Lines in [meetings] that contain [query], ignoring case and accents,
/// newest meeting first and in time order within one.
List<SearchHit> searchLines(
  Map<Meeting, List<Segment>> meetings,
  String query,
) {
  final q = foldForSearch(query.trim());
  if (q.isEmpty) return [];
  final out = <SearchHit>[];
  final ordered = meetings.keys.toList()
    ..sort((a, b) => b.created.compareTo(a.created));
  for (final m in ordered) {
    for (final s in meetings[m]!) {
      final at = foldForSearch(s.text).indexOf(q);
      if (at >= 0) out.add(SearchHit(m, s, at));
    }
  }
  return out;
}

/// Searches the meetings on the phone, all of them or one project's.
Future<List<SearchHit>> searchMeetings(String query, {String? project}) async {
  final all = await Store.i.list();
  final pick = {
    for (final m in all)
      if (project == null || m.project.trim() == project.trim())
        m: await Store.i.transcript(m),
  };
  return searchLines(pick, query);
}
