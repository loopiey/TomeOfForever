#!/usr/bin/env python3
"""Generate Data/Soon.lua: Forever's items that are in the game files but that nobody has seen in the game yet.

    python tools/gen_soon.py                 # build in gen_recipes.py, cached downloads
    python tools/gen_soon.py --fresh         # download again
    python tools/gen_soon.py --forever-db DIR   # also leave out what Polestar's forever-db lists a source for

Not shipped with the addon. Standard library only.

How unreleased content sits in the files: Blizzard ships it in the client ahead of time, with the rows of what isn't
out yet encrypted. The keys come later, from the server, as hotfixes the client keeps in Cache/ADB/<locale>/DBCache.bin;
with the key, anyone can read those rows. The same cache holds the item rows the server sends that the client files
don't have. So the three kinds of item this writes:

  items    readable in the client tables (wago.tools' ItemSparse) and no source anywhere: coming
  server   not in the client tables, but the server sends their row (EG Link's item hotfixes): name only
  locked   in the Item table, details encrypted or held back by the server: only their IDs. TOF in the game asks
           the server about these now and then and tells you when one becomes readable (Core/Soon.lua).

"No source" means none of these knows a way to get it: the database addon (drops, vendors, quest rewards), EG Link's loot and
vendors (every Forever build), Data/Recipes.lua (crafted, reagent, pattern), and forever-db if given. In the game TOF
also drops an item once someone has seen it (an AH price, a bag, a loot window).

Forever's own items have IDs from FIRST_ID up; below that is classic's, and classic's unused items are no news.
"""
import argparse
import csv
import io
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_recipes as G   # noqa: E402

OUT = os.path.join(G.HERE, "..", "Data", "Soon.lua")
RECIPES = os.path.join(G.HERE, "..", "Data", "Recipes.lua")
FINDS = os.path.join(G.HERE, "finds.json")   # what TOF players shared (tools/ingest_finds.py)
FIRST_ID = 250000
SKIP = ("OLD", "Deprecated", "DEPRECATED", "[PH]", "PH ", "Test", "TEST", "zz", "QA ", "DNT", "DND", "NOT USED",
        "Monster -", "Unused", "UNUSED", "Placeholder", "PLACEHOLDER")
# IDs known from elsewhere (news, Wowhead) that are in no client table yet: TOF asks the server about them too
WATCH = {
    266153: "Taldramir, the Whispering Wood",
}
DB_SOURCES = ("2", "3", "4", "6", "14", "15")   # the database's item fields: drops, rewards, vendors
# "This patch": the ItemSparse fields compared with the build before, by the short name the addon knows them by
CHANGE_FIELDS = (("name", "Display_lang"), ("quality", "OverallQualityID"), ("ilvl", "ItemLevel"),
                 ("req", "RequiredLevel"), ("bind", "Bonding"), ("sell", "SellPrice"), ("buy", "BuyPrice"),
                 ("classes", "AllowableClass"), ("unique", "MaxCount"), ("speed", "ItemDelay"), ("set", "ItemSet"),
                 ("skill", "RequiredSkillRank"), ("stack", "Stackable"))
STAT_FIELDS = [f"StatModifier_bonusStat_{i}" for i in range(10)] + [f"StatPercentEditor_{i}" for i in range(10)]


def eg_builds(fresh):
    cache = os.path.join(G.HERE, "cache", "eglink")
    index = G.download(G.EG_RAW.format(path="index.json"), os.path.join(cache, "index.json"), True)
    builds = index.get("products", {}).get("wowf", {})
    return cache, builds, sorted(builds, key=lambda v: [int(x) for x in v.split(".")])


