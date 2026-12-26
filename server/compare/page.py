#!/usr/bin/env python3
"""Builds the blind comparison page from the reports of run.sh.

page.py <output folder> <meetings folder>

compare.html shows the two reports of each meeting as A and B, drawn by lot.
answer-key.md says which is which, with cost, waiting time and what the
app's own check found. Open it only after choosing.
"""

import json
import secrets
import sys
from pathlib import Path


def main() -> None:
    out, meetings = Path(sys.argv[1]), Path(sys.argv[2])
    here = Path(__file__).parent
    points = json.loads((meetings / "points.json").read_text("utf-8"))
    data, key, total = [], [], {False: [0.0, 0.0], True: [0.0, 0.0]}
    for f in sorted(out.glob("*-mix.json")):
        name = f.name.removesuffix("-mix.json")
        other = out / f"{name}-one.json"
        if not other.exists():
            continue
        runs = [json.loads(p.read_text("utf-8")) for p in (f, other)]
        if secrets.randbelow(2):
            runs.reverse()
        info = points.get(name, {"name": name, "about": "", "points": []})
        lines = (meetings / f"{name}.txt").read_text("utf-8").splitlines()
        item = {
            "id": name,
            "name": info["name"],
            "sub": f"{info['about']} Khoảng {round(runs[0]['minutes'])} phút.",
            "lines": [x.split(": ", 1) for x in lines if ": " in x],
            "facts": info["points"],
        }
        for letter, r in zip("AB", runs):
            item[letter] = {k: r[k] for k in ("director", "report")}
            unseen = r["unseen_numbers"] + r["unseen_in_exec"]
            total[r["mix"]][0] += r["cost_usd"]
            total[r["mix"]][1] += r["minutes"]
            key.append(
                f"| {name} | {letter} | {'hai AI' if r['mix'] else 'một AI'} "
                f"| {r['cost_usd']:.3f} | {r['first_seconds']:.0f} "
                f"| {r['all_seconds']:.0f} | {', '.join(r['rewritten']) or '—'} "
                f"| {r['wrong_quotes']} | {', '.join(unseen) or '—'} |"
            )
        data.append(item)
    if not data:
        sys.exit("no pair of reports found")
    html = (here / "page.html").read_text("utf-8")
    packed = json.dumps(data, ensure_ascii=False).replace("</", "<\\/")
    html = html.replace("/*DATA*/", packed).replace("/*RUN*/", f"mn-{secrets.token_hex(4)}")
    (out / "compare.html").write_text(html, "utf-8")
    hour = "\n".join(
        f"- {'Hai AI' if mix else 'Một AI'}: {cost / minutes * 60:.2f} USD mỗi giờ họp"
        for mix, (cost, minutes) in total.items()
        if minutes
    )
    (out / "answer-key.md").write_text(
        "# Đáp án (chỉ mở sau khi đã chọn)\n\n"
        "| Cuộc họp | Bản | Cách viết | USD | Báo cáo giám đốc sau (giây) "
        "| Xong hết sau (giây) | Phần phải viết lại | Trích dẫn sai | Số không có trong bản chép |\n"
        "|---|---|---|---|---|---|---|---|---|\n" + "\n".join(key) + f"\n\n{hour}\n\n"
        "Tiền gồm cả ghi chú nháp lúc họp. Mỗi cách chỉ chạy một lần cho mỗi cuộc.\n",
        "utf-8",
    )
    print(f"{out / 'compare.html'}\n{out / 'answer-key.md'}")


main()
