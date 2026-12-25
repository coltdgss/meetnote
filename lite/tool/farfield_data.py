#!/usr/bin/env python3
"""Builds the speech used by the emulator check (integration_test/).

Takes a few test sentences of Google FLEURS (CC-BY 4.0) in Vietnamese and
Japanese and makes:
  - sets of 8 sentences as heard close to the phone (clean) and from across
    a meeting room (room echo, quieter voice, background noise at 20, 10 and
    5 dB signal-to-noise);
  - one mixed meeting: Vietnamese, then Japanese, then Vietnamese again.

This is a simulation of a room, not a real microphone. Output: 16 kHz mono
16-bit WAV files and manifest.json in the folder given.

Usage: python3 farfield_data.py OUT_DIR
"""
import io
import json
import math
import os
import subprocess
import sys
import tarfile
import wave

import numpy as np

RATE = 16000
BASE = 'https://huggingface.co/datasets/google/fleurs/resolve/main/data'
RNG = np.random.default_rng(20261215)


def fetch_tsv(lang):
    url = f'{BASE}/{lang}/test.tsv'
    out = subprocess.run(['curl', '-sSfL', '--retry', '3', url],
                         check=True, capture_output=True).stdout
    rows = []
    for line in out.decode('utf-8').splitlines():
        p = line.split('\t')
        if len(p) < 6:
            continue
        rows.append({'file': p[1], 'raw': p[2], 'norm': p[3],
                     'samples': int(p[5]) if p[5].isdigit() else 0})
    return rows


def fetch_audio(lang, wanted):
    """Streams the test archive and keeps only the files in [wanted]."""
    url = f'{BASE}/{lang}/audio/test.tar.gz'
    proc = subprocess.Popen(['curl', '-sSfL', '--retry', '3', url],
                            stdout=subprocess.PIPE)
    got = {}
    try:
        with tarfile.open(fileobj=proc.stdout, mode='r|gz') as tar:
            for m in tar:
                name = os.path.basename(m.name)
                if name in wanted and m.isfile():
                    got[name] = read_wav(tar.extractfile(m).read())
                    if len(got) == len(wanted):
                        break
    finally:
        proc.kill()
    return got