def eg_known(fresh):
    """Items EG Link's players looted or saw a vendor sell, every build."""
    cache, builds, order = eg_builds(fresh)
    out = set()
    for b in order:
        if "vendors" in builds[b]:
            d = G.download(G.EG_RAW.format(path=f"wowf/{b}/vendors.json"), os.path.join(cache, b, "vendors.json"), fresh)
            for v in d.get("vendors", {}).values():
                for e in v.get("entries", {}).values():
                    if e.get("itemId"):
                        out.add(int(e["itemId"]))
        if "loot" in builds[b]:
            d = G.download(G.EG_RAW.format(path=f"wowf/{b}/loot.json"), os.path.join(cache, b, "loot.json"), fresh)
            for s in d.get("sources", {}).values():
                for iid in (s.get("items") or {}):
                    if str(iid).isdigit():
                        out.add(int(iid))
    print(f"EG Link: {len(out)} items looted or sold", file=sys.stderr)
    return out


def eg_server_items(build, fresh):
    """{itemID: name} of the item rows the server sends (status valid), for the newest build that has them."""
    cache, builds, order = eg_builds(fresh)
    for b in reversed(order):
        if "item_hotfixes.enUS" in builds[b]:
            d = G.download(G.EG_RAW.format(path=f"wowf/{b}/item_hotfixes.enUS.json"),
                           os.path.join(cache, b, "item_hotfixes.enUS.json"), fresh)
            out = {int(k): v.get("name") for k, v in d.get("items", {}).items()
                   if v.get("status") == "valid" and v.get("name") and k.isdigit()}
            held = {int(k) for k, v in d.get("items", {}).items() if v.get("status") == "invalid" and k.isdigit()}
            print(f"EG Link item hotfixes {b}: {len(out)} sent, {len(held)} held back", file=sys.stderr)
            return b, out, held
    return None, {}, set()


def db_known(toc):
    out = set()
    if not toc or not os.path.exists(toc):
        print("database addon not found: its sources left out", file=sys.stderr)
        return out
    for line in open(toc, encoding="utf-8", errors="replace"):
        m = re.match(r"^## X-Item-(\d+)-(\d+): ", line)
        if m and m.group(2) in DB_SOURCES:
            out.add(int(m.group(1)))
    print(f"database addon: {len(out)} items with a source", file=sys.stderr)
    return out


def recipe_known():
    if not os.path.exists(RECIPES):
        return set()
    text = open(RECIPES, encoding="utf-8").read()
    out = {int(x) for x in re.findall(r"\{(\d+), \d+\}", text)}           # reagents and what recipes make
    for group in re.findall(r"teach = \{([\d, ]+)\}", text):            # patterns
        out.update(int(x) for x in group.split(", "))
    return out


def forever_db_known(path):
    out = set()
    if not path:
        return out
    f = os.path.join(path, "data", "item_source.jsonl")
    if not os.path.exists(f):
        raise SystemExit(f"--forever-db: no {f}")
    for line in open(f, encoding="utf-8"):
        out.add(int(json.loads(line)["item"]))
    print(f"forever-db: {len(out)} items with a source", file=sys.stderr)
    return out


def prev_build(build):
    """The Forever build on wago.tools before this one (for "new this patch"), else None."""
    import urllib.request
    key = [int(x) for x in build.split(".")]
    try:
        req = urllib.request.Request("https://wago.tools/api/builds", headers={"User-Agent": "recipe-generator/1.0"})
        with urllib.request.urlopen(req, timeout=60) as resp:
            versions = {b["version"] for b in json.load(resp).get("wowf") or []}
    except OSError as e:
        print(f"wago.tools builds: {e}; no \"new this patch\"", file=sys.stderr)
        return None
    older = [v for v in versions if [int(x) for x in v.split(".")] < key]
    return max(older, key=lambda v: [int(x) for x in v.split(".")]) if older else None


