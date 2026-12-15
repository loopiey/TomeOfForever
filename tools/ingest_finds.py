#!/usr/bin/env python3
"""Add up the finds TOF players shared (GitHub issues made with the "Share your finds" form) into tools/finds.json.

    python tools/ingest_finds.py                    # every issue labeled "finds" on the repo (needs the gh CLI)
    python tools/ingest_finds.py --file a.txt ...   # lines from files instead (testing); one reporter per file
    python tools/ingest_finds.py --comment 12       # also answer issue 12 with what was read from it

The issues are the store: nothing else keeps the raw finds. An issue labeled "rejected" is left out (spam, a joke).
Each line is what one player's TOF has kept so far, so a later issue from the same person repeats the earlier ones:
per person, the highest count of each thing counts; then everyone's are added up. Not shipped with the addon.

The line (Core/Finds.lua F.Export): "TOF1;b=<build>;v=<version>;" then records split by ";", fields by ",":
  i,<item>,<how>[,<n|o><id>:<count>/...]        e,<encounter>,<kills>,<name>,<item>:<count>/...[,<instance>]
  s,<item>,<copper each>,<n<npc>>               r,<item>,<name>          c,<recipe>,<item>:<n>/...[,<item>:<n>]
  d,<npc>,<kills>,<item>:<count>/...            (the player's own kills of that NPC and what the corpses had)
  w,<quest>,<item>:<count>/...                  (what a Craftsman's Writ asks for, read from the quest log)
  q,<quest>,<item>/...                          (quest rewards the database lacks, read from the quest window)
"""
import argparse
import json
import os
import re
import statistics
import subprocess
import sys
from urllib.parse import unquote

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "finds.json")
REPO = "loopiey/TomeOfForever"
LABEL, REJECTED = "finds", "rejected"
LINE = re.compile(r"TOF1;[^\s`]+")
HOW_RANK = {"loot": 3, "vendor": 2, "chat": 1, "revealed": 0}
MAX_ID = 10_000_000


def num(s, lo=0, hi=MAX_ID):
    v = int(s)
    if not lo <= v <= hi:
        raise ValueError(s)
    return v


def counts(s, where=False):
    """"a:1/b:2" -> {a: 1, b: 2}; where: keys are n<id> / o<id>."""
    out = {}
    for part in filter(None, s.split("/")):
        k, v = part.split(":")
        if where:
            if not re.fullmatch(r"[no]\d{1,8}", k):
                raise ValueError(k)
        else:
            k = str(num(k))
        out[k] = max(out.get(k, 0), num(v, 0, 100000))
    return out


def parse(text):
    """One shared line -> (header, records) or None. Bad records are skipped, not fatal."""
    m = LINE.search(text or "")
    if not m:
        return None
    parts = m.group(0).split(";")
    head = {"build": 0, "version": "?"}
    rec = empty()
    bad = 0
    for p in parts[1:]:
        if not p:
            continue
        f = p.split(",")
        try:
            if p.startswith("b="):
                head["build"] = num(p[2:])
            elif p.startswith("v="):
                head["version"] = unquote(p[2:])[:40]
            elif f[0] == "i":
                how = unquote(f[2])
                if how not in HOW_RANK:
                    raise ValueError(how)
                rec["items"][str(num(f[1]))] = {"how": how, "from": counts(f[3], True) if len(f) > 3 else {}}
            elif f[0] == "e":
                rec["bosses"][str(num(f[1]))] = {"kills": num(f[2], 0, 100000), "name": unquote(f[3])[:80],
                                                 "items": counts(f[4]) if len(f) > 4 else {},
                                                 "zone": unquote(f[5])[:80] if len(f) > 5 else ""}
            elif f[0] == "d":
                rec["drops"][str(num(f[1]))] = {"kills": num(f[2], 1, 1000000), "items": counts(f[3])}
            elif f[0] == "s":
                npc = f[3] if len(f) > 3 and re.fullmatch(r"n\d{1,8}", f[3]) else None
                # 0: under a copper each (arrows, sold by the hundred); the vendor still sells it
                rec["vendors"][str(num(f[1]))] = {"price": num(f[2], 0, 10**9), "npc": npc}
            elif f[0] == "r":
                rec["revealed"][str(num(f[1]))] = unquote(f[2])[:120]
            elif f[0] == "w":
                rec["writs"][str(num(f[1]))] = counts(f[2])
            elif f[0] == "q":
                rec["rewards"][str(num(f[1]))] = sorted({num(x) for x in f[2].split("/") if x})
            elif f[0] == "c":
                rec["recipes"][str(num(f[1]))] = {"reagents": counts(f[2]),
                                                  "out": counts(f[3]) if len(f) > 3 else {}, "build": head["build"]}
            else:
                bad += 1
        except (ValueError, IndexError):
            bad += 1
    head["bad"] = bad
    return head, rec


