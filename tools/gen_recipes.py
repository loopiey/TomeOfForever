#!/usr/bin/env python3
"""Generate Data/Recipes.lua from the WoW Forever client tables (wago.tools DB2 CSV export).

    python tools/gen_recipes.py            # build below, cached downloads
    python tools/gen_recipes.py --fresh    # download again

Not shipped with the addon. Standard library only.

Tables (all from the same build):
  SkillLine          profession names; Forever's per-profession child lines map to their parent
  SkillLineAbility   which spell belongs to which profession, yellow and grey skill points
  SpellEffect        Effect 24 (create item): the item made and how many (EffectBasePointsF, mean yield)
  SpellReagents      reagents and counts
  SpellName          recipe names
  SpellCooldowns     cooldowns (Mooncloth, transmutes)
  ItemXItemEffect + ItemEffect   which item teaches which recipe (TriggerType 6 = learn)
  ItemSparse         the pattern's required skill rank, item names, vendor buy prices
  Item               item class: which Trade Goods are herbs, ore, leather or enchanting materials
  SpellCastingRequirements + SpellFocusObject   the camp machine a recipe needs nearby (Fermenter, Loom...)

Which items a vendor sells (the addon shows a vendor price only for those), from build time only, so the addon needs
neither at runtime:
  EG Link output (Efficient Games, CC BY 4.0, https://github.com/JIVESCORP/eg-link-output-wowf): the vendors players
                     recorded, every Forever build; also the price where the client tables have none
  the database addon  field 14 of its baked TOC, when given (--db-toc, default DB_TOC below)
"""
import argparse
import csv
import io
import json
import os
import sys
import urllib.request
from collections import defaultdict

BUILD = "1.60.1.71346"
EG_RAW = "https://raw.githubusercontent.com/JIVESCORP/eg-link-output-wowf/main/data/{path}"
URL = "https://wago.tools/db2/{table}/csv?build={build}"
DB_TOC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "QuestieDB", "QuestieDB_Forever.toc")
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Data", "Recipes.lua")

# Professions that make items. Forever adds child skill lines (2937-2948) under each; they map to these.
PROFESSIONS = {164, 165, 171, 185, 186, 197, 202, 333, 129, 40}
CREATE_ITEM = 24
LEARN_TRIGGER = "6"
USE_TRIGGER = "0"
GATHER_SUBCLASS = {"9": "herb", "7": "ore", "6": "skin", "12": "de"}   # Item.ClassID 7, by SubclassID
SKIP_NAME_PARTS =("(OLD)", "DEPRECATED", "[DNT]", "[DND]", "Test ", "zzOLD", "QA ")
# Forever's camp machines: spell focus ID -> the machine's itemID (Core/Recipes.lua R.MACHINES). The classic world
# objects (town Anvil 1, Forge 3, Cooking Fire 4, Black Anvil, Alchemy Lab 663, Moonwell...) are left out: they
# stand in the world, any one of them does, and nobody crafts or buys them.
FOCUS_MACHINE = {
    2248: 279970,   # Fermenter
    2249: 279941,   # Tanning Rack
    2250: 279943,   # Spinning Wheel
    2257: 279982,   # Iron Oven
    2259: 279952,   # Molten Foundry
    2261: 279955,   # Master Forge
    2264: 279945,   # Sewing Machine
    2265: 279959,   # Loom
    2266: 279987,   # Arcane Forge
    2267: 279989,   # Anarchist's Workbench
}

csv.field_size_limit(1 << 30)


def fetch(table, build, fresh):
    cache = os.path.join(HERE, "cache", build)
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, table + ".csv")
    if fresh or not os.path.exists(path):
        url = URL.format(table=table, build=build)
        print("download", url, file=sys.stderr)
        req = urllib.request.Request(url, headers={"User-Agent": "recipe-generator/1.0"})
        with urllib.request.urlopen(req, timeout=300) as resp:
            data = resp.read()
        if not data.startswith(b"ID") and b"," not in data[:200]:
            raise SystemExit(f"{table}: not a CSV answer")
        with open(path, "wb") as f:
            f.write(data)
    return path


def rows(path):
    with open(path, encoding="utf-8", newline="") as f:
        yield from csv.DictReader(f)


