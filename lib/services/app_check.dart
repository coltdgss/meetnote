import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform.dart';

/// Google Play's word that this is the real app on a real device
/// (AppCheck.kt), for the server to check when the app first registers
/// and about once a week.
/// Without an answer from Google only the number goes: the server decides.
Future<Map<String, String>> appProof() async {
  final random = Random.secure();
  final nonce = base64Url.encode([
    for (var i = 0; i < 24; i++) random.nextInt(256),
  ]);
  String? proof;
  if (isAndroid) {
    try {
      proof = await const MethodChannel('meetnote/app_check')
          .invokeMethod<String>('proof', nonce)
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      debugPrint('app check: $e');
    }
  }
  return {'nonce': nonce, 'proof': ?proof};
}