def merge_person(acc, rec):
    """The same person's lines: the highest count of each thing."""
    for iid, e in rec["items"].items():
        a = acc["items"].setdefault(iid, {"how": e["how"], "from": {}})
        if HOW_RANK[e["how"]] > HOW_RANK[a["how"]]:
            a["how"] = e["how"]
        for k, v in e["from"].items():
            a["from"][k] = max(a["from"].get(k, 0), v)
    for bid, e in rec["bosses"].items():
        a = acc["bosses"].setdefault(bid, {"kills": 0, "name": e["name"], "items": {}, "zone": ""})
        a["kills"] = max(a["kills"], e["kills"])
        a["name"] = e["name"] or a["name"]
        a["zone"] = e.get("zone") or a.get("zone", "")
        for k, v in e["items"].items():
            a["items"][k] = max(a["items"].get(k, 0), v)
    for nid, e in rec["drops"].items():
        a = acc["drops"].setdefault(nid, {"kills": 0, "items": {}})
        a["kills"] = max(a["kills"], e["kills"])
        for k, v in e["items"].items():
            a["items"][k] = max(a["items"].get(k, 0), v)
    acc["vendors"].update(rec["vendors"])
    acc["writs"].update(rec["writs"])
    for qid, items in rec["rewards"].items():
        acc["rewards"][qid] = sorted(set(acc["rewards"].get(qid, [])) | set(items))
    acc["revealed"].update(rec["revealed"])
    for rid, e in rec["recipes"].items():
        if rid not in acc["recipes"] or e["build"] >= acc["recipes"][rid]["build"]:
            acc["recipes"][rid] = e


def empty():
    return {"items": {}, "bosses": {}, "vendors": {}, "revealed": {}, "recipes": {}, "drops": {}, "writs": {},
            "rewards": {}}


def add_up(people):
    """{person: merged records} -> the totals, with how many people saw each thing."""
    out = {**empty(), "people": len(people)}
    for rec in people.values():
        for iid, e in rec["items"].items():
            a = out["items"].setdefault(iid, {"how": e["how"], "from": {}, "people": 0})
            a["people"] += 1
            if HOW_RANK[e["how"]] > HOW_RANK[a["how"]]:
                a["how"] = e["how"]
            for k, v in e["from"].items():
                a["from"][k] = a["from"].get(k, 0) + v
        for bid, e in rec["bosses"].items():
            a = out["bosses"].setdefault(bid, {"kills": 0, "name": e["name"], "items": {}, "people": 0, "zone": ""})
            a["people"] += 1
            a["kills"] += e["kills"]
            a["name"] = a["name"] or e["name"]
            a["zone"] = a["zone"] or e.get("zone", "")
            for k, v in e["items"].items():
                a["items"][k] = a["items"].get(k, 0) + v
        for nid, e in rec["drops"].items():
            a = out["drops"].setdefault(nid, {"kills": 0, "items": {}, "people": 0})
            a["people"] += 1
            a["kills"] += e["kills"]
            for k, v in e["items"].items():
                a["items"][k] = a["items"].get(k, 0) + v
        for iid, e in rec["vendors"].items():
            a = out["vendors"].setdefault(iid, {"prices": [], "npcs": [], "people": 0})
            a["people"] += 1
            a["prices"].append(e["price"])
            if e["npc"] and e["npc"] not in a["npcs"]:
                a["npcs"].append(e["npc"])
        for iid, name in rec["revealed"].items():
            a = out["revealed"].setdefault(iid, {"names": {}, "people": 0})
            a["people"] += 1
            a["names"][name] = a["names"].get(name, 0) + 1
        for qid, e in rec["writs"].items():
            key = json.dumps(e, sort_keys=True)
            a = out["writs"].setdefault(qid, {})
            v = a.setdefault(key, {"items": e, "people": 0})
            v["people"] += 1
        for qid, items in rec["rewards"].items():
            a = out["rewards"].setdefault(qid, {"items": [], "people": 0})
            a["people"] += 1
            a["items"] = sorted(set(a["items"]) | set(items))
        for rid, e in rec["recipes"].items():
            key = json.dumps([e["reagents"], e["out"]], sort_keys=True)
            a = out["recipes"].setdefault(rid, {})
            v = a.setdefault(key, {"reagents": e["reagents"], "out": e["out"], "build": 0, "people": 0})
            v["people"] += 1
            v["build"] = max(v["build"], e["build"])
    for a in out["vendors"].values():
        a["price"] = int(statistics.median(a.pop("prices")))
        a["npcs"].sort()
    for a in out["revealed"].values():
        names = a.pop("names")
        a["name"] = max(names, key=lambda n: (names[n], n))
    for qid, vs in list(out["writs"].items()):   # the reading most people have
        best = max(vs.values(), key=lambda v: (v["people"], json.dumps(v["items"], sort_keys=True)))
        out["writs"][qid] = {"items": best["items"], "people": best["people"]}
    for rid, vs in list(out["recipes"].items()):   # the reading most people (then the newest build) have
        out["recipes"][rid] = max(vs.values(), key=lambda v: (v["people"], v["build"]))
    return out


