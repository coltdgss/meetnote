#!/usr/bin/env python3
"""Builds the offline Japanese-Vietnamese dictionary used by the app.

The result is one SQLite file (assets/dict/dict.db) made from open data:

- JMdict (EDRDG, CC BY-SA 4.0) in the JSON form of scriptin/jmdict-simplified:
  Japanese words, readings and English meanings.
- Vietnamese Wiktionary, extracted by kaikki.org/wiktextract (CC BY-SA):
  Vietnamese meanings of Japanese words, and Vietnamese words with their
  Japanese translations.
- Unihan (Unicode, Unicode License v3), field kVietnamese: the Vietnamese
  (Han-Viet) reading of each kanji.
- Tatoeba (CC BY 2.0 FR): Japanese sentences with Vietnamese translations.

Every source is optional: one that cannot be downloaded is skipped with a
warning, so a network problem never breaks the APK build. When no source at
all could be read, no file is written and the app simply has no dictionary.

Usage: python3 tool/build_dict.py OUT_DIR [--src DIR]
--src reads already-downloaded files from DIR instead of the network (used
by tests): jmdict.json, Unihan_Readings.txt, viwiktionary.jsonl,
jpn_sentences.tsv, vie_sentences.tsv, jpn-vie_links.tsv.
"""

import argparse
import bz2
import datetime
import gzip
import io
import json
import os
import re
import sqlite3
import sys
import urllib.request
import zipfile

UA = {"User-Agent": "meetnote-dictionary-builder/1.0"}
JMDICT_API = "https://api.github.com/repos/scriptin/jmdict-simplified/releases/latest"
UNIHAN_URL = "https://www.unicode.org/Public/UCD/latest/ucd/Unihan.zip"
WIKT_URL = "https://kaikki.org/viwiktionary/raw-wiktextract-data.jsonl.gz"
TATOEBA = "https://downloads.tatoeba.org/exports/per_language/"

MAX_SENSES = 4
MAX_GLOSSES = 3
MAX_EXAMPLES = 30000

KANA = re.compile(r"^[぀-ヿーｦ-ﾟ・ー]+$")
HAN = re.compile(r"[㐀-鿿豈-﫿]")


def log(msg):
    print(f"[dict] {msg}", flush=True)


def fetch(url, headers=None):
    req = urllib.request.Request(url, headers={**UA, **(headers or {})})
    with urllib.request.urlopen(req, timeout=300) as r:
        return r.read()


def src_file(src, name):
    if not src:
        return None
    p = os.path.join(src, name)
    return p if os.path.exists(p) else None


# ---------------------------------------------------------------- JMdict


_release = None


def jmdict_release_json(pattern, label):
    """Downloads one JSON file of the latest jmdict-simplified release."""
    global _release
    if _release is None:
        headers = {"Accept": "application/vnd.github+json"}
        token = os.environ.get("GITHUB_TOKEN")
        if token:
            headers["Authorization"] = f"Bearer {token}"
        _release = json.loads(fetch(JMDICT_API, headers))
    asset = next(a for a in _release["assets"] if re.match(pattern, a["name"]))
    log(f"{label} {asset['name']}")
    data = fetch(asset["browser_download_url"])
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        name = next(n for n in z.namelist() if n.endswith(".json"))
        return json.loads(z.read(name))


def load_jmdict(src):
    p = src_file(src, "jmdict.json")
    if p:
        with open(p, encoding="utf-8") as f:
            return json.load(f)
    if src:
        return None
    return jmdict_release_json(r"^jmdict-eng-\d.*\.json\.zip$", "JMdict")


# ---------------------------------------------------------------- JMnedict

# Name kinds worth knowing in meetings: people, companies and organisations,
# products and places.
NAME_TYPES = {
    "surname", "given", "fem", "masc", "person", "company", "organization",
    "product", "place",
}


