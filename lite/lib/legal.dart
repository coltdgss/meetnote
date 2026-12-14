import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';

/// Version of the privacy policy and terms the user must accept. Raise it
/// whenever either text changes in a way that matters, and the app asks again.
const legalVersion = 3;
const _acceptedKey = 'legal_accepted_version';

/// Where users can write to us, and where the quality report goes when the
/// user chooses to email it. Also the contact in the policy and terms.
const supportEmail = 'support@wtemple.app';

class Legal {
  static Future<bool> accepted() async {
    final p = await SharedPreferences.getInstance();
    return (p.getInt(_acceptedKey) ?? 0) >= legalVersion;
  }

  static Future<void> accept() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(_acceptedKey, legalVersion);
    await p.setString('legal_accepted_at', DateTime.now().toIso8601String());
  }

  static Future<String> doc(String name) =>
      rootBundle.loadString('assets/legal/$name.md');
}

/// Short notices shown where they matter, in the display language.
String get noticeRecordingConsent => t('notice.consent');
String get noticeAccuracy => t('notice.accuracy');
String get noticeStats => t('notice.stats');
String get noticeSendOut => t('notice.send_out');
String get noticeOnDevice => t('notice.on_device');

/// The privacy policy and terms come in Vietnamese and English for now; other
/// display languages get English until a lawyer-checked translation exists.
String legalDocName(String doc) =>
    I18n.current.value == 'vi' ? '${doc}_vi' : '${doc}_en';

/// Adds the licences of the speech models the app can download, so they show
/// in the open-source licences page next to the Flutter packages.
void registerModelLicenses() {
  const apache = 'Licensed under the Apache License, Version 2.0. '
      'https://www.apache.org/licenses/LICENSE-2.0\n\n'
      'Distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF '
      'ANY KIND, either express or implied.';
  const entries = {
    'sherpa-onnx (k2-fsa)': 'Copyright (c) Xiaomi Corporation and k2-fsa contributors.\n\n$apache',
    'Zipformer Vietnamese model (k2-fsa / sherpa-onnx)': apache,
    'Dolphin speech model (DataoceanAI)': apache,
    'Qwen3-ASR (Alibaba Qwen team)': apache,
    '3D-Speaker CAM++ (Alibaba DAMO / ModelScope)': apache,
    'Silero VAD': 'MIT License. Copyright (c) 2020-present Silero Team.\n\n'
        'Permission is hereby granted, free of charge, to any person obtaining '
        'a copy of this software and associated documentation files, to deal '
        'in the Software without restriction, subject to including the above '
        'copyright notice and this permission notice in all copies. THE '
        'SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND.',
  };
  LicenseRegistry.addLicense(() async* {
    for (final e in entries.entries) {
      yield LicenseEntryWithLineBreaks([e.key], e.value);
    }
  });
}
