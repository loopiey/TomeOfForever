#!/usr/bin/env python3
"""Watch for a new WoW Forever client build and regenerate Data/Recipes.lua for it.

    python tools/data_watch.py                 # newer build on wago.tools? regenerate, write the summary
    python tools/data_watch.py --force         # regenerate for the latest build even when it is the same
    python tools/data_watch.py --diff OLD NEW  # only compare two Recipes.lua files

Writes tools/cache/data_watch.md (what changed, recipe by recipe, for a pull request) and, on GitHub Actions, the
outputs build= and changed=true|false. Not shipped with the addon. Standard library only.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
RECIPES = os.path.join(HERE, "..", "Data", "Recipes.lua")
SUMMARY = os.path.join(HERE, "cache", "data_watch.md")
BUILDS = "https://wago.tools/api/builds"
PRODUCT = "wowf"
SHOW = 60          # lines per list in the summary, at most


def version_key(v):
    return [int(x) for x in v.split(".")]


def latest_build():
    req = urllib.request.Request(BUILDS, headers={"User-Agent": "tof-data-watch/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        builds = json.load(resp).get(PRODUCT) or []
    if not builds:
        raise SystemExit(f"wago.tools lists no {PRODUCT} builds")
    return max((b["version"] for b in builds), key=version_key)


# ---------------------------------------------------------------------------------------------------------------------
# Reading a generated Recipes.lua (its own fixed layout, see gen_recipes.write)
# ---------------------------------------------------------------------------------------------------------------------
RECIPE = re.compile(r"^    \[(\d+)\] = \{ skill = (\d+), (.*) \},$")
PAIRS = re.compile(r"\{(\d+), (\d+)\}")


def parse(path):
    text = open(path, encoding="utf-8").read()
    build = re.search(r'build = "([^"]+)"', text)
    out = {"build": build.group(1) if build else "?", "recipes": {}, "skills": {}, "names": {}, "buy": {}, "sold": None}
    section = None
    for line in text.splitlines():
        m = re.match(r"^  (\w+) = \{$", line)
        if m:
            section = m.group(1)
            continue
        if section == "sold":
            if out["sold"] is None:
                out["sold"] = set()
            out["sold"].update(int(x) for x in re.findall(r"\[(\d+)\] = true", line))
            continue
        if section == "recipes":
            m = RECIPE.match(line)
            if m:
                rid, rest = int(m.group(1)), m.group(3)
                reag = re.search(r"reagents = \{(.*?)\}, out", rest)
                outm = re.search(r"out = \{(\d+), (\d+)\}", rest)
                name = re.search(r'name = "((?:[^"\\]|\\.)*)"', rest)
                rank = re.search(r"\brank = (\d+)", rest)
                out["recipes"][rid] = {
                    "skill": int(m.group(2)),
                    "reagents": tuple(sorted((int(a), int(b)) for a, b in PAIRS.findall(reag.group(1)))) if reag else (),
                    "out": (int(outm.group(1)), int(outm.group(2))) if outm else None,
                    "name": name.group(1) if name else str(rid),
                    "rank": int(rank.group(1)) if rank else None,
                }
        elif section in ("skills", "names", "vendorBuy"):
            m = re.match(r'^    \[(\d+)\] = (.*),$', line)
            if m:
                key, val = int(m.group(1)), m.group(2)
                if section == "skills":
                    out["skills"][key] = val.strip('"')
                elif section == "names":
                    out["names"][key] = val.strip('"')
                else:
                    out["buy"][key] = int(val)
    return out


def money(c):
    g, s, cp = c // 10000, c // 100 % 100, c % 100
    parts = [f"{g}g"] if g else []
    if s or (g and cp):
        parts.append(f"{s}s")
    if cp or not parts:
        parts.append(f"{cp}c")
    return " ".join(parts)


def diff(old, new):
    """Markdown: what changed between two parsed files. Returns (text, number of changes)."""
    names = {**old["names"], **new["names"]}
    skills = {**old["skills"], **new["skills"]}

    def item(i):
        return f"{names.get(i, 'item')} ({i})"

    def reagents(rs):
        return ", ".join(f"{n} {item(i)}" for i, n in rs) or "nothing"

    def title(rid, r):
        return f"**{r['name']}** ({skills.get(r['skill'], r['skill'])}, spell {rid})"

    o, n = old["recipes"], new["recipes"]
    added = [f"- {title(r, n[r])}: {reagents(n[r]['reagents'])} → {item(n[r]['out'][0])}" for r in sorted(set(n) - set(o))]
    removed = [f"- {title(r, o[r])}" for r in sorted(set(o) - set(n))]
    changed = []
    for rid in sorted(set(o) & set(n)):
        a, b = o[rid], n[rid]
        bits = []
        if a["reagents"] != b["reagents"]:
            bits.append(f"reagents {reagents(a['reagents'])} → {reagents(b['reagents'])}")
        if a["out"] != b["out"]:
            bits.append(f"makes {a['out'][1]} {item(a['out'][0])} → {b['out'][1]} {item(b['out'][0])}")
        if a["rank"] != b["rank"]:
            bits.append(f"skill {a['rank'] or 'trainer'} → {b['rank'] or 'trainer'}")
        if a["name"] != b["name"]:
            bits.append(f"renamed from {a['name']}")
        if bits:
            changed.append(f"- {title(rid, b)}: " + "; ".join(bits))
    # prices of items a vendor sells (a file from before the sold list priced every reagent: then only common ones)
    def sold(f):
        return f["sold"] if f["sold"] is not None else None
    so, sn = sold(old), sold(new)
    keys = (so | sn) if (so is not None and sn is not None) else (set(old["buy"]) & set(new["buy"]))
    prices = []
    for i in sorted(keys):
        a = old["buy"].get(i) if so is None or i in so else None
        b = new["buy"].get(i) if sn is None or i in sn else None
        if a != b:
            prices.append(f"- {item(i)}: {money(a) if a else 'not sold'} → {money(b) if b else 'not sold'}")

    out = [f"Client data {old['build']} → {new['build']} (from wago.tools).", ""]
    for head, lines in (("Changed recipes", changed), ("New recipes", added), ("Removed recipes", removed),
                        ("Vendor prices", prices)):
        if lines:
            out.append(f"### {head} ({len(lines)})")
            out.extend(lines[:SHOW])
            if len(lines) > SHOW:
                out.append(f"- … and {len(lines) - SHOW} more")
            out.append("")
    count = len(changed) + len(added) + len(removed) + len(prices)
    if not count:
        out.append("No recipe or vendor price changed.")
    return "\n".join(out), count


def output(**kw):
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a", encoding="utf-8") as f:
            for k, v in kw.items():
                f.write(f"{k}={v}\n")
    for k, v in kw.items():
        print(f"{k}={v}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--build", help="this build instead of the latest")
    ap.add_argument("--diff", nargs=2, metavar=("OLD", "NEW"))
    ap.add_argument("gen_args", nargs="*", help="passed to gen_recipes.py (after --)")
    args = ap.parse_args()

    if args.diff:
        text, _ = diff(parse(args.diff[0]), parse(args.diff[1]))
        print(text)
        return

    old = parse(RECIPES)
    build = args.build or latest_build()
    if version_key(build) <= version_key(old["build"]) and not args.force:
        print(f"up to date: {old['build']} (latest {build})")
        output(build=build, changed="false")
        return

    os.makedirs(os.path.dirname(SUMMARY), exist_ok=True)
    backup = os.path.join(HERE, "cache", "Recipes.before.lua")
    shutil.copyfile(RECIPES, backup)
    subprocess.run([sys.executable, os.path.join(HERE, "gen_recipes.py"), "--build", build, *args.gen_args], check=True)
    text, count = diff(parse(backup), parse(RECIPES))
    with open(SUMMARY, "w", encoding="utf-8") as f:
        f.write(text + "\n")
    print(text)
    changed = open(backup, encoding="utf-8").read() != open(RECIPES, encoding="utf-8").read()
    output(build=build, changed="true" if changed else "false", count=count)


if __name__ == "__main__":
    main()