def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout


def issues():
    raw = gh("api", "--paginate", f"repos/{REPO}/issues?labels={LABEL}&state=all&per_page=100", "--jq", ".[]")
    out = [json.loads(line) for line in raw.splitlines() if line.strip()]   # one issue per line
    return [i for i in out if "pull_request" not in i
            and REJECTED not in {lb["name"] for lb in i.get("labels", [])}]


def summary(head, rec):
    bits = [f"{len(rec[k])} {k}" for k in ("items", "bosses", "vendors", "revealed", "recipes", "drops", "writs",
                                           "rewards") if rec[k]]
    text = "Read: " + (", ".join(bits) or "nothing") + f" (game build {head['build']}, TOF {head['version']})."
    if head["bad"]:
        text += f" {head['bad']} part(s) couldn't be read and were skipped."
    return text


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--file", nargs="*", help="read shared lines from these files (one person each)")
    ap.add_argument("--comment", type=int, help="answer this issue with what was read from it")
    ap.add_argument("--out", default=OUT)
    args = ap.parse_args()

    people, seen_issues = {}, []
    if args.file:
        for i, path in enumerate(args.file):
            got = parse(open(path, encoding="utf-8").read())
            if got:
                merge_person(people.setdefault(f"file{i}", empty()), got[1])
    else:
        for issue in issues():
            got = parse(issue.get("body"))
            if not got:
                continue
            who = (issue.get("user") or {}).get("login") or f"issue{issue['number']}"
            merge_person(people.setdefault(who, empty()), got[1])
            seen_issues.append(issue["number"])
            if args.comment == issue["number"]:
                gh("issue", "comment", str(issue["number"]), "-R", REPO, "--body",
                   summary(*got) + " Thank you! It goes into the next data update.")
        if args.comment and args.comment not in seen_issues:
            gh("issue", "comment", str(args.comment), "-R", REPO, "--body",
               "No TOF line found. Copy it from TOF (/db soon, then Share your finds) and paste the "
               "whole line into this issue.")

    total = add_up(people)
    total["issues"] = sorted(seen_issues)
    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(total, f, indent=1, sort_keys=True)
        f.write("\n")
    print(f"wrote {os.path.normpath(args.out)}: {total['people']} people, {len(total['items'])} items, "
          f"{len(total['bosses'])} bosses, {len(total['vendors'])} vendors, {len(total['drops'])} NPCs' drops, "
          f"{len(total['writs'])} writs, {len(total['rewards'])} quests' rewards", file=sys.stderr)


if __name__ == "__main__":
    main()