def shared_finds(path):
    """{itemID: (how, people)} that TOF players saw, and {itemID: name} the server revealed to them."""
    if not os.path.exists(path):
        return {}, {}
    d = json.load(open(path, encoding="utf-8"))
    seen = {}
    rank = {"loot": 3, "vendor": 2, "chat": 1, "revealed": 0}

    def add(iid, how, people):
        iid = int(iid)
        old = seen.get(iid)
        if not old or rank[how] > rank[old[0]] or (how == old[0] and people > old[1]):
            seen[iid] = (how, people)

    for iid, e in d.get("items", {}).items():
        if e["how"] != "revealed":
            add(iid, e["how"], e["people"])
    for e in d.get("bosses", {}).values():
        for iid in e.get("items", {}):
            add(iid, "loot", e["people"])
    for iid, e in d.get("vendors", {}).items():
        add(iid, "vendor", e["people"])
    revealed = {int(k): v["name"] for k, v in d.get("revealed", {}).items() if v.get("name")}
    print(f"shared finds: {len(seen)} items seen, {len(revealed)} revealed, {d.get('people', 0)} people",
          file=sys.stderr)
    return seen, revealed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--build", default=G.BUILD)
    ap.add_argument("--prev", help="the build before (for \"new this patch\"); default: the newest cached one")
    ap.add_argument("--fresh", action="store_true")
    ap.add_argument("--db-toc", default=G.DB_TOC)
    ap.add_argument("--forever-db", help="an unpacked forever-db release (its data/item_source.jsonl)")
    ap.add_argument("--finds", default=FINDS, help="tools/finds.json (what TOF players shared)")
    args = ap.parse_args()
    b, fresh = args.build, args.fresh

    known = db_known(args.db_toc) | eg_known(fresh) | recipe_known() | forever_db_known(args.forever_db)
    hot_build, server, held = eg_server_items(b, fresh)
    seen, revealed = shared_finds(args.finds)
    for iid, name in revealed.items():   # revealed to players: the server sends it now
        server.setdefault(iid, name)

    item = {int(r["ID"]): r for r in G.rows(G.fetch("Item", b, fresh))}
    sparse = {int(r["ID"]): r for r in G.rows(G.fetch("ItemSparse", b, fresh))}
    prev = args.prev or prev_build(b)
    before_rows = {int(r["ID"]): r for r in G.rows(G.fetch("ItemSparse", prev, False))} if prev else None
    before = set(before_rows) if before_rows is not None else None

    def skip(name):
        return not name or any(s in name for s in SKIP)

    items = {}
    for iid, r in sparse.items():
        if iid < FIRST_ID or iid in known or skip(r["Display_lang"]):
            continue
        it = item.get(iid, {})
        items[iid] = {
            "seen": seen.get(iid),
            "name": r["Display_lang"], "q": int(r["OverallQualityID"] or 0), "ilvl": int(r["ItemLevel"] or 0),
            "req": int(r["RequiredLevel"] or 0), "cls": int(it.get("ClassID") or -1),
            "sub": int(it.get("SubclassID") or 0), "inv": int(r["InventoryType"] or 0),
            "classes": int(r["AllowableClass"] or -1),
            "new": before is not None and iid not in before,
        }
    srv = {}
    for iid, name in server.items():
        if iid < FIRST_ID or iid in sparse or iid in known or skip(name):
            continue
        it = item.get(iid, {})
        srv[iid] = {"name": name, "cls": int(it.get("ClassID") or -1), "sub": int(it.get("SubclassID") or 0),
                    "seen": seen.get(iid)}
    locked = sorted(i for i in item if i >= FIRST_ID and i not in sparse and i not in server and i not in known)
    for iid in WATCH:
        if iid not in sparse and iid not in server and iid not in locked:
            locked.append(iid)
    locked.sort()
    patch = diff(before_rows, sparse, skip) if before_rows is not None else None
    write(b, prev, hot_build, items, srv, locked, patch)


def diff(old, new, skip):
    """What this build changed on items: added ids, removed {id: name}, changed {id: [(field, old, new), ...]}."""
    def val(r, col):
        v = r.get(col, "")
        return v if col == "Display_lang" else int(float(v or 0))
    added = sorted(i for i in new if i not in old and not skip(new[i]["Display_lang"]))
    removed = {i: old[i]["Display_lang"] for i in old if i not in new and not skip(old[i]["Display_lang"])}
    changed = {}
    for i in new.keys() & old.keys():
        a, b = old[i], new[i]
        if skip(b["Display_lang"]):
            continue
        out = [(short, val(a, col), val(b, col)) for short, col in CHANGE_FIELDS if val(a, col) != val(b, col)]
        if any(a.get(c) != b.get(c) for c in STAT_FIELDS):
            out.append(("stats", 0, 0))
        if out:
            changed[i] = out
    return {"added": added, "removed": removed, "changed": changed}


