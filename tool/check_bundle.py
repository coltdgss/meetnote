"""Fails when a Google Play bundle (or an APK, or any file) contains the
instructions for the AI, which only the server may have
(lib/services/prompt_book.dart).

Usage: python3 tool/check_bundle.py <app.aab>
"""

import json
import pathlib
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
# In every build: shows that the code was looked at at all.
CONTROL = b'meetnote/app_check'


def main(path: str) -> None:
    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as z:
            data = [z.read(n) for n in z.namelist() if n.endswith('libapp.so')]
    else:
        data = [pathlib.Path(path).read_bytes()]
    if not data or not all(CONTROL in d for d in data):
        sys.exit(f'{path}: the app code was not found, nothing was checked')
    book = json.loads((ROOT / 'server/src/prompts.json').read_text(encoding='utf-8'))
    found = set()
    for name, text in book.items():
        for line in text.splitlines():
            for piece in line.split('{'):
                piece = piece[2:].strip()
                if len(piece) < 30:
                    continue
                forms = (piece.encode('latin-1', 'ignore'), piece.encode('utf-8'), piece.encode('utf-16-le'))
                if any(f in d for f in forms for d in data):
                    found.add(name)
    if found:
        sys.exit(f'{path} contains instructions for the AI: {", ".join(sorted(found))}')
    print(f'{path}: none of the {len(book)} instructions for the AI is in it')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
