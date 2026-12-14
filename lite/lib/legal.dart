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
    'GTCRN noise removal (Rong Xiaobin; ONNX export by k2-fsa)': 'MIT License\n\nCopyright (c) 2024 Rong Xiaobin\n\nPermission is hereby granted, free of charge, to any person obtaining a copy\nof this software and associated documentation files (the "Software"), to deal\nin the Software without restriction, including without limitation the rights\nto use, copy, modify, merge, publish, distribute, sublicense, and/or sell\ncopies of the Software, and to permit persons to whom the Software is\nfurnished to do so, subject to the following conditions:\n\nThe above copyright notice and this permission notice shall be included in all\ncopies or substantial portions of the Software.\n\nTHE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR\nIMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,\nFITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE\nAUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER\nLIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,\nOUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE\nSOFTWARE.',
  };
  LicenseRegistry.addLicense(() async* {
    for (final e in entries.entries) {
      yield LicenseEntryWithLineBreaks([e.key], e.value);
    }
  });
}
