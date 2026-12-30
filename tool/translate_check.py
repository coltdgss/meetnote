#!/usr/bin/env python3
"""Uses live translation the way a user does, on a booted emulator.

translate_check.py <release apk> <folder with the speech packs>

The phone is in Vietnamese and the app follows it. Someone speaks Vietnamese
and Japanese into the microphone; the split view has to show both and their
translations. Then, on a clean install without a network, what a pack that
cannot be downloaded looks like. Every page is written to the log.
"""
import base64, io, os, subprocess, sys, tempfile, threading, time

import uiautomator2 as u2

APK, ASR = sys.argv[1], sys.argv[2]
PKG = 'com.gsslabs.meetnote'
HOME = f'/data/data/{PKG}'
VI = 'sherpa-onnx-zipformer-vi-int8-2025-04-20'
MIX = 'sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02'
JA = 'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17'
PREFS = {
    'legalAccepted': 1, 'batteryGuideShown': True, 'askBeforeRecord': False,
    'liveTranslate': True, 'translateNoticeSeen': True, 'translateNotice': False,
    'liveSplit': 'columns', 'quickLang': 'vi+ja', 'meetingLang': 'vi+ja',
    'mixLang': 'vi+ja', 'readyTips': False,
}
problems = []


def sh(*a, check=False):
    r = subprocess.run(['adb', 'shell', *a], capture_output=True, text=True)
    if check and r.returncode:
        raise RuntimeError(f'{a}: {r.stdout}{r.stderr}')
    return r.stdout.strip()


def log(*a):
    print(time.strftime('%H:%M:%S'), *a, flush=True)


def install():
    """A fresh install, set up but for the translation packs."""
    subprocess.run(['adb', 'uninstall', PKG], capture_output=True)
    subprocess.run(['adb', 'install', '-g', APK], check=True)
    sh('appops', 'set', PKG, 'PROJECT_MEDIA', 'allow')
    uid = sh('stat', '-c', '%u', HOME)
    asr = f'{HOME}/files/asr'
    sh('mkdir', '-p', asr, f'{HOME}/shared_prefs', check=True)
    for f in ('silero_vad.onnx', MIX, VI, JA):
        subprocess.run(['adb', 'push', f'{ASR}/{f}', f'{asr}/'], check=True, stdout=subprocess.DEVNULL)
    for p in (MIX, VI, JA):
        sh(f'echo -n {p} > {asr}/{p}/.ready')
    lines = []
    for k, v in PREFS.items():
        k = f'flutter.{k}'
        lines.append(
            f'<boolean name="{k}" value="{str(v).lower()}" />' if isinstance(v, bool)
            else f'<long name="{k}" value="{v}" />' if isinstance(v, int)
            else f'<string name="{k}">{v}</string>')
    with tempfile.NamedTemporaryFile('w', suffix='.xml') as f:
        f.write("<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>" + ''.join(lines) + '</map>')
        f.flush()
        os.chmod(f.name, 0o644)
        subprocess.run(['adb', 'push', f.name, f'{HOME}/shared_prefs/FlutterSharedPreferences.xml'], check=True, stdout=subprocess.DEVNULL)
    sh('chown', '-R', f'{uid}:{uid}', f'{HOME}/files', f'{HOME}/shared_prefs')
    sh('restorecon', '-R', HOME)


def texts():
    out = []
    for e in d.xpath('//*').all():
        s = (e.attrib.get('content-desc') or e.attrib.get('text') or '').strip()
        if s and e.attrib.get('package') != 'com.android.systemui':
            out.append((s.replace('\n', ' / '), e.bounds))
    return out


def page(name, picture=True):
    """Writes what is on screen to the log."""
    now = texts()
    log(f'=== {name}')
    for s, b in now:
        print(f'    {b} {s}')
    if picture:
        im = d.screenshot().convert('RGB')
        im.thumbnail((400, 900))
        b = io.BytesIO()
        im.save(b, 'JPEG', quality=50)
        print(f'PICTURE {name} {base64.b64encode(b.getvalue()).decode()}', flush=True)
    return [s for s, _ in now]


def tap(*names, wait=20):
    """Taps the first of [names] to appear (the start of its label)."""
    end = time.time() + wait
    while time.time() < end:
        for n in names:
            for q in (d(descriptionStartsWith=n, clickable=True), d(textStartsWith=n, clickable=True), d(descriptionStartsWith=n)):
                if q.exists:
                    q[q.count - 1].click()
                    log('tapped', n)
                    time.sleep(1.5)
                    return n
        time.sleep(1)
    page(f'not found: {names}')
    raise RuntimeError(f'nothing to tap: {names}')


def shows(part):
    return any(part in s for s, _ in texts())


