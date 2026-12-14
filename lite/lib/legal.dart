import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Version of the privacy policy and terms the user must accept. Raise it
/// whenever either text changes in a way that matters, and the app asks again.
const legalVersion = 1;
const _acceptedKey = 'legal_accepted_version';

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

/// Short notices shown where they matter.
const noticeRecordingConsent =
    'Hãy báo cho mọi người trong cuộc họp biết đang ghi âm và chỉ ghi khi họ '
    'đồng ý. Bạn chịu trách nhiệm về việc ghi âm và dùng bản ghi.';

const noticeAccuracy =
    'Lời chép do máy tạo, có thể sai hoặc nhầm người nói. Hãy kiểm tra lại '
    'trước khi dùng, nhất là con số, tên riêng và quyết định.';

const noticeSendOut =
    'Lời chép sẽ rời điện thoại và do ứng dụng bạn chọn xử lý theo điều khoản '
    'của họ. Không gửi nội dung mật hay thông tin cá nhân nhạy cảm của người '
    'khác khi chưa được phép.';

const noticeOnDevice =
    'Bản ghi âm và lời chép chỉ nằm trên điện thoại này. Ứng dụng không có '
    'tài khoản, quảng cáo hay công cụ theo dõi, và không gửi dữ liệu của bạn '
    'đi đâu trừ khi bạn tự bấm chia sẻ.';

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