def read_wav(data):
    """Reads a RIFF wav: 16-bit PCM or 32-bit float (FLEURS uses float)."""
    import struct
    assert data[:4] == b'RIFF' and data[8:12] == b'WAVE'
    i, fmt, ch, rate, bits, raw = 12, None, 1, RATE, 16, None
    while i + 8 <= len(data):
        cid, size = data[i:i + 4], struct.unpack('<I', data[i + 4:i + 8])[0]
        body = data[i + 8:i + 8 + size]
        if cid == b'fmt ':
            fmt, ch, rate = struct.unpack('<HHI', body[:8])
            bits = struct.unpack('<H', body[14:16])[0]
            if fmt == 0xFFFE and len(body) >= 26:
                fmt = struct.unpack('<H', body[24:26])[0]
        elif cid == b'data':
            raw = body
        i += 8 + size + (size & 1)
    assert rate == RATE, rate
    if fmt == 3 and bits == 32:
        x = np.frombuffer(raw[:len(raw) // 4 * 4], dtype='<f4').astype(np.float64)
    elif fmt == 1 and bits == 16:
        x = np.frombuffer(raw[:len(raw) // 2 * 2], dtype='<i2').astype(np.float64) / 32768.0
    else:
        raise ValueError('wav format %s/%s' % (fmt, bits))
    if ch > 1:
        x = x[:len(x) // ch * ch].reshape(-1, ch).mean(axis=1)
    return x


def write_wav(path, x):
    y = np.clip(x, -1, 1)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((y * 32767).astype('<i2').tobytes())


def rms(x):
    return math.sqrt(float(np.mean(x * x)) + 1e-12)


def trim(x, gate=0.01):
    """Cuts leading and trailing silence, keeping 0.2 s around the voice."""
    win = RATE // 50
    n = len(x) // win
    loud = [i for i in range(n) if rms(x[i * win:(i + 1) * win]) > gate * max(1e-4, np.abs(x).max())]
    if not loud:
        return x
    a = max(0, loud[0] * win - RATE // 5)
    b = min(len(x), (loud[-1] + 1) * win + RATE // 5)
    return x[a:b]


def room_ir(rt60, drr_db):
    """Synthetic room: direct sound plus exponentially dying echo."""
    n = int(rt60 * RATE)
    t = np.arange(n) / RATE
    tail = RNG.standard_normal(n) * np.exp(-6.9 * t / rt60)
    tail[: int(0.003 * RATE)] = 0  # first echoes come a few ms later
    # Echo a little darker than the direct sound.
    tail = np.convolve(tail, np.ones(4) / 4, mode='same')
    tail /= math.sqrt(float(np.sum(tail ** 2)))
    h = tail.copy()
    h[0] += 10 ** (drr_db / 20)
    return h / np.abs(h).max()


def reverb(x, h):
    n = len(x) + len(h) - 1
    m = 1 << (n - 1).bit_length()
    y = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(h, m), m)[: len(x)]
    return y


def pink(n):
    """Air-conditioning-like hiss (1/f)."""
    w = np.fft.rfft(RNG.standard_normal(n))
    f = np.arange(len(w))
    f[0] = 1
    y = np.fft.irfft(w / np.sqrt(f), n)
    return y / rms(y)


def babble(n, voices):
    """Other people talking in the background, reversed so no words in it
    can be transcribed."""
    y = np.zeros(n)
    for v in voices:
        v = v[::-1]
        start = RNG.integers(0, max(1, len(v) // 2))
        v = np.roll(np.resize(v, n), -start)
        y += v / rms(v)
    return y / rms(y)


def noise_bed(n, voices):
    y = 0.7 * pink(n) + 0.5 * babble(n, voices)
    hum = 0.05 * np.sin(2 * np.pi * 100 * np.arange(n) / RATE)
    y = y + hum
    return y / rms(y)


def build_set(sentences, cond, voices):
    """Joins sentences with 1 s pauses and puts them in the room [cond]."""
    gap = np.zeros(RATE)
    speech, spans = [], []
    t = 1.0
    parts = [np.zeros(RATE)]
    for s in sentences:
        x = s / rms(s) * 0.05
        parts += [x, gap]
        spans.append((t, t + len(x) / RATE))
        t += len(x) / RATE + 1.0
    clean = np.concatenate(parts)
    if cond['name'] == 'close':
        y = clean * (0.1 / 0.05)  # near voice at a healthy level
        return y, spans
    h = room_ir(cond['rt60'], cond['drr'])
    wet = reverb(clean, h)
    # Far away: the voice reaches the phone about 20 dB quieter.
    wet = wet / rms(wet[clean != 0] if np.any(clean) else wet) * 0.1 * 10 ** (-20 / 20)
    voiced = wet[np.abs(clean) > 0]
    level = rms(voiced) if len(voiced) else rms(wet)
    noise = noise_bed(len(wet), voices) * level * 10 ** (-cond['snr'] / 20)
    return wet + noise, spans


CONDITIONS = [
    {'name': 'close'},
    {'name': 'far_snr20', 'rt60': 0.6, 'drr': -2, 'snr': 20},
    {'name': 'far_snr10', 'rt60': 0.7, 'drr': -4, 'snr': 10},
    {'name': 'far_snr5', 'rt60': 0.8, 'drr': -6, 'snr': 5},
]


def pick(rows, k, lo=5.0, hi=12.0):
    out = [r for r in rows if lo * RATE <= r['samples'] <= hi * RATE]
    return out[:k]


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    manifest = {'source': 'Google FLEURS test set, CC-BY 4.0', 'rate': RATE,
                'sets': [], 'mixed': {}}
    sentences = {}
    voices = {}
    for lang, code in [('vi', 'vi_vn'), ('ja', 'ja_jp')]:
        rows = pick(fetch_tsv(code), 8 + 2 + 6)
        audio = fetch_audio(code, {r['file'] for r in rows})
        rows = [r for r in rows if r['file'] in audio]
        print(f'{lang}: {len(rows)} sentences', flush=True)
        sentences[lang] = [(trim(audio[r['file']]), r['raw']) for r in rows]
        voices[lang] = [s for s, _ in sentences[lang][10:16]]
    for lang in ['vi', 'ja']:
        use = sentences[lang][:8]
        for cond in CONDITIONS:
            y, spans = build_set([s for s, _ in use], cond, voices['vi'] + voices['ja'])
            name = f'set_{lang}_{cond["name"]}.wav'
            write_wav(os.path.join(out, name), y)
            manifest['sets'].append({
                'lang': lang, 'cond': cond['name'], 'file': name,
                'seconds': round(len(y) / RATE, 2),
                'refs': [t for _, t in use],
                'spans': [[round(a, 2), round(b, 2)] for a, b in spans],
            })
    # Mixed meeting: VI, JA, VI with 0.8 s pauses, at a close-voice level.
    mix, segs, t = [np.zeros(int(0.5 * RATE))], [], 0.5
    for lang, (s, text) in [('vi', sentences['vi'][8]), ('ja', sentences['ja'][8]),
                            ('vi', sentences['vi'][9])]:
        x = s / rms(s) * 0.1
        segs.append({'lang': lang, 'start': round(t, 2),
                     'end': round(t + len(x) / RATE, 2), 'text': text})
        mix += [x, np.zeros(int(0.8 * RATE))]
        t += len(x) / RATE + 0.8
    write_wav(os.path.join(out, 'mixed.wav'), np.concatenate(mix))
    manifest['mixed'] = {'file': 'mixed.wav', 'segments': segs}
    with open(os.path.join(out, 'manifest.json'), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    print('wrote', len(manifest['sets']), 'sets', flush=True)


if __name__ == '__main__':
    main()