def load_names(src):
    """JMnedict (EDRDG, CC BY-SA 4.0): (kanji, kana, type, romanized)."""
    p = src_file(src, "jmnedict.json")
    if p:
        with open(p, encoding="utf-8") as f:
            jm = json.load(f)
    elif src:
        return []
    else:
        jm = jmdict_release_json(r"^jmnedict-all-\d.*\.json\.zip$", "JMnedict")
    out = []
    for w in jm.get("words", []):
        tr = w.get("translation", [])
        types = [t for x in tr for t in x.get("type", []) if t in NAME_TYPES]
        if not types:
            continue
        en = next(
            (g["text"] for x in tr for g in x.get("translation", []) if g.get("lang", "eng") == "eng"),
            "",
        )
        for k in w.get("kanji", []):
            kana = next(
                (
                    r["text"]
                    for r in w.get("kana", [])
                    if "*" in r.get("appliesToKanji", ["*"]) or k["text"] in r.get("appliesToKanji", [])
                ),
                "",
            )
            if kana:
                out.append((k["text"], kana, types[0], en[:60]))
    return out


def jmdict_rows(jm):
    for w in jm.get("words", []):
        kanji = [k["text"] for k in w.get("kanji", [])]
        kana = [k["text"] for k in w.get("kana", [])]
        common = any(k.get("common") for k in w.get("kanji", []) + w.get("kana", []))
        senses = []
        pos = ""
        for s in w.get("sense", [])[:MAX_SENSES]:
            gl = [g["text"] for g in s.get("gloss", []) if g.get("lang", "eng") == "eng"]
            if gl:
                senses.append(", ".join(gl[:MAX_GLOSSES]))
            if not pos:
                pos = ",".join(s.get("partOfSpeech", []))
        if (kanji or kana) and senses:
            yield int(w["id"]), kanji, kana, common, pos, "\n".join(senses)


# ---------------------------------------------------------------- Unihan


def load_unihan(src):
    p = src_file(src, "Unihan_Readings.txt")
    if p:
        with open(p, encoding="utf-8") as f:
            text = f.read()
    elif src:
        return {}
    else:
        with zipfile.ZipFile(io.BytesIO(fetch(UNIHAN_URL))) as z:
            text = z.read("Unihan_Readings.txt").decode("utf-8")
    out = {}
    for line in text.splitlines():
        if line.startswith("#") or "\tkVietnamese\t" not in line:
            continue
        code, _, value = line.split("\t", 2)
        out[chr(int(code[2:], 16))] = value.split()[0]
    return out


# ---------------------------------------------------------------- Wiktionary


def wikt_lines(src):
    p = src_file(src, "viwiktionary.jsonl")
    if p:
        with open(p, encoding="utf-8") as f:
            yield from f
        return
    if src:
        return
    req = urllib.request.Request(WIKT_URL, headers=UA)
    with urllib.request.urlopen(req, timeout=600) as r:
        with gzip.open(r, "rt", encoding="utf-8") as f:
            yield from f


def glosses(entry):
    out = []
    for s in entry.get("senses", []):
        g = "; ".join(x.strip() for x in s.get("glosses", []) if x.strip())
        if g and g not in out:
            out.append(g[:200])
        if len(out) >= MAX_SENSES:
            break
    return out


def kana_readings(entry):
    out = []
    for f in entry.get("forms", []):
        v = (f.get("form") or "").strip()
        if KANA.match(v) and v not in out:
            out.append(v)
    for s in entry.get("sounds", []):
        v = (s.get("other") or "").strip()
        if KANA.match(v) and v not in out:
            out.append(v)
    return out


def load_wikt(src):
    ja, vi = [], []
    for line in wikt_lines(src):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        code = e.get("lang_code")
        if code not in ("ja", "vi"):
            continue
        word = (e.get("word") or "").strip()
        g = glosses(e)
        if not word or not g:
            continue
        if code == "ja":
            ja.append((word, kana_readings(e), e.get("pos", ""), g))
        else:
            tr = []
            for t in e.get("translations", []):
                w = (t.get("word") or "").strip()
                if t.get("lang_code") == "ja" and w and w not in tr:
                    tr.append(w)
            vi.append((word, e.get("pos", ""), g, tr[:6]))
    return ja, vi


# ---------------------------------------------------------------- Tatoeba


def tatoeba_tsv(src, name, lang_dir):
    p = src_file(src, name)
    if p:
        with open(p, encoding="utf-8") as f:
            return f.read()
    if src:
        return ""
    return bz2.decompress(fetch(f"{TATOEBA}{lang_dir}/{name}.bz2")).decode("utf-8")