def download(url, path, fresh):
    if fresh or not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        print("download", url, file=sys.stderr)
        req = urllib.request.Request(url, headers={"User-Agent": "recipe-generator/1.0"})
        with urllib.request.urlopen(req, timeout=300) as resp:
            data = resp.read()
        with open(path, "wb") as f:
            f.write(data)
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def eg_vendor_items(fresh):
    """EG Link's vendors, every Forever build: {itemID: price of one} (0 when it gives no gold price)."""
    cache = os.path.join(HERE, "cache", "eglink")
    index = download(EG_RAW.format(path="index.json"), os.path.join(cache, "index.json"), True)
    out = {}
    builds = index.get("products", {}).get("wowf", {})
    for build in sorted(builds, key=lambda v: [int(x) for x in v.split(".")]):
        if "vendors" not in builds[build]:
            continue
        d = download(EG_RAW.format(path=f"wowf/{build}/vendors.json"),
                     os.path.join(cache, build, "vendors.json"), fresh)
        for vendor in d.get("vendors", {}).values():
            for e in vendor.get("entries", {}).values():
                iid = e.get("itemId")
                if not iid:
                    continue
                costs = [c for c in (e.get("costs") or {}).values() if isinstance(c, (int, float)) and c > 0]
                stack = max(int(e.get("stack") or 1), 1)
                out[int(iid)] = (max(costs) // stack) if costs else out.get(int(iid), 0)   # the undiscounted price
    print(f"EG Link: {len(out)} items sold by vendors", file=sys.stderr)
    return out


def db_vendor_items(toc):
    """Items the database addon lists a vendor for (field 14 in its baked TOC metadata)."""
    import re
    out = set()
    if not toc or not os.path.exists(toc):
        print("database addon not found: vendors from EG Link only", file=sys.stderr)
        return out
    for line in open(toc, encoding="utf-8", errors="replace"):
        m = re.match(r"^## X-Item-(\d+)-14: ", line)
        if m:
            out.add(int(m.group(1)))
    return out


def raw_rows(path):
    with open(path, encoding="utf-8", newline="") as f:
        r = csv.reader(f)
        header = next(r)
        for row in r:
            yield header, row


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ") + '"'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--build", default=BUILD)
    ap.add_argument("--fresh", action="store_true")
    ap.add_argument("--db-toc", default=DB_TOC, help="the database addon's Forever TOC (optional: its vendor list)")
    ap.add_argument("--no-eglink", action="store_true", help="leave EG Link's vendors out (offline)")
    args = ap.parse_args()
    b, fresh = args.build, args.fresh

    # professions and their child lines
    skill_names, parent = {}, {}
    for r in rows(fetch("SkillLine", b, fresh)):
        sid, par = int(r["ID"]), int(r["ParentSkillLineID"] or 0)
        if sid in PROFESSIONS:
            skill_names[sid] = r["DisplayName_lang"]
            parent[sid] = sid
        elif par in PROFESSIONS:
            parent[sid] = par

    # recipe spells
    recipes = {}
    for r in rows(fetch("SkillLineAbility", b, fresh)):
        line = int(r["SkillLine"])
        if line not in parent:
            continue
        spell = int(r["Spell"])
        rec = recipes.setdefault(spell, {"skill": parent[line]})
        rank = int(r["MinSkillLineRank"] or 0)
        yellow, grey = int(r["TrivialSkillLineRankLow"] or 0), int(r["TrivialSkillLineRankHigh"] or 0)
        if rank > 1:
            rec["rank"] = max(rec.get("rank", 0), rank)
        if yellow:
            rec["yellow"] = yellow
        if grey:
            rec["grey"] = grey

    # created item: the header lists fewer columns than rows carry (arrays); the spell ID is the last value
    for header, row in raw_rows(fetch("SpellEffect", b, fresh)):
        idx = {name: i for i, name in enumerate(header)}
        spell = int(row[-1])
        rec = recipes.get(spell)
        if not rec or "out" in rec or int(row[idx["Effect"]]) != CREATE_ITEM:
            continue
        item = int(row[idx["EffectItemType"]])
        if item <= 0:
            continue
        n = float(row[idx["EffectBasePointsF"]] or 0)
        rec["out"] = (item, int(round(n)) if n >= 1 else 1)

    for r in rows(fetch("SpellReagents", b, fresh)):
        rec = recipes.get(int(r["SpellID"]))
        if not rec:
            continue
        reagents = []
        for i in range(8):
            item, n = int(r[f"Reagent_{i}"] or 0), int(r[f"ReagentCount_{i}"] or 0)
            if item > 0 and n > 0:
                reagents.append((item, n))
        if reagents:
            rec["reagents"] = reagents

    for r in rows(fetch("SpellName", b, fresh)):
        rec = recipes.get(int(r["ID"]))
        if rec:
            rec["name"] = r["Name_lang"]

    for r in rows(fetch("SpellCooldowns", b, fresh)):
        rec = recipes.get(int(r["SpellID"]))
        if rec:
            ms = max(int(r["CategoryRecoveryTime"] or 0), int(r["RecoveryTime"] or 0))
            if ms >= 60000:
                rec["cd"] = max(rec.get("cd", 0), ms // 1000)

    # the camp machine a recipe needs nearby
    focus_names = {int(r["ID"]): r["Name_lang"] for r in rows(fetch("SpellFocusObject", b, fresh))}
    for r in rows(fetch("SpellCastingRequirements", b, fresh)):
        rec = recipes.get(int(r["SpellID"]))
        m = FOCUS_MACHINE.get(int(r["RequiresSpellFocus"] or 0))
        if rec and m:
            rec["machine"] = m

    # an enchant makes no item, but Forever has an "Enchant ..." item for each whose use spell is the recipe: that item
    # stands for it (its page shows the reagents and the formula). The one named like the recipe, else the only one.
    use_effect = {}
    for r in rows(fetch("ItemEffect", b, fresh)):
        spell = int(r["SpellID"] or 0)
        if r["TriggerType"] == USE_TRIGGER and spell in recipes and "out" not in recipes[spell]:
            use_effect[int(r["ID"])] = spell
    users = defaultdict(set)
    for r in rows(fetch("ItemXItemEffect", b, fresh)):
        spell = use_effect.get(int(r["ItemEffectID"]))
        if spell:
            users[spell].add(int(r["ItemID"]))
    if users:
        item_names = {int(r["ID"]): r["Display_lang"] for r in rows(fetch("ItemSparse", b, fresh))
                      if int(r["ID"]) in {i for s in users.values() for i in s}}
        for spell, cands in users.items():
            rec = recipes[spell]
            named = [i for i in cands if item_names.get(i) == rec.get("name")]
            pick = named[0] if len(named) == 1 else (next(iter(cands)) if len(cands) == 1 else None)
            if pick and pick in item_names:
                rec["out"] = (pick, 1)
                rec["enchant"] = True

    # keep recipes that make an item from reagents, and not retired ones
    recipes = {
        s: r for s, r in recipes.items()
        if "out" in r and "reagents" in r and not any(p in r.get("name", "") for p in SKIP_NAME_PARTS)
    }

    # which items teach which recipe, and what skill they need
    effect_spell = {}
    for r in rows(fetch("ItemEffect", b, fresh)):
        if r["TriggerType"] == LEARN_TRIGGER and int(r["SpellID"] or 0) in recipes:
            effect_spell[int(r["ID"])] = int(r["SpellID"])
    teachers = defaultdict(set)
    for r in rows(fetch("ItemXItemEffect", b, fresh)):
        spell = effect_spell.get(int(r["ItemEffectID"]))
        if spell:
            teachers[spell].add(int(r["ItemID"]))

    wanted_items = set()
    for r in recipes.values():
        wanted_items.update(i for i, _ in r["reagents"])
        wanted_items.add(r["out"][0])
    teacher_items = {i for s in teachers.values() for i in s}
    eg = {} if args.no_eglink else eg_vendor_items(fresh)
    vendor_items = db_vendor_items(args.db_toc) | set(eg)
    items = {}
    for r in rows(fetch("ItemSparse", b, fresh)):
        iid = int(r["ID"])
        if iid in wanted_items or iid in teacher_items or iid in vendor_items:
            items[iid] = r

    for spell, rec in recipes.items():
        pats = sorted(i for i in teachers.get(spell, ()) if i in items and "Deprecated" not in items[i]["Display_lang"])
        if pats:
            rec["teach"] = pats
            if "rank" not in rec:
                ranks = [int(items[i]["RequiredSkillRank"] or 0) for i in pats]
                ranks = [x for x in ranks if x > 1]
                if ranks:
                    rec["rank"] = min(ranks)

    # a machine's spell focus must carry the machine item's own name, or the map above is wrong
    for focus, m in FOCUS_MACHINE.items():
        item_name = items[m]["Display_lang"] if m in items else None
        if item_name != focus_names.get(focus):
            raise SystemExit(f"FOCUS_MACHINE: focus {focus} is {focus_names.get(focus)!r}, item {m} is {item_name!r}")

    by_item = defaultdict(list)
    for spell, rec in recipes.items():
        by_item[rec["out"][0]].append(spell)

    # vendor buy price per unit, of every item a vendor sells (the client tables', else what EG Link's vendors asked)
    buy, stacks = {}, {}
    for iid in sorted(vendor_items):
        r = items.get(iid)
        price, stack = (int(r["BuyPrice"] or 0), max(int(r["VendorStackCount"] or 1), 1)) if r else (0, 1)
        if price > 0:
            buy[iid] = price // stack
            if stack > 1:
                stacks[iid] = (price, stack)
        elif eg.get(iid):
            buy[iid] = eg[iid]

    # names for items the database may not know (Forever-only reagents); the game's name wins at runtime
    names = {iid: items[iid]["Display_lang"] for iid in sorted(wanted_items) if iid in items}

    # gathered materials by item class: Trade Goods (7) herb, metal & stone, leather, enchanting
    gather = {}
    for r in rows(fetch("Item", b, fresh)):
        if r["ClassID"] == "7" and r["SubclassID"] in GATHER_SUBCLASS:
            gather[int(r["ID"])] = GATHER_SUBCLASS[r["SubclassID"]]

    write(b, skill_names, parent, recipes, by_item, buy, names, gather, len(teacher_items), stacks, vendor_items)


def write(build, skill_names, parent, recipes, by_item, buy, names, gather, n_teach, stacks, sold):
    out = io.StringIO()
    w = out.write
    w(f"-- Generated by tools/gen_recipes.py from wago.tools DB2, build {build}. Do not edit.\n")
    w("-- Tables: SkillLine, SkillLineAbility, SpellEffect, SpellReagents, SpellName, SpellCooldowns,\n")
    w("-- ItemEffect, ItemXItemEffect, ItemSparse, Item, SpellCastingRequirements, SpellFocusObject.\n")
    w("-- Game data (c) Blizzard Entertainment.\n")
    w("-- Which items vendors sell: data from Efficient Games (https://efficient.games), licensed under CC BY 4.0,\n")
    w("-- reduced to item IDs and prices; and the database addon's vendor lists.\n")
    w(f"-- recipes={len(recipes)} crafted_items={len(by_item)} teaching_items={n_teach} vendor_prices={len(buy)}\n")
    w("-- recipes[spellID] = { skill, rank (to learn; nil = trainer, unknown), yellow, grey, cd (seconds),\n")
    w("--   machine (the camp machine's itemID), reagents = {{itemID, count}...}, out = {itemID, count},\n")
    w("--   teach = {pattern itemIDs}, name }\n")
    w("-- The table is built on first use (ns.LoadRecipeData), not at login.\n")
    w("local _, ns = ...\n\n")
    w("function ns.LoadRecipeData() return {\n")
    w(f"  build = {lua_str(build)},\n")
    w("  skills = {\n")
    for sid in sorted(skill_names):
        w(f"    [{sid}] = {lua_str(skill_names[sid])},\n")
    w("  },\n  lines = {\n")   # skill line (Forever's child lines too) -> profession
    for sid in sorted(parent):
        w(f"    [{sid}] = {parent[sid]},\n")
    w("  },\n  recipes = {\n")
    for spell in sorted(recipes):
        r = recipes[spell]
        parts = [f"skill = {r['skill']}"]
        for key in ("rank", "yellow", "grey", "cd", "machine"):
            if r.get(key):
                parts.append(f"{key} = {r[key]}")
        parts.append("reagents = {" + ", ".join(f"{{{i}, {n}}}" for i, n in r["reagents"]) + "}")
        parts.append(f"out = {{{r['out'][0]}, {r['out'][1]}}}")
        if r.get("enchant"):
            parts.append("enchant = true")
        if r.get("teach"):
            parts.append("teach = {" + ", ".join(str(i) for i in r["teach"]) + "}")
        if r.get("name"):
            parts.append(f"name = {lua_str(r['name'])}")
        w(f"    [{spell}] = {{ {', '.join(parts)} }},\n")
    w("  },\n  byItem = {\n")
    for iid in sorted(by_item):
        w(f"    [{iid}] = {{{', '.join(str(s) for s in sorted(by_item[iid]))}}},\n")
    w("  },\n  vendorBuy = {\n")
    for iid in sorted(buy):
        w(f"    [{iid}] = {buy[iid]},\n")
    w("  },\n  -- items some vendor sells\n  sold = {\n")
    ids = sorted(sold)
    for i in range(0, len(ids), 12):
        w("    " + " ".join(f"[{iid}] = true," for iid in ids[i:i + 12]) + "\n")
    w("  },\n  -- items a vendor sells several at a time: { price of the stack, how many }\n  vendorStack = {\n")
    for iid in sorted(stacks):
        w(f"    [{iid}] = {{{stacks[iid][0]}, {stacks[iid][1]}}},\n")
    w("  },\n  names = {\n")
    for iid in sorted(names):
        w(f"    [{iid}] = {lua_str(names[iid])},\n")
    w("  },\n  -- gathered materials: herb (Herbalism), ore (Mining), skin (Skinning), de (Disenchant)\n  gather = {\n")
    for iid in sorted(gather):
        w(f"    [{iid}] = {lua_str(gather[iid])},\n")
    w("  },\n} end\n")
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(out.getvalue())
    print(f"wrote {os.path.normpath(OUT)}: {len(recipes)} recipes, {len(by_item)} crafted items", file=sys.stderr)


if __name__ == "__main__":
    main()
