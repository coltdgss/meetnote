import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Reads the pieces and scores from a SentencePiece model file (bpe.model,
/// a protobuf). Only what the hotword encoder needs: field 1 of the model
/// holds the pieces; in each, field 1 is the text and field 2 the score.
List<(String, double)> sentencePieces(Uint8List bytes) {
  final out = <(String, double)>[];
  final r = _Reader(bytes);
  while (!r.done) {
    final key = r.varint();
    final field = key >> 3;
    final wire = key & 7;
    if (field == 1 && wire == 2) {
      final len = r.varint();
      final sub = _Reader(Uint8List.sublistView(bytes, r.pos, r.pos + len));
      r.pos += len;
      var piece = '';
      var score = 0.0;
      while (!sub.done) {
        final k = sub.varint();
        final f = k >> 3;
        final w = k & 7;
        if (f == 1 && w == 2) {
          final l = sub.varint();
          piece = utf8.decode(Uint8List.sublistView(sub.bytes, sub.pos, sub.pos + l));
          sub.pos += l;
        } else if (f == 2 && w == 5) {
          score = ByteData.sublistView(sub.bytes, sub.pos, sub.pos + 4)
              .getFloat32(0, Endian.little);
          sub.pos += 4;
        } else {
          sub.skip(w);
        }
      }
      out.add((piece, score));
    } else {
      r.skip(wire);
    }
  }
  return out;
}

/// Writes bpe.vocab (piece, a tab and its score on each line) beside [modelPath] once,
/// as sherpa-onnx's own export script does. Returns its path, or null when
/// the model can't be read.
String? ensureBpeVocab(String modelPath) {
  final vocab = File(modelPath.replaceAll(RegExp(r'\.model$'), '.vocab'));
  if (vocab.existsSync() && vocab.lengthSync() > 0) return vocab.path;
  final model = File(modelPath);
  if (!model.existsSync()) return null;
  try {
    final pieces = sentencePieces(model.readAsBytesSync());
    if (pieces.isEmpty) return null;
    final tmp = File('${vocab.path}.tmp');
    tmp.writeAsStringSync(
      '${pieces.map((p) => '${p.$1}\t${p.$2}').join('\n')}\n',
      flush: true,
    );
    tmp.renameSync(vocab.path);
    return vocab.path;
  } catch (_) {
    return null;
  }
}

class _Reader {
  _Reader(this.bytes);
  final Uint8List bytes;
  int pos = 0;
  bool get done => pos >= bytes.length;

  int varint() {
    var shift = 0;
    var result = 0;
    while (true) {
      final b = bytes[pos++];
      result |= (b & 0x7f) << shift;
      if (b & 0x80 == 0) return result;
      shift += 7;
    }
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        pos += 8;
      case 2:
        final len = varint(); // read first: `pos += varint()` loses bytes
        pos += len;
      case 5:
        pos += 4;
      default:
        throw FormatException('protobuf wire $wire at $pos');
    }
  }
}