def load_tatoeba(src):
    links = []
    for line in tatoeba_tsv(src, "jpn-vie_links.tsv", "jpn").splitlines():
        a, _, b = line.partition("\t")
        if a.isdigit() and b.strip().isdigit():
            links.append((int(a), int(b)))
    if not links:
        return []
    need_ja = {a for a, _ in links}
    need_vi = {b for _, b in links}

    def sentences(name, lang_dir, need):
        out = {}
        for line in tatoeba_tsv(src, name, lang_dir).splitlines():
            parts = line.split("\t")
            if len(parts) >= 3 and parts[0].isdigit() and int(parts[0]) in need:
                out[int(parts[0])] = parts[2].strip()
        return out

    ja = sentences("jpn_sentences.tsv", "jpn", need_ja)
    vi = sentences("vie_sentences.tsv", "vie", need_vi)
    seen = set()
    pairs = []
    for a, b in links:
        if a in ja and b in vi and a not in seen:
            seen.add(a)
            pairs.append((ja[a], vi[b]))
    return pairs[:MAX_EXAMPLES]


# ---------------------------------------------------------------- romaji

_KANA_ROMAJI = dict(
    zip(
        "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめも"
        "やゆよらりるれろわをんがぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽ"
        "ぁぃぅぇぉゃゅょゎ",
        "a i u e o ka ki ku ke ko sa shi su se so ta chi tsu te to na ni nu ne no "
        "ha hi fu he ho ma mi mu me mo ya yu yo ra ri ru re ro wa o n ga gi gu ge go "
        "za ji zu ze zo da ji zu de do ba bi bu be bo pa pi pu pe po "
        "a i u e o ya yu yo wa".split(),
    )
)


def to_hiragana(s):
    return "".join(chr(ord(c) - 0x60) if "\u30a1" <= c <= "\u30f6" else c for c in s)


def romaji(kana):
    """Hepburn romaji without long-vowel marks: かいぎ -> kaigi,
    しゃちょう -> shachou. None when the text is not plain kana."""
    h = to_hiragana(kana)
    out = []
    i = 0
    while i < len(h):
        c = h[i]
        nxt = h[i + 1] if i + 1 < len(h) else ""
        if c == "っ":
            r = _KANA_ROMAJI.get(nxt)
            if not r:
                return None
            out.append(r[0])
        elif c == "ー":
            if not out:
                return None
            out.append(out[-1][-1])
        elif c in _KANA_ROMAJI:
            r = _KANA_ROMAJI[c]
            if nxt in "ゃゅょ" and nxt and r.endswith("i") and c not in "いぃ":
                base = r[:-1]
                small = _KANA_ROMAJI[nxt]
                r = base + small[1:] if base in ("sh", "ch", "j") else base + small
                i += 1
            out.append(r)
        else:
            return None
        i += 1
    return "".join(out)


# ---------------------------------------------------------------- build


SCHEMA = """
CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT) WITHOUT ROWID;
CREATE TABLE ja(id INTEGER PRIMARY KEY, kanji TEXT, kana TEXT, common INTEGER,
                pos TEXT, en TEXT, vi TEXT);
CREATE TABLE ja_key(k TEXT, id INTEGER);
CREATE TABLE vi(id INTEGER PRIMARY KEY, k TEXT, word TEXT, pos TEXT, gloss TEXT, ja TEXT);
CREATE TABLE han(ch TEXT PRIMARY KEY, hv TEXT) WITHOUT ROWID;
CREATE TABLE ex(id INTEGER PRIMARY KEY, ja TEXT, vi TEXT);
CREATE TABLE romaji(k TEXT, id INTEGER);
CREATE TABLE name(k TEXT, kana TEXT, type TEXT, en TEXT);
"""


def try_source(name, fn, empty):
    try:
        return fn()
    except Exception as e:  # noqa: BLE001 - every source is optional
        log(f"WARNING: {name} skipped: {e}")
        return empty


