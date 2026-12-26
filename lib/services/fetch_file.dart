/// Downloads of big files (language packs, the voice model) that survive a
/// weak connection: they try again by themselves and continue where they
/// stopped, also after the app was closed.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// How a [DownloadException] starts; the interface has a sentence for each.
const downloadInterrupted = 'download_interrupted';
const downloadRefused = 'download_refused';

class DownloadException implements Exception {
  DownloadException(this.code, this.detail);
  final String code;
  final String detail;

  @override
  String toString() => '$code: $detail';
}

/// Waits between tries; back to the first one whenever data arrives.
@visibleForTesting
List<Duration> fetchWaits = const [
  Duration(seconds: 2),
  Duration(seconds: 5),
  Duration(seconds: 10),
  Duration(seconds: 20),
  Duration(seconds: 30),
  Duration(seconds: 60),
];

/// No data for this long means the connection is gone.
@visibleForTesting
Duration fetchStall = const Duration(seconds: 45);

/// Downloads [url] to [out], which has [bytes] bytes. What arrived stays in
/// `out.part` when it fails, and the next call continues from there; it is
/// deleted when [cancelled]. [waiting] tells when the connection is lost
/// and when it is back.
Future<void> fetchFile(
  String url,
  File out,
  int bytes, {
  bool Function()? cancelled,
  void Function(double)? progress,
  void Function(bool)? waiting,
}) async {
  final tmp = File('${out.path}.part');
  bool stop() => cancelled?.call() ?? false;
  Future<int> have() async => await tmp.exists() ? await tmp.length() : 0;
  try {
    var tries = 0;
    while (true) {
      final before = await have();
      if (before == bytes) break;
      if (before > bytes) await tmp.delete();
      try {
        await _fetchRest(url, tmp, bytes, stop, (x) {
          waiting?.call(false);
          progress?.call(x);
        });
        break;
      } catch (e) {
        if (stop()) rethrow;
        if (!_passing(e)) rethrow;
        if (await have() > before) tries = 0;
        if (tries >= fetchWaits.length) {
          throw e is DownloadException
              ? e
              : DownloadException(downloadInterrupted, '$e');
        }
        debugPrint('download: ${out.uri.pathSegments.last} goes on: $e');
        waiting?.call(true);
        await _wait(fetchWaits[tries++], stop);
      }
    }
    if (stop()) throw DownloadException(downloadInterrupted, 'cancelled');
    await tmp.rename(out.path);
  } finally {
    waiting?.call(false);
    if (stop() && await tmp.exists()) await tmp.delete();
  }
}

/// Waits, but not longer than it takes to notice a cancel.
Future<void> _wait(Duration d, bool Function() stop) async {
  final until = DateTime.now().add(d);
  while (!stop()) {
    final left = until.difference(DateTime.now());
    if (left <= Duration.zero) return;
    const step = Duration(milliseconds: 250);
    await Future<void>.delayed(left < step ? left : step);
  }
  throw DownloadException(downloadInterrupted, 'cancelled');
}

/// Whether trying again may help. A full disk or a missing file is not.
bool _passing(Object e) =>
    e is http.ClientException ||
    e is SocketException ||
    e is HandshakeException ||
    e is TimeoutException ||
    e is HttpException ||
    (e is DownloadException && e.code == downloadInterrupted) ||
    (e is _Busy);

/// The server is there but busy (HTTP 429, 5xx).
class _Busy extends DownloadException {
  _Busy(int status) : super(downloadRefused, 'HTTP $status');
}

/// One connection: adds to [tmp] what is still missing.
Future<void> _fetchRest(
  String url,
  File tmp,
  int bytes,
  bool Function() stop,
  void Function(double) progress,
) async {
  var got = await tmp.exists() ? await tmp.length() : 0;
  final client = http.Client();
  // A cancel is noticed at once, also while no data comes.
  final watch = Timer.periodic(const Duration(milliseconds: 250), (_) {
    if (stop()) client.close();
  });
  try {
    final req = http.Request('GET', Uri.parse(url));
    if (got > 0) req.headers['range'] = 'bytes=$got-';
    final res = await client.send(req).timeout(fetchStall);
    final s = res.statusCode;
    if (got > 0 && s == 206) {
      // Only what continues this very file may be added to it.
      if (res.headers['content-range'] != 'bytes $got-${bytes - 1}/$bytes') {
        await tmp.delete();
        throw DownloadException(downloadInterrupted, 'other range');
      }
    } else if (s == 200) {
      got = 0; // a server that cannot continue sends it all again
    } else if (s == 416) {
      await tmp.delete();
      throw DownloadException(downloadInterrupted, 'HTTP 416');
    } else if (s == 429 || s >= 500) {
      throw _Busy(s);
    } else {
      throw DownloadException(downloadRefused, 'HTTP $s');
    }
    final sink = tmp.openWrite(
      mode: got > 0 ? FileMode.append : FileMode.write,
    );
    try {
      await for (final chunk in res.stream.timeout(fetchStall)) {
        if (stop()) throw DownloadException(downloadInterrupted, 'cancelled');
        sink.add(chunk);
        got += chunk.length;
        progress((got / bytes).clamp(0, 1));
      }
    } finally {
      await sink.close();
    }
    if (got > bytes) {
      await tmp.delete();
      throw DownloadException(downloadRefused, 'unexpected size $got');
    }
    if (got < bytes) {
      throw DownloadException(downloadInterrupted, 'cut off at $got of $bytes');
    }
  } finally {
    watch.cancel();
    client.close();
  }
}
