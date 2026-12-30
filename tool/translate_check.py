#!/usr/bin/env python3
"""Uses live translation the way a user does, on a booted emulator.

translate_check.py <release apk> <folder with the speech packs>

The phone is in Vietnamese and the app follows it. Someone speaks Vietnamese
and Japanese into the microphone. The packs are asked for without a network
first, then with one; the split view has to show both languages and their
translations. Every page is written to the log.
"""
import base64, io, os, re, subprocess, sys, tempfile, threading, time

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
RATE = 16000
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
    tap('Ghi âm')
    # "Did everyone agree?" is asked before every recording.
    tap('Mọi người đã đồng ý')
    time.sleep(6)
    page('recording')


def speech():
    """Vietnamese and Japanese in turn, with pauses, as 16-bit sound."""
    out = b''
    for w in (f'{ASR}/{VI}/test_wavs/0.wav', f'{ASR}/{JA}/test_wavs/ja.wav', f'{ASR}/{VI}/test_wavs/1.wav'):
        out += subprocess.run(
            ['ffmpeg', '-v', 'error', '-i', w, '-ac', '1', '-ar', str(RATE), '-f', 's16le', '-'],
            check=True, capture_output=True).stdout
        out += bytes(2 * RATE * 5 // 2)
    return out


def talk(stop):
    """Speaks into the emulator's microphone until [stop]."""
    proto = f"{os.environ.get('ANDROID_HOME', '/usr/local/lib/android/sdk')}/emulator/lib"
    made = tempfile.mkdtemp()
    subprocess.run([sys.executable, '-m', 'grpc_tools.protoc', f'-I{proto}', f'--python_out={made}',
                    f'--grpc_python_out={made}', 'emulator_controller.proto'], check=True)
    sys.path.insert(0, made)
    import grpc
    import emulator_controller_pb2 as pb
    import emulator_controller_pb2_grpc as rpc
    sound, step = speech(), RATE // 50 * 2
    form = pb.AudioFormat(samplingRate=RATE, channels=pb.AudioFormat.Mono, format=pb.AudioFormat.AUD_FMT_S16)

    def packets():
        t0, n = time.time(), 0
        while not stop.is_set():
            at = n * step % (len(sound) - step)
            yield pb.AudioPacket(format=form, audio=sound[at:at + step])
            n += 1
            time.sleep(max(0, t0 + n * .02 - time.time()))

    log('microphone: speaks,', len(sound) // RATE // 2, 's of sound')
    while not stop.is_set():
        try:
            rpc.EmulatorControllerStub(grpc.insecure_channel('localhost:8554')).injectAudio(packets())
        except grpc.RpcError as e:
            log('microphone:', e.code(), e.details())
            time.sleep(2)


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


def loading():
    return shows('Đang tải') or shows('Tải về (khoảng')


def translate():
    install()
    stop = threading.Event()
    record()
    threading.Thread(target=talk, args=(stop,), daemon=True).start()
    try:
        time.sleep(30)
        page('speech, no translation pack yet')
        tap('Cài đặt')
        seen = page('the sheet behind the gear')
        expect(any(s.startswith('Dịch sang: Tiếng Việt') for s in seen), 'the sheet opens, in Vietnamese as the phone')
        expect(not any('Phần này đang bị lỗi' in s for s in seen), 'no part of the sheet is broken')

        sh('svc', 'wifi', 'disable')
        sh('svc', 'data', 'disable')
        time.sleep(5)
        tap('Tải về (khoảng')
        for n in range(4):
            page(f'no network, {n * 25} s after asking for the pack', picture=n in (0, 3))
            time.sleep(25)
        expect(shows('không có mạng'), 'without a network the sheet says so')
        d.press('back')
        time.sleep(3)
        page('no network, side by side')
        expect(shows('không có mạng'), 'without a network the empty half says so')
        tap('Cài đặt')
        sh('svc', 'wifi', 'enable')
        sh('svc', 'data', 'enable')
        t0 = time.time()
        time.sleep(20)
        page('the network is back')
        if not shows('Đang tải') and shows('Tải về (khoảng'):
            tap('Tải về (khoảng')
        while time.time() - t0 < 300 and loading():
            time.sleep(3)
        page('after the download')
        expect(not loading(), f'both packs installed, {time.time() - t0:.0f} s after the network came back')
        d.press('back')
        time.sleep(45)
        page('side by side')
        # A line and its translation are one label: "line / translation / …".
        rows = [t.split(' / ') for t, _ in texts() if ' / ' in t]
        kana = lambda t: re.search('[ぁ-ヿ]', t) is not None
        expect(any(kana(r[0]) and not kana(r[1]) and len(r[1]) > 3 for r in rows), 'a Japanese line is translated')
        expect(any(not kana(r[0]) and kana(r[1]) for r in rows), 'a Vietnamese line is translated')
        app_log('translation')
        tap('Chia đôi trên')
        time.sleep(20)
        page('one above the other')
        tap('Bỏ chia đôi')
        time.sleep(4)
        page('not split')
    finally:
        stop.set()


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
for part in (translate,):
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