def build(out_dir, src=None):
    jm = try_source("JMdict", lambda: load_jmdict(src), None)
    han = try_source("Unihan", lambda: load_unihan(src), {})
    wja, wvi = try_source("Wiktionary", lambda: load_wikt(src), ([], []))
    ex = try_source("Tatoeba", lambda: load_tatoeba(src), [])
    names = try_source("JMnedict", lambda: load_names(src), [])
    if not jm and not wja and not wvi:
        log("no dictionary source could be read; nothing written")
        return False

    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, "dict.db")
    tmp = path + ".tmp"
    if os.path.exists(tmp):
        os.remove(tmp)
    db = sqlite3.connect(tmp)
    db.executescript(SCHEMA)

    entries = {}  # id -> [kanji, kana, common, pos, en, vi]
    keys = {}  # key -> [ids]

    def add_keys(i, forms):
        for f in forms:
            ids = keys.setdefault(f, [])
            if i not in ids:
                ids.append(i)

    if jm:
        for i, kanji, kana, common, pos, en in jmdict_rows(jm):
            entries[i] = [kanji, kana, common, pos, en, []]
            add_keys(i, kanji + kana)

    next_id = 90_000_000
    for word, readings, pos, g in wja:
        ids = keys.get(word, [])
        # Prefer the JMdict entry that also shares a reading.
        match = [i for i in ids if set(readings) & set(entries[i][1])] or ids
        if match:
            vi_list = entries[match[0]][5]
            vi_list.extend(x for x in g if x not in vi_list)
        else:
            kanji = [] if KANA.match(word) else [word]
            kana = readings if kanji else [word]
            entries[next_id] = [kanji, kana, False, pos, "", list(g)]
            add_keys(next_id, kanji + kana)
            next_id += 1

    db.executemany(
        "INSERT INTO ja VALUES (?,?,?,?,?,?,?)",
        (
            (
                i,
                "、".join(e[0]),
                "、".join(e[1]),
                1 if e[2] else 0,
                e[3],
                e[4],
                "\n".join(e[5][:MAX_SENSES]),
            )
            for i, e in entries.items()
        ),
    )
    db.executemany(
        "INSERT INTO ja_key VALUES (?,?)",
        ((k, i) for k, ids in keys.items() for i in ids),
    )
    db.executemany(
        "INSERT INTO vi(k, word, pos, gloss, ja) VALUES (?,?,?,?,?)",
        ((w.lower(), w, p, "\n".join(g), "、".join(tr)) for w, p, g, tr in wvi),
    )
    # Romaji of common words written with kanji, to spot Japanese words that
    # speech recognition wrote in Latin letters inside Vietnamese speech
    # ("kaizen", "kaigi"). Katakana loanwords are left out: their romaji
    # often looks like English.
    db.executemany(
        "INSERT INTO romaji VALUES (?,?)",
        {
            (r, i)
            for i, e in entries.items()
            if e[2] and e[0]
            for k in e[1][:2]
            if (r := romaji(k)) and len(r) >= 5
        },
    )
    db.executemany("INSERT INTO name VALUES (?,?,?,?)", names)
    db.executemany("INSERT INTO han VALUES (?,?)", han.items())
    db.executemany("INSERT INTO ex(ja, vi) VALUES (?,?)", ex)
    db.execute("CREATE INDEX ja_key_k ON ja_key(k)")
    db.execute("CREATE INDEX vi_k ON vi(k)")
    db.execute("CREATE INDEX romaji_k ON romaji(k)")
    db.execute("CREATE INDEX name_k ON name(k)")

    version = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M%S")
    meta = {
        "version": version,
        "jmdict": f"{jm.get('version', '')} {jm.get('dictDate', '')}".strip() if jm else "",
        "ja_entries": str(len(entries)),
        "vi_entries": str(len(wvi)),
        "han": str(len(han)),
        "examples": str(len(ex)),
        "names": str(len(names)),
        "wiktionary_ja": str(len(wja)),
    }
    db.executemany("INSERT INTO meta VALUES (?,?)", meta.items())
    db.commit()
    db.execute("VACUUM")
    db.close()
    os.replace(tmp, path)
    with open(os.path.join(out_dir, "dict_version.txt"), "w") as f:
        f.write(version)
    size = os.path.getsize(path) / 1e6
    log(f"wrote {path} ({size:.1f} MB): {meta}")
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out_dir")
    ap.add_argument("--src")
    a = ap.parse_args()
    build(a.out_dir, a.src)
    return 0


if __name__ == "__main__":
    sys.exit(main())