def write(build, prev, hot_build, items, srv, locked, patch=None):
    shared = {i: r["seen"] for d in (items, srv) for i, r in d.items() if r.get("seen")}
    out = io.StringIO()
    w = out.write
    w(f"-- Generated by tools/gen_soon.py from wago.tools DB2, build {build}. Do not edit.\n")
    w("-- Game data (c) Blizzard Entertainment. Which items the server sends, and which items players looted or saw\n")
    w("-- sold: data from Efficient Games (https://efficient.games), licensed under CC BY 4.0, reduced to item IDs and\n")
    w("-- names; and the database addon's sources.\n")
    w(f"-- items={len(items)} server={len(srv)} locked={len(locked)} new_since={prev or '-'}\n")
    w("-- items[id] = { name, quality, item level, required level, class, subclass, inventory type, classes (bits,\n")
    w("--   -1 all), new (1: not in the build before) }; server[id] = { name, class, subclass }; locked = { id... }\n")
    w("-- seen[id] = { how (loot, vendor, chat), how many players }: TOF players shared that they saw it\n")
    w("-- patch = { added = { id... }, removed = { [id] = name }, changed = { [id] = { field, old, new, ... } } }: what\n")
    w("--   this build changed on any item against prev (fields: tools/gen_soon.py CHANGE_FIELDS; stats: changed)\n")
    w("-- The table is built on first use (ns.LoadSoonData), not at login.\n")
    w("local _, ns = ...\n\n")
    w("function ns.LoadSoonData() return {\n")
    w(f"  build = {G.lua_str(build)},\n")
    if prev:
        w(f"  prev = {G.lua_str(prev)},\n")
    if hot_build:
        w(f"  serverBuild = {G.lua_str(hot_build)},\n")
    w("  items = {\n")
    for iid in sorted(items):
        r = items[iid]
        vals = [G.lua_str(r["name"]), r["q"], r["ilvl"], r["req"], r["cls"], r["sub"], r["inv"], r["classes"]]
        if r["new"]:
            vals.append(1)
        w(f"    [{iid}] = {{{', '.join(str(v) for v in vals)}}},\n")
    w("  },\n  server = {\n")
    for iid in sorted(srv):
        r = srv[iid]
        w(f"    [{iid}] = {{{G.lua_str(r['name'])}, {r['cls']}, {r['sub']}}},\n")
    w("  },\n  seen = {\n")
    for iid in sorted(shared):
        w(f"    [{iid}] = {{{G.lua_str(shared[iid][0])}, {shared[iid][1]}}},\n")
    w("  },\n  locked = {\n")
    for i in range(0, len(locked), 12):
        w("    " + " ".join(f"{iid}," for iid in locked[i:i + 12]) + "\n")
    w("  },\n")
    if patch is not None:
        w("  patch = {\n    added = {")
        w(" ".join(f"{i}," for i in patch["added"]))
        w("},\n    removed = {\n")
        for iid in sorted(patch["removed"]):
            w(f"      [{iid}] = {G.lua_str(patch['removed'][iid])},\n")
        w("    },\n    changed = {\n")
        for iid in sorted(patch["changed"]):
            vals = []
            for short, a, b in patch["changed"][iid]:
                vals += [G.lua_str(short), G.lua_str(a) if isinstance(a, str) else str(a),
                         G.lua_str(b) if isinstance(b, str) else str(b)]
            w(f"      [{iid}] = {{{', '.join(vals)}}},\n")
        w("    },\n  },\n")
    w("} end\n")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(out.getvalue())
    print(f"wrote {os.path.normpath(OUT)}: {len(items)} readable, {len(srv)} server, {len(locked)} locked, "
          f"{len(shared)} seen by players" + (f"; patch: {len(patch['added'])} added, {len(patch['removed'])} removed, "
                                              f"{len(patch['changed'])} changed" if patch else ""),
          file=sys.stderr)


if __name__ == "__main__":
    main()