def record():
    # Something may have woken the app before its settings were there.
    d.app_start(PKG, stop=True, wait=True)
    time.sleep(6)
    page('home')
    for _ in range(4):
        tap('Ghi âm', 'Mọi người đã đồng ý')
        if d(descriptionStartsWith='Mọi người đã đồng ý').exists:
            tap('Mọi người đã đồng ý')
            break
    time.sleep(6)
    page('recording')


def talk(stop):
    """Vietnamese and Japanese in turn, with pauses, until [stop]."""
    said = [f'{ASR}/{VI}/test_wavs/0.wav', f'{ASR}/{JA}/test_wavs/ja.wav', f'{ASR}/{VI}/test_wavs/1.wav']
    while not stop.is_set():
        for w in said:
            subprocess.run(['paplay', '--device=talk', w])
            time.sleep(2.5)
            if stop.is_set():
                return


def app_log(name):
    out = subprocess.run(['adb', 'logcat', '-d', '-v', 'time'], capture_output=True, text=True, errors='replace').stdout
    keep = [l for l in out.splitlines() if any(k in l for k in ('flutter', 'MlKit', 'nl.translate', 'AndroidRuntime', 'D/DownloadManager'))]
    log(f'=== log: {name}')
    print('\n'.join(l[:300] for l in keep[-60:]), flush=True)
    subprocess.run(['adb', 'logcat', '-c'])


def expect(ok, what):
    log('OK  ' if ok else 'FAIL', what)
    if not ok:
        problems.append(what)


def translate():
    install()
    stop = threading.Event()
    record()
    threading.Thread(target=talk, args=(stop,), daemon=True).start()
    try:
        time.sleep(25)
        print(subprocess.run(['pactl', 'list', 'short', 'source-outputs'], capture_output=True, text=True).stdout)
        page('speech, no translation pack yet')
        tap('Cài đặt')
        seen = page('the sheet behind the gear')
        expect(any(s.startswith('Dịch sang: Tiếng Việt') for s in seen), 'the sheet opens, in Vietnamese as the phone')
        expect(not any('Phần này đang bị lỗi' in s for s in seen), 'no part of the sheet is broken')
        t0 = time.time()
        tap('Tải về (khoảng')
        page('downloading')
        while time.time() - t0 < 300 and (shows('Đang tải') or shows('Tải về (khoảng')):
            time.sleep(3)
        seen = page('after the download')
        expect(not any('Đang tải' in s or 'Tải về (khoảng' in s or 'Chưa tải được' in s for s in seen), f'both packs installed ({time.time() - t0:.0f} s)')
        d.press('back')
        time.sleep(45)
        page('side by side, translated')
        half = d.window_size()[0] // 2
        right = [s for s, b in texts() if b[0] >= half - 20 and len(s) > 8]
        expect(bool(right), f'translations in the right half: {right[:4]}')
        app_log('translation')
        tap('Chia đôi trên', 'Chia đôi trái', 'Bỏ chia đôi', wait=8)
        time.sleep(4)
        page('one above the other')
    finally:
        stop.set()


def offline():
    d.app_stop(PKG)
    install()
    sh('svc', 'wifi', 'disable')
    sh('svc', 'data', 'disable')
    time.sleep(5)
    try:
        record()
        tap('Cài đặt')
        tap('Tải về (khoảng')
        for n in range(4):
            page(f'no network, {n * 25} s after asking for the pack', picture=n in (0, 3))
            time.sleep(25)
    finally:
        sh('svc', 'wifi', 'enable')
        sh('svc', 'data', 'enable')
    time.sleep(60)
    page('a minute after the network came back')
    app_log('no network')


subprocess.run(['adb', 'root'], check=True)
time.sleep(3)
subprocess.run(['adb', 'wait-for-device'], check=True)
sh('setprop', 'persist.sys.locale', 'vi-VN')
sh('stop')
sh('start')
time.sleep(10)
while sh('getprop', 'sys.boot_completed') != '1' or not sh('pm', 'path', 'android'):
    time.sleep(2)
time.sleep(15)
sh('svc', 'power', 'stayon', 'true')
sh('input', 'keyevent', 'KEYCODE_WAKEUP')
sh('wm', 'dismiss-keyguard')
log('language of the phone:', sh('getprop', 'persist.sys.locale'))
d = u2.connect()
for part in (translate, offline):
    try:
        part()
    except Exception as e:
        problems.append(f'{part.__name__}: {e}')
        log('stopped:', repr(e))
        try:
            page(f'where {part.__name__} stopped')
            app_log(part.__name__)
        except Exception as e2:
            log(e2)
print('PROBLEMS:', *(problems or ['none']), sep='\n  ')
sys.exit(1 if problems else 0)
