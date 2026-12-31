"""Writes lib/japanese_kanji.dart: every Han character that a Japanese
character set can hold (Windows-31J, JIS X 0213:2004). Characters outside
it, such as simplified Chinese 现 or 这, are not written in Japanese.

Run from lite/:  python3 tool/gen_japanese_kanji.py
"""

CODECS = ('cp932', 'euc_jis_2004', 'shift_jis_2004', 'iso2022_jp_2004')
RANGES = [
    (0x2E80, 0x2FDF), (0x3005, 0x3007), (0x3021, 0x3029), (0x3038, 0x303B),
    (0x3400, 0x4DBF), (0x4E00, 0x9FFF), (0xF900, 0xFAFF), (0x20000, 0x2FFFF),
]


def japanese(c):
    for codec in CODECS:
        try:
            c.encode(codec)
            return True
        except UnicodeError:
            pass
    return False


chars = ''.join(chr(cp) for a, b in RANGES for cp in range(a, b + 1)
                if japanese(chr(cp)))
lines = [chars[i:i + 80] for i in range(0, len(chars), 80)]
with open('lib/japanese_kanji.dart', 'w', encoding='utf-8') as f:
    f.write('// Made by tool/gen_japanese_kanji.py. Do not edit.\n\n')
    f.write('/// Han characters that Japanese character sets hold '
            '(Windows-31J, JIS X 0213:2004).\n')
    f.write('const String japaneseKanji =\n')
    f.write('\n'.join(f"    '{l}'" for l in lines))
    f.write(';\n')
print(len(chars), 'characters')
