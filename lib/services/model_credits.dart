import 'package:flutter/foundation.dart';

import '../edition.dart';
import 'local_speech.dart';

/// Credits for the speech models, which are downloaded and so are not in
/// the licence list Flutter gathers from packages. CC BY 4.0 (Parakeet)
/// asks for the author, the licence and a note of what was changed.
const _credits = {
  'Cohere Transcribe 2.0 Nano':
      'By Cohere Labs. Licensed under the Apache License 2.0: '
      'https://www.apache.org/licenses/LICENSE-2.0\n\n'
      'Source: https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano'
      '\n\n'
      'Changed: converted to ONNX and quantised to 8 bits by the '
      'sherpa-onnx project.',
  'NVIDIA Parakeet TDT 0.6B v3':
      'By NVIDIA. Licensed under Creative Commons Attribution 4.0 '
      'International (CC BY 4.0): '
      'https://creativecommons.org/licenses/by/4.0/\n\n'
      'Source: https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3\n\n'
      'Changed: converted to ONNX and quantised to 8 bits by the '
      'sherpa-onnx project.',
  'NVIDIA Parakeet TDT-CTC 0.6B for Japanese':
      'By the NVIDIA NeMo team. Licensed under Creative Commons Attribution '
      '4.0 International (CC BY 4.0): '
      'https://creativecommons.org/licenses/by/4.0/\n\n'
      'Source: https://huggingface.co/nvidia/parakeet-tdt_ctc-0.6b-ja\n\n'
      'Changed: converted to ONNX and quantised to 8 bits by the '
      'sherpa-onnx project.',
  if (!isPlayEdition || senseVoiceCleared)
    'SenseVoiceSmall':
        'SenseVoiceSmall by FunAudioLLM / FunASR, Alibaba Group. Licensed '
        'under the FunASR Model Open Source License Agreement 1.1, with the '
        'SenseVoiceSmall clarification: '
        'https://github.com/FunAudioLLM/SenseVoice/blob/main/MODEL_LICENSE.md\n\n'
        'Source: https://huggingface.co/FunAudioLLM/SenseVoiceSmall\n\n'
        'Changed: converted to ONNX and quantised to 8 bits by the '
        'sherpa-onnx project.',
  if (!isPlayEdition || zipformerViCleared)
    'Zipformer for Vietnamese':
        'By zzasdf. Licensed under the Apache License 2.0: '
        'https://www.apache.org/licenses/LICENSE-2.0\n\n'
        'Source: https://huggingface.co/zzasdf/viet_iter3_pseudo_label\n\n'
        'Changed: quantised to 8 bits by the sherpa-onnx project.',
  'Dolphin':
      'By DataoceanAI. Licensed under the Apache License 2.0: '
      'https://www.apache.org/licenses/LICENSE-2.0\n\n'
      'Source: https://huggingface.co/DataoceanAI/dolphin-base\n\n'
      'Changed: converted to ONNX and quantised to 8 bits by the '
      'sherpa-onnx project.',
  'Omnilingual ASR':
      'Copyright 2025 Meta Platforms, Inc. and affiliates. Licensed under '
      'the Apache License 2.0: https://www.apache.org/licenses/LICENSE-2.0\n\n'
      'Source: https://github.com/facebookresearch/omnilingual-asr\n\n'
      'Changed: converted to ONNX and quantised to 8 bits by the '
      'sherpa-onnx project.',
  'Whisper': 'Copyright (c) 2022 OpenAI\n\n$_mit',
  'Hy-MT3 1.8B (translation on a PC)':
      'Copyright (c) 2026 Tencent. Licensed under the Apache License 2.0: '
      'https://www.apache.org/licenses/LICENSE-2.0\n\n'
      'Source: https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF',
  'llama.cpp (runs the translation on a PC)':
      'Copyright (c) 2023-2026 The ggml authors\n\n$_mit',
  'pyannote segmentation 3.0 (where speakers change)':
      'Copyright (c) 2022 CNRS\n\n$_mit',
  'Silero VAD': 'Copyright (c) 2020-present Silero Team\n\n$_mit',
};

const _mit =
    'MIT License\n\n'
    'Permission is hereby granted, free of charge, to any person obtaining a '
    'copy of this software and associated documentation files (the '
    '"Software"), to deal in the Software without restriction, including '
    'without limitation the rights to use, copy, modify, merge, publish, '
    'distribute, sublicense, and/or sell copies of the Software, and to '
    'permit persons to whom the Software is furnished to do so, subject to '
    'the following conditions:\n\n'
    'The above copyright notice and this permission notice shall be included '
    'in all copies or substantial portions of the Software.\n\n'
    'THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS '
    'OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF '
    'MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. '
    'IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY '
    'CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, '
    'TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE '
    'SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.';

bool _added = false;

/// Adds the models to the app's licence list, once.
void addModelCredits() {
  if (_added) return;
  _added = true;
  LicenseRegistry.addLicense(() async* {
    for (final e in _credits.entries) {
      yield LicenseEntryWithLineBreaks(['Speech model: ${e.key}'], e.value);
    }
  });
}
