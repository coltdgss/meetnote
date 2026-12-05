"""Checks tool/build_dict.py on tiny sample files in the real source formats.

Run: python3 -I tool/test_build_dict.py
"""

import json
import os
import sqlite3
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_dict  # noqa: E402

JMDICT = {
    "version": "3.6.2",
    "dictDate": "2026-09-21",
    "words": [
        {
            "id": "1202680",
            "kanji": [{"common": True, "text": "会議", "tags": []}],
            "kana": [{"common": True, "text": "かいぎ", "tags": []}],
            "sense": [
                {
                    "partOfSpeech": ["n", "vs"],
                    "gloss": [
                        {"lang": "eng", "text": "meeting"},
                        {"lang": "eng", "text": "conference"},
                    ],
                }
            ],
        },
        {
            "id": "1000220",
            "kanji": [],
            "kana": [{"common": False, "text": "ありがとう", "tags": []}],
            "sense": [{"partOfSpeech": ["int"], "gloss": [{"lang": "eng", "text": "thank you"}]}],
        },
    ],
}

WIKT = [
    {"word": "会議", "lang": "Tiếng Nhật", "lang_code": "ja", "pos": "noun",
     "forms": [{"form": "かいぎ"}], "senses": [{"glosses": ["Cuộc họp, hội nghị."]}]},
    {"word": "東京", "lang": "Tiếng Nhật", "lang_code": "ja", "pos": "name",
     "sounds": [{"other": "とうきょう"}], "senses": [{"glosses": ["Tokyo, thủ đô Nhật Bản."]}]},
    {"word": "họp", "lang": "Tiếng Việt", "lang_code": "vi", "pos": "verb",
     "senses": [{"glosses": ["Tụ tập lại để bàn bạc."]}],
     "translations": [{"lang_code": "ja", "word": "会議"}, {"lang_code": "en", "word": "meet"}]},
    {"word": "meeting", "lang": "Tiếng Anh", "lang_code": "en", "pos": "noun",
     "senses": [{"glosses": ["cuộc họp"]}]},
]

JMNEDICT = {
    "words": [
        {"id": "5000001", "kanji": [{"text": "田中", "tags": []}],
         "kana": [{"text": "たなか", "tags": [], "appliesToKanji": ["*"]}],
         "translation": [{"type": ["surname"], "related": [], "translation": [{"lang": "eng", "text": "Tanaka"}]}]},
        {"id": "5000002", "kanji": [{"text": "新宿駅", "tags": []}],
         "kana": [{"text": "しんじゅくえき", "tags": [], "appliesToKanji": ["*"]}],
         "translation": [{"type": ["station"], "related": [], "translation": [{"lang": "eng", "text": "Shinjuku Station"}]}]},
    ]
}

UNIHAN = "# comment\nU+4F1A\tkVietnamese\thội\nU+8B70\tkVietnamese\tnghị\nU+4F1A\tkMandarin\thuì\n"


def main():
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "src")
        out = os.path.join(d, "out")
        os.makedirs(src)
        with open(os.path.join(src, "jmdict.json"), "w", encoding="utf-8") as f:
            json.dump(JMDICT, f, ensure_ascii=False)
        with open(os.path.join(src, "jmnedict.json"), "w", encoding="utf-8") as f:
            json.dump(JMNEDICT, f, ensure_ascii=False)
        with open(os.path.join(src, "viwiktionary.jsonl"), "w", encoding="utf-8") as f:
            for e in WIKT:
                f.write(json.dumps(e, ensure_ascii=False) + "\n")
        with open(os.path.join(src, "Unihan_Readings.txt"), "w", encoding="utf-8") as f:
            f.write(UNIHAN)
        with open(os.path.join(src, "jpn_sentences.tsv"), "w", encoding="utf-8") as f:
            f.write("10\tjpn\t会議は三時からです。\n11\tjpn\t使わない\n")
        with open(os.path.join(src, "vie_sentences.tsv"), "w", encoding="utf-8") as f:
            f.write("20\tvie\tCuộc họp bắt đầu lúc ba giờ.\n")
        with open(os.path.join(src, "jpn-vie_links.tsv"), "w", encoding="utf-8") as f:
            f.write("10\t20\n11\t99\n")

        assert build_dict.build(out, src)
        db = sqlite3.connect(os.path.join(out, "dict.db"))
        row = db.execute(
            "SELECT kanji, kana, common, pos, en, vi FROM ja "
            "JOIN ja_key USING(id) WHERE k = '会議'"
        ).fetchall()
        assert row == [("会議", "かいぎ", 1, "n,vs", "meeting, conference", "Cuộc họp, hội nghị.")], row
        # A Wiktionary word missing from JMdict becomes its own entry.
        row = db.execute(
            "SELECT kanji, kana, en, vi FROM ja JOIN ja_key USING(id) WHERE k = 'とうきょう'"
        ).fetchall()
        assert row == [("東京", "とうきょう", "", "Tokyo, thủ đô Nhật Bản.")], row
        assert db.execute("SELECT word, ja FROM vi WHERE k = 'họp'").fetchall() == [("họp", "会議")]
        assert db.execute("SELECT count(*) FROM vi").fetchone() == (1,)
        assert dict(db.execute("SELECT * FROM han")) == {"会": "hội", "議": "nghị"}
        assert db.execute("SELECT ja, vi FROM ex").fetchall() == [
            ("会議は三時からです。", "Cuộc họp bắt đầu lúc ba giờ.")
        ]
        assert db.execute("SELECT k, id FROM romaji").fetchall() == [("kaigi", 1202680)]
        for kana, want in [("しゃちょう", "shachou"), ("きっぷ", "kippu"), ("ほうれんそう", "hourensou"),
                           ("じゅぎょう", "jugyou"), ("ちゃ", "cha"), ("ラーメン", "raamen"), ("abc", None)]:
            assert build_dict.romaji(kana) == want, (kana, build_dict.romaji(kana))
        assert db.execute("SELECT * FROM name").fetchall() == [("田中", "たなか", "surname", "Tanaka")]
        meta = dict(db.execute("SELECT * FROM meta"))
        assert meta["jmdict"] == "3.6.2 2026-09-21", meta
        assert os.path.exists(os.path.join(out, "dict_version.txt"))

        # No source at all: nothing is written and the build does not fail.
        empty = os.path.join(d, "empty")
        os.makedirs(empty)
        assert not build_dict.build(os.path.join(d, "none"), empty)
        assert not os.path.exists(os.path.join(d, "none", "dict.db"))
    print("build_dict tests passed")


if __name__ == "__main__":
    main()
