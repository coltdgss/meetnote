import 'package:http/http.dart' as http;

/// The only door from the app to the internet.
///
/// The app downloads two things, and only when the user asks: the language
/// packs it offers (from sherpa-onnx's GitHub releases) and the Noto fonts a
/// PDF export needs (from Google Fonts). It never uploads anything: every
/// request is a plain GET with no body and no details about the user, their
/// recordings or their transcripts. A test (test/privacy_test.dart) fails the
/// build if any other file in lib/ talks to the network directly.
class Net {
  static const allowedHosts = {'github.com', 'fonts.gstatic.com'};

  static void _check(Uri u) {
    if (u.scheme != 'https' || !allowedHosts.contains(u.host)) {
      throw StateError('Địa chỉ không được phép: ${u.host}');
    }
    if (u.hasQuery) throw StateError('Không gửi kèm tham số nào.');
  }

  /// Downloads [url] as a stream. GitHub moves the file to its own download
  /// host on the way; the request itself still carries nothing.
  static Future<http.StreamedResponse> open(http.Client c, String url) {
    final u = Uri.parse(url);
    _check(u);
    return c.send(http.Request('GET', u));
  }

  static http.Client client() => http.Client();

  static Future<http.Response> get(String url) {
    final u = Uri.parse(url);
    _check(u);
    return http.get(u);
  }
}
