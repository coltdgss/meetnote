"""Builds the public legal pages from assets/legal/*.md.

Usage: python3 tool/legal_pages.py <out_dir>

The texts use the small Markdown subset that lib/legal.dart reads:
`#`/`##` headings, `- ` bullets, paragraphs and **bold**. Bare https://
addresses become links. Output (served by .github/workflows/pages.yml at
https://coltdgss.github.io/meetnote/):

  index.html                 links to every document
  privacy.html, terms.html   English (the text that prevails)
  privacy-vi.html, ...       Vietnamese and Japanese translations
"""

import html
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LANGS = [('en', 'English'), ('vi', 'Tiếng Việt'), ('ja', '日本語')]
DOCS = ['privacy', 'terms']
PUBLISHER = 'GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD)'

CSS = """
body{font-family:system-ui,-apple-system,'Segoe UI',Roboto,'Noto Sans',
'Noto Sans JP',sans-serif;max-width:760px;margin:0 auto;padding:24px 16px 64px;
line-height:1.6;color:#1b1b1f;background:#fff}
h1{font-size:1.7em;line-height:1.3}h2{font-size:1.2em;margin-top:1.8em}
a{color:#0b57d0}nav{font-size:.95em;margin-bottom:24px}
nav a,nav b{margin-right:14px}.meta{color:#5f6368}
footer{margin-top:48px;color:#5f6368;font-size:.9em}
@media (prefers-color-scheme:dark){body{background:#121316;color:#e3e3e8}
a{color:#a8c7fa}.meta,footer{color:#9aa0a6}}
"""


def page_name(doc: str, lang: str) -> str:
    return f'{doc}.html' if lang == 'en' else f'{doc}-{lang}.html'


def inline(text: str) -> str:
    out = html.escape(text, quote=False)
    out = re.sub(r'\*\*(.+?)\*\*', r'<strong>\1</strong>', out)
    return re.sub(
        r'(https://[^\s<)（）]+[^\s<)（）.,;:])',
        r'<a href="\1">\1</a>',
        out,
    )


def body(md: str) -> tuple[str, str]:
    """(title, html) of one document."""
    title, parts, para, bullets = '', [], [], []

    def flush():
        if para:
            cls = ' class="meta"' if len(parts) == 1 else ''
            parts.append(f'<p{cls}>{inline(" ".join(para))}</p>')
            para.clear()
        if bullets:
            items = ''.join(f'<li>{inline(b)}</li>' for b in bullets)
            parts.append(f'<ul>{items}</ul>')
            bullets.clear()

    for raw in md.splitlines():
        line = raw.strip()
        if not line:
            flush()
        elif line.startswith('## '):
            flush()
            parts.append(f'<h2>{inline(line[3:])}</h2>')
        elif line.startswith('# '):
            flush()
            title = line[2:]
            parts.append(f'<h1>{inline(title)}</h1>')
        elif line.startswith('- '):
            if para:
                flush()
            bullets.append(line[2:])
        else:
            if bullets:
                flush()
            para.append(line)
    flush()
    return title, '\n'.join(parts)


def shell(lang: str, title: str, nav: str, content: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>
<style>{CSS}</style>
</head>
<body>
<nav>{nav}</nav>
{content}
<footer>MeetNote · {PUBLISHER}</footer>
</body>
</html>
"""


def build(out: pathlib.Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    titles: dict[tuple[str, str], str] = {}
    for doc in DOCS:
        for lang, _ in LANGS:
            md = (ROOT / 'assets' / 'legal' / f'{doc}_{lang}.md').read_text(
                encoding='utf-8'
            )
            title, content = body(md)
            titles[(doc, lang)] = title
            nav = ' '.join(
                f'<b>{label}</b>'
                if code == lang
                else f'<a href="{page_name(doc, code)}">{label}</a>'
                for code, label in LANGS
            )
            nav += ' · <a href="./">MeetNote</a>'
            (out / page_name(doc, lang)).write_text(
                shell(lang, title, nav, content), encoding='utf-8'
            )
    rows = []
    for lang, label in LANGS:
        links = ' · '.join(
            f'<a href="{page_name(d, lang)}">{html.escape(titles[(d, lang)])}</a>'
            for d in DOCS
        )
        rows.append(f'<li><b>{label}</b>: {links}</li>')
    index = (
        '<h1>MeetNote</h1>\n<p class="meta">'
        f'{PUBLISHER}</p>\n<ul>' + ''.join(rows) + '</ul>'
    )
    (out / 'index.html').write_text(
        shell('en', 'MeetNote – Legal', '', index), encoding='utf-8'
    )
    (out / '.nojekyll').write_text('', encoding='utf-8')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('usage: legal_pages.py <out_dir>')
    build(pathlib.Path(sys.argv[1]))
