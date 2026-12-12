#!/usr/bin/env python3
"""Generate the drop chance tables (TomeOfForever_Drops/Drops.lua) from the CMaNGOS classic world database.

    python tools/gen_drops.py            # cached download
    python tools/gen_drops.py --fresh    # download again

Not shipped with the addon. Standard library only.

Source: https://github.com/cmangos/classic-db (GPL-3.0), Full_DB dump. CMaNGOS rebuilt the 1.12 loot tables from
collected loot data; the chances are theirs. Tome of Forever uses them where its database (Wowhead) has none.

What is read:
  creature_template.LootId                which loot table a creature uses (usually its own entry)
  gameobject_template data1 (type 3, 25)  the loot table of chests, herbs, veins and fishing pools
  creature_loot_template, gameobject_loot_template, reference_loot_template
  item_loot_template                      what a container item (clam, lockbox, junkbox) holds; entry = the item
  conditions                              rows that only drop during a world event or holiday (types 12, 26) are left out

How a loot table rolls (CMaNGOS): rows of group 0 roll each on their own chance. A group > 0 gives at most one item:
rows with a chance roll first, the rows with chance 0 share what is left equally. A row with a negative count points
to a reference table, rolled maxcount times. A negative chance is a quest drop (shown to those on the quest).

Output, per loot table, a string of tokens "item:pct" and "@ref:pct:times"; a reference "@r:p:n" gives each of its
items with 1 - (1 - p * q)^n, q being the item's chance inside the reference (references are resolved fully here).
"""
import argparse
import gzip
import os
import re
import sys
import urllib.request
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "cache")
DUMP_URL = "https://github.com/cmangos/classic-db/raw/master/Full_DB/{name}"
DUMP_NAME = "ClassicDB_1_12_1_z2815.sql.gz"
OUT = os.path.join(HERE, "..", "TomeOfForever_Drops", "Drops.lua")

TABLES = ["creature_template", "gameobject_template", "creature_loot_template", "gameobject_loot_template",
          "reference_loot_template", "item_loot_template", "conditions"]
EVENT_CONDITIONS = (12, 26)   # world event active, holiday active
MIN_PCT = 0.01          # rows below this are noise (gems and ore on every mob in the zone)
BS = chr(92)


def load_dump(fresh):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, DUMP_NAME)
    if fresh or not os.path.exists(path):
        print("downloading", DUMP_NAME, file=sys.stderr)
        urllib.request.urlretrieve(DUMP_URL.format(name=DUMP_NAME), path)
    with gzip.open(path, "rt", encoding="utf-8", errors="replace") as f:
        return f.read()


def columns(sql, table):
    m = re.search(r"CREATE TABLE `%s` \((.*?)\n\) ENGINE" % table, sql, re.S)
    return re.findall(r"^\s*`(\w+)`", m.group(1), re.M)


def tuples(s):
    i, n = 0, len(s)
    while i < n:
        if s[i] != "(":
            i += 1
            continue
        i += 1
        row, cur, quoted = [], [], False
        while True:
            c = s[i]
            if quoted:
                if c == BS:
                    cur.append(s[i + 1]); i += 2; continue
                if c == "'":
                    quoted = False; i += 1; continue
                cur.append(c); i += 1
                continue
            if c == "'":
                quoted = True; i += 1; continue
            if c in ",)":
                row.append("".join(cur)); cur = []
                i += 1
                if c == ")":
                    break
                continue
            cur.append(c); i += 1
        yield row


def read_tables(sql):
    out = {}
    for t in TABLES:
        cols = columns(sql, t)
        rows = []
        for m in re.finditer(r"INSERT INTO `%s` VALUES (.*?);\n" % t, sql, re.S):
            rows.extend(dict(zip(cols, r)) for r in tuples(m.group(1)))
        out[t] = rows
        print(t, len(rows), file=sys.stderr)
    return out


def event_conditions(rows):
    """condition ids that need a world event, following AND/OR (-1/-2) combinations."""
    by_id = {int(r["condition_entry"]): r for r in rows}
    memo = {}

    def needs_event(cid, depth=0):
        if cid in memo:
            return memo[cid]
        r = by_id.get(cid)
        res = False
        if r and depth < 20:
            t = int(r["type"])
            if t in EVENT_CONDITIONS:
                res = True
            elif t in (-1, -2):      # AND / OR of value1, value2 (and value3 for OR in some builds)
                subs = [int(r[k]) for k in ("value1", "value2", "value3") if int(r[k])]
                hits = [needs_event(s, depth + 1) for s in subs]
                res = any(hits) if t == -1 else (bool(hits) and all(hits))
        memo[cid] = res
        return res

    return {cid for cid in by_id if needs_event(cid)}


def templates(rows, skip):
    t = defaultdict(list)
    for r in rows:
        if int(r["condition_id"]) in skip:
            continue
        t[int(r["entry"])].append((int(r["item"]), float(r["ChanceOrQuestChance"]), int(r["groupid"]),
                                   int(r["mincountOrRef"]), int(r["maxcount"])))
    return t


def roll_chances(entries):
    """[(item or None, ref or None, p, times)] for one loot of these rows (groups resolved)."""
    out = []
    groups = defaultdict(list)
    for e in entries:
        groups[e[2]].append(e)
    for g, es in groups.items():
        if g == 0:
            for item, c, _, ref, times in es:
                p = min(abs(c), 100) / 100
                out.append((None, -ref, p, max(times, 1)) if ref < 0 else (item, None, p, 1))
        else:
            explicit = [e for e in es if e[1] != 0]
            equal = [e for e in es if e[1] == 0]
            used = sum(min(abs(e[1]), 100) for e in explicit)
            share = (max(0.0, 100 - used) / len(equal)) if equal else 0
            for item, c, _, ref, _ in es:
                p = (min(abs(c), 100) if c != 0 else share) / 100
                out.append((None, -ref, p, 1) if ref < 0 else (item, None, p, 1))
    return out


