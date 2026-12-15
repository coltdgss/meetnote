#!/usr/bin/env python3
"""Small helper the emulator check talks to (http://10.0.2.2:8765 from the
emulator). Runs only on the CI machine, for the length of the check.

GET  /files/NAME      a file from the speech folder
POST /shot/NAME       saves a screenshot (PNG) to OUT/shots/NAME.png
POST /result          appends one JSON line to OUT/results.jsonl
GET  /adb/grant       grants the app the microphone and notifications
GET  /adb/mail_apps   apps that open mailto: links
GET  /adb/fake_mail   installs the stand-in mail app (test APK)
GET  /adb/mail_seen   what the stand-in mail app received
GET  /adb/gmail_off, /adb/gmail_on   turns Gmail off and back on
GET  /adb/back        presses Back
GET  /adb/front       brings the app back to the front
GET  /adb/screencap/NAME   saves the whole phone screen to OUT/shots

Usage: emulator_helper.py SPEECH_DIR OUT_DIR FAKE_MAIL_APK
"""
import http.server
import json
import os
import subprocess
import sys

SPEECH, OUT, FAKE_APK = sys.argv[1], sys.argv[2], sys.argv[3]
APP = 'com.meetnote.lite'
TEST = 'com.meetnote.lite.test'
GMAIL = 'com.google.android.gm'
os.makedirs(os.path.join(OUT, 'shots'), exist_ok=True)


def adb(*args):
    p = subprocess.run(['adb', *args], capture_output=True, text=True, timeout=300)
    return (p.stdout + p.stderr).strip()


def adb_cmd(name):
    if name == 'grant':
        out = []
        for perm in ['android.permission.RECORD_AUDIO',
                     'android.permission.POST_NOTIFICATIONS']:
            out.append(adb('shell', 'pm', 'grant', APP, perm))
        out.append(adb('shell', 'dumpsys', 'deviceidle', 'whitelist', '+' + APP))
        return '\n'.join(out)
    if name == 'mail_apps':
        sdk = adb('shell', 'getprop', 'ro.build.version.sdk')
        if sdk.isdigit() and int(sdk) >= 26:
            return adb('shell', 'cmd', 'package', 'query-activities', '--brief',
                       '-a', 'android.intent.action.SENDTO', '-d', 'mailto:a@b.c')
        return 'sdk ' + sdk
    if name == 'gmail_off':
        return adb('shell', 'pm', 'disable-user', '--user', '0', GMAIL)
    if name == 'gmail_on':
        return adb('shell', 'pm', 'enable', GMAIL)
    if name == 'front':
        return adb('shell', 'am', 'start', '-a', 'android.intent.action.MAIN',
                   '-c', 'android.intent.category.LAUNCHER', '-n', APP + '/.MainActivity')
    if name == 'logcat_mail':
        out = adb('logcat', '-d', '-t', '3000')
        keep = [l for l in out.splitlines()
                if any(k in l for k in ('SENDTO', 'FakeMail', 'mailto', 'AndroidRuntime', 'meetnote.lite.test'))]
        return '\n'.join(keep[-40:])
    if name == 'back':
        return adb('shell', 'input', 'keyevent', '4')
    if name.startswith('screencap/'):
        # The whole phone screen, for apps the test cannot see (a mail app).
        shot = name[len('screencap/'):].replace('/', '_') + '.png'
        p = subprocess.run(['adb', 'exec-out', 'screencap', '-p'], capture_output=True, timeout=60)
        with open(os.path.join(OUT, 'shots', shot), 'wb') as f:
            f.write(p.stdout)
        return 'saved %s (%d bytes)' % (shot, len(p.stdout))
    if name == 'fake_mail':
        return adb('install', '-r', '-t', FAKE_APK)
    if name == 'mail_seen':
        return adb('shell', 'run-as', TEST, 'cat', 'files/mail.txt')
    return 'unknown'


class H(http.server.BaseHTTPRequestHandler):
    def _send(self, code, body, ctype='text/plain; charset=utf-8'):
        data = body if isinstance(body, bytes) else body.encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        p = self.path
        if p.startswith('/files/'):
            name = os.path.basename(p[len('/files/'):])
            path = os.path.join(SPEECH, name)
            if not os.path.isfile(path):
                return self._send(404, 'missing')
            with open(path, 'rb') as f:
                return self._send(200, f.read(), 'application/octet-stream')
        if p.startswith('/adb/'):
            out = adb_cmd(p[len('/adb/'):])
            print('ADB', p, '->', out[:400], flush=True)
            return self._send(200, out)
        return self._send(404, 'no')

    def do_POST(self):
        n = int(self.headers.get('Content-Length', '0'))
        body = self.rfile.read(n)
        if self.path.startswith('/shot/'):
            name = os.path.basename(self.path[len('/shot/'):])
            with open(os.path.join(OUT, 'shots', name + '.png'), 'wb') as f:
                f.write(body)
            return self._send(200, 'ok')
        if self.path == '/result':
            line = body.decode('utf-8').strip()
            with open(os.path.join(OUT, 'results.jsonl'), 'a', encoding='utf-8') as f:
                f.write(line + '\n')
            print('RESULT', line[:2000], flush=True)
            return self._send(200, 'ok')
        return self._send(404, 'no')

    def log_message(self, *a):
        pass


http.server.ThreadingHTTPServer(('0.0.0.0', 8765), H).serve_forever()
