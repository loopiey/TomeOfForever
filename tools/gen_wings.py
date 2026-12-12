#!/usr/bin/env python3
"""Generate Data/Wings.lua: which wing of a split dungeon each NPC is in (Dire Maul East/West/North, Lower and Upper
Blackrock Spire, Stratholme Live and Undead, Maraudon's Orange, Purple and Inner).

    python tools/gen_wings.py

The database has one zone for each of these dungeons. The CMaNGOS classic-db (GPL-3.0, the same dump as
tools/gen_drops.py, cached in tools/cache) has every spawn's position inside the instance. The wings are drawn by
hand as the bosses that stand in them (WINGS below); every NPC goes to the wing of the boss nearest its spawns, in
three dimensions; Upper and Lower Blackrock Spire lie over each other and go by height. An NPC with a fifth or more
of its spawns in another wing is listed in both. Objects (chests, the Gordok's caches) the same way. Bosses that are
summoned have no spawn: they take the wing of the trigger NPC that stands where they are summoned (SUMMONED).
Not shipped with the addon.
"""
import math
import os
import re
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_drops  # noqa: E402  (load_dump, columns, tuples: the same dump and parser)

OUT = os.path.join(HERE, "..", "Data", "Wings.lua")
SHARE = 0.2   # a wing with this part of an NPC's spawns is named too

# map id (CMaNGOS) -> the database's zone id, how the name is written, and each wing's bosses (creature ids)
WINGS = {
    429: {"area": 2557, "name": "Dire Maul {}", "wings": {
        "East": [11490, 13280, 14327, 11492],                       # Zevrim, Hydrospawn, Lethtendris, Alzzin
        "West": [11489, 11488, 11487, 11496, 11486, 11467],         # Tendris, Illyanna, Kalendris, Immol'thar, Tortheldrin, Tsu'zee
        "North": [14326, 14322, 14321, 14323, 14325, 11501, 14324],  # the Gordok guards, Kromcrush, King Gordok, Cho'Rush
    }},
    # Lower and Upper lie over each other: the height says which (Wyrmthalak, the top of Lower, stands at 91;
    # Upper's halls are at 92 and above)
    229: {"area": 1583, "name": "{} Blackrock Spire", "by": lambda p: "Upper" if p[2] > 91.5 else "Lower", "wings": {
        "Lower": [9196, 9236, 9237, 10596, 10584, 9736, 10220, 10268, 9568],  # Omokk .. Wyrmthalak
        "Upper": [9816, 10264, 10899, 10429, 10430, 10363, 10509],          # Emberseer .. Drakkisath
    }},
    329: {"area": 2017, "name": "Stratholme {}", "wings": {
        "Live": [10808, 11032, 10997, 10811, 10813, 10558],          # Timmy, Malor, Willey, Galford, Balnazzar, Forresten
        "Undead": [10436, 10437, 10438, 10435, 10439, 10440],        # the Ziggurats' three, Barthilas, Ramstein, Rivendare
    }},
    349: {"area": 2100, "name": "Maraudon {}", "wings": {
        "Orange": [13282, 12258],                                    # Noxxion, Razorlash
        "Purple": [12236, 12237],                                    # Lord Vyletongue, Meshlok
        "Inner": [12225, 12203, 13601, 13596, 12201],                # Celebras, Landslide, Gizlock, Rotgrip, Theradras
    }},
}


# summoned boss -> the trigger NPC spawned where it is summoned (Dungeon Set 2's bosses)
SUMMONED = {
    16042: 16048,   # Lord Valthalak (Upper Blackrock Spire)
    16080: 16044,   # Mor Grayhoof (Upper Blackrock Spire)
    16097: 16045,   # Isalien (Dire Maul East)
    16101: 16046,   # Jarien (Stratholme)
    16102: 16046,   # Sothos (Stratholme)
}


def read_spawns(sql, table):
    cols = gen_drops.columns(sql, table)
    spawns = defaultdict(list)   # (map, id) -> [(x, y, z)]
    for m in re.finditer(r"INSERT INTO `%s` VALUES (.*?);\n" % table, sql, re.S):
        for r in gen_drops.tuples(m.group(1)):
            row = dict(zip(cols, r))
            mp = int(row["map"])
            if mp in WINGS and int(row["id"]) > 0:
                spawns[(mp, int(row["id"]))].append((float(row["position_x"]), float(row["position_y"]), float(row["position_z"])))
    return spawns


def assign(spawns, seedsFrom, label):
    out = {}
    for mp, d in WINGS.items():
        seeds = []
        for wing, bosses in d["wings"].items():
            for b in bosses:
                pts = seedsFrom.get((mp, b))
                if not pts:
                    print("not found on map", mp, ":", wing, b, file=sys.stderr)
                    continue
                seeds.extend((wing, p) for p in pts)
        order = list(d["wings"])
        counts = Counter()
        for (m2, id_), pts in spawns.items():
            if m2 != mp:
                continue
            got = Counter()
            for p in pts:
                wing = d["by"](p) if "by" in d else min(seeds, key=lambda s: math.dist(s[1], p))[0]
                got[wing] += 1
            total = sum(got.values())
            wings = [w for w in order if got[w] >= SHARE * total]
            if not wings:
                wings = [got.most_common(1)[0][0]]
            out[id_] = (d["area"], d["name"].format(" / ".join(wings)))
            counts[out[id_][1]] += 1
        print(label, d["name"].format("*"), dict(counts), file=sys.stderr)
    return out


def write_table(f, name, out):
    f.write("ns.%s = {\n" % name)
    for id_ in sorted(out):
        area, wing = out[id_]
        f.write('  [%d] = { %d, "%s" },\n' % (id_, area, wing))
    f.write("}\n")


def main():
    sql = gen_drops.load_dump(False)
    npcSpawns = read_spawns(sql, "creature")
    npcs = assign(npcSpawns, npcSpawns, "NPCs")
    for boss, trigger in SUMMONED.items():
        if trigger in npcs:
            npcs[boss] = npcs[trigger]
        else:
            print("summoned without a placed trigger:", boss, trigger, file=sys.stderr)
    objects = assign(read_spawns(sql, "gameobject"), npcSpawns, "objects")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Generated by tools/gen_wings.py from the CMaNGOS classic-db (GPL-3.0). Do not edit.\n")
        f.write("-- The wing of a split dungeon each NPC (and object) stands in: [id] = { zone id, name }.\n")
        f.write("local _, ns = ...\n\n")
        write_table(f, "WINGS", npcs)
        f.write("\n")
        write_table(f, "WING_OBJECTS", objects)
    print("wrote", OUT, len(npcs), "NPCs,", len(objects), "objects", file=sys.stderr)


if __name__ == "__main__":
    main()