def combine(ps):
    miss = 1.0
    for p in ps:
        miss *= (1 - p)
    return 1 - miss


def resolve(entries, refs, memo, stack=()):
    """{item: chance} for one loot, references included."""
    parts = defaultdict(list)
    for item, ref, p, times in roll_chances(entries):
        if ref is None:
            parts[item].append(p)
        elif ref not in stack:
            for it, q in ref_items(ref, refs, memo, stack).items():
                parts[it].append(1 - (1 - p * q) ** times)
    return {it: combine(ps) for it, ps in parts.items()}


def ref_items(ref, refs, memo, stack=()):
    if ref not in memo:
        memo[ref] = resolve(refs.get(ref, []), refs, memo, stack + (ref,))
    return memo[ref]


def pct(p):
    v = p * 100
    if v >= 10:
        s = "%.0f" % v
    elif v >= 1:
        s = "%.1f" % v
    elif v >= 0.1:
        s = "%.2f" % v
    else:
        s = "%.3f" % v
    if "." in s:
        s = s.rstrip("0").rstrip(".")
    return s


def encode(entries, refs, memo):
    """direct items merged into one chance each; references kept as pointers."""
    direct = defaultdict(list)
    pointers = defaultdict(list)       # ref -> [(p, times)]
    for item, ref, p, times in roll_chances(entries):
        if ref is None:
            direct[item].append(p)
        else:
            pointers[ref].append((p, times))
    toks = []
    for item, ps in sorted(direct.items()):
        c = combine(ps)
        if c * 100 >= MIN_PCT:
            toks.append("%d:%s" % (item, pct(c)))
    for ref, uses in sorted(pointers.items()):
        if not ref_items(ref, refs, memo):
            continue
        for p, times in uses:
            toks.append("@%d:%s%s" % (ref, pct(p), (":%d" % times) if times > 1 else ""))
    return " ".join(toks)


def lua_str(s):
    return '"' + s.replace(BS, BS + BS).replace('"', BS + '"') + '"'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--fresh", action="store_true")
    args = ap.parse_args()
    T = read_tables(load_dump(args.fresh))

    skip = event_conditions(T["conditions"])
    refs = templates(T["reference_loot_template"], skip)
    cl = templates(T["creature_loot_template"], skip)
    gl = templates(T["gameobject_loot_template"], skip)
    memo = {}

    npc_loot = {}     # creature entry -> loot id, when it differs
    loot = {}
    for r in T["creature_template"]:
        entry, lid = int(r["Entry"]), int(r["LootId"])
        if lid and lid in cl:
            s = encode(cl[lid], refs, memo)
            if s:
                loot[lid] = s
                if lid != entry:
                    npc_loot[entry] = lid
    obj_loot = {}
    oloot = {}
    for r in T["gameobject_template"]:
        if int(r["type"]) not in (3, 25):
            continue
        entry, lid = int(r["entry"]), int(r["data1"])
        if lid and lid in gl:
            s = encode(gl[lid], refs, memo)
            if s:
                oloot[lid] = s
                obj_loot[entry] = lid

    il = templates(T["item_loot_template"], skip)
    iloot = {}
    for entry in sorted(il):
        s = encode(il[entry], refs, memo)
        if s:
            iloot[entry] = s

    used_refs = set()
    for s in list(loot.values()) + list(oloot.values()) + list(iloot.values()):
        used_refs.update(int(x) for x in re.findall(r"@(\d+):", s))
    ref_out = {}
    for ref in sorted(used_refs):
        items = ref_items(ref, refs, memo)
        toks = ["%d:%s" % (it, pct(q)) for it, q in sorted(items.items()) if q * 100 >= MIN_PCT]
        if toks:
            ref_out[ref] = " ".join(toks)

    lines = [
        "-- Generated by tools/gen_drops.py from the CMaNGOS classic world database (github.com/cmangos/classic-db,",
        "-- GPL-3.0, %s). Do not edit. Drop chances in percent; world event drops left out." % DUMP_NAME,
        "-- npc[lootID] / obj[lootID] / item[containerItemID] = \"item:pct ... @ref:pct[:times]\", ref[refID] = \"item:pct ...\"",
        "-- npcLoot[npcID] = lootID where a creature uses another's table; objLoot[objectID] = lootID.",
        "-- Loaded on demand by Tome of Forever (Core/Drops.lua), never at login.",
        "TomeOfForeverDropData = {",
        "  source = \"CMaNGOS classic-db %s\"," % DUMP_NAME.split("_")[-1].split(".")[0],
    ]

    def block(name, d, numeric_values=False):
        lines.append("  %s = {" % name)
        for k in sorted(d):
            v = d[k]
            lines.append("    [%d] = %s," % (k, v if numeric_values else lua_str(v)))
        lines.append("  },")

    block("npc", loot)
    block("npcLoot", npc_loot, True)
    block("obj", oloot)
    block("objLoot", obj_loot, True)
    block("item", iloot)
    block("ref", ref_out)
    lines.append("}")
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("npc loot tables %d, aliases %d, object loot tables %d, objects %d, containers %d, references %d, %d bytes"
          % (len(loot), len(npc_loot), len(oloot), len(obj_loot), len(iloot), len(ref_out), os.path.getsize(OUT)),
          file=sys.stderr)


if __name__ == "__main__":
    main()
