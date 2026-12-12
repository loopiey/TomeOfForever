-- Planner: every goal's reagents in one shopping list. Each line gets a verdict (craft it, buy it on the AH, farm
-- it, or get it from a vendor) and one line why. Buy or farm comes from your gold per hour: buy when the AH price
-- is less than what the farming time is worth to you. Built when the Planner shows; nothing runs in the background.
local _, ns = ...

local D, U, R, G = ns.Data, ns.Util, ns.Recipes, ns.Goals
local PL = {}
ns.Planner = PL

PL.GROUPS = {
  { key = "craft", label = "Craft yourself", verdict = "Craft" },
  { key = "buy", label = "Buy on the AH", verdict = "Buy" },
  { key = "farm", label = "Farm", verdict = "Farm" },
  { key = "vendor", label = "Vendor", verdict = "Vendor" },
}

---------------------------------------------------------------------------------------------------------------------
-- Gold per hour (account wide)
---------------------------------------------------------------------------------------------------------------------
PL.DEFAULT_GPH = 50 * 10000

function PL.GoldPerHour() return (ns.db and ns.db.goldPerHour) or PL.DEFAULT_GPH end
function PL.IsDefaultGoldPerHour() return not (ns.db and ns.db.goldPerHour) end

function PL.SetGoldPerHour(copper)
  ns.db.goldPerHour = (copper and copper > 0) and math.floor(copper) or nil
  ns.Fire("PLAN_CHANGED")
end

-- "60g", "60", "1g 50s", "75s", "2.5g", "60g/h" -> copper. A bare number is gold. nil when it isn't money.
function PL.ParseMoney(text)
  text = ((text or ""):lower()):match("^%s*(.-)%s*$")
  if text == "" then return nil end
  text = text:gsub("%s*/%s*h$", ""):gsub("%s*per hour$", "")
  local n = tonumber(text)
  if n then return n >= 0 and math.floor(n * 10000 + 0.5) or nil end
  local total, found = 0, false
  for num, unit in text:gmatch("(%d+%.?%d*)%s*([gsc])") do
    total = total + tonumber(num) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
    found = true
  end
  local rest = text:gsub("%d+%.?%d*%s*[gsc]", ""):gsub("%s", "")
  if not found or rest ~= "" then return nil end
  return math.floor(total + 0.5)
end

-- 1 h 30 m, 25 m
function PL.Duration(hours)
  if not hours then return nil end
  local m = math.max(1, math.floor(hours * 60 + 0.5))
  if m < 60 then return ("%d m"):format(m) end
  if m >= 100 * 60 then return "over 99 h" end
  local h, rest = math.floor(m / 60), m % 60
  return rest > 0 and ("%d h %d m"):format(h, rest) or ("%d h"):format(h)
end

---------------------------------------------------------------------------------------------------------------------
-- What this character can do: its professions (the skill list, and the profession windows it opened)
---------------------------------------------------------------------------------------------------------------------
local skillNames
local function readSkills()
  skillNames = {}
  if not GetNumSkillLines or not GetSkillLineInfo then return end
  local n = GetNumSkillLines()
  if type(n) ~= "number" or not U.Readable(n) then return end
  for i = 1, n do
    local name, header = GetSkillLineInfo(i)
    if type(name) == "string" and U.Readable(name) and not header then skillNames[name] = true end
  end
end

-- every rank's spell, for when the skill list is folded
local SKILL_SPELLS = {
  Herbalism = { 2366, 2368, 3570, 11993 },
  Mining = { 2575, 2576, 3564, 10248 },
  Skinning = { 8613, 8617, 8618, 10768 },
  Enchanting = { 7411, 7412, 7413, 13920 },
}

function PL.HasSkill(name)
  if not name then return false end
  if not skillNames then readSkills() end
  if skillNames[name] then return true end
  local known = IsPlayerSpell or IsSpellKnown
  for _, spell in ipairs(SKILL_SPELLS[name] or {}) do
    if known then
      local ok, v = pcall(known, spell)
      if ok and v == true then return true end
    end
  end
  return false
end

function PL.HasProfession(skill)
  return R.Scanned(skill) or PL.HasSkill(R.SkillName(skill))
end

ns.Listen("LOADED", function()
  ns.On("SKILL_LINES_CHANGED", function() skillNames = nil end)
end)

---------------------------------------------------------------------------------------------------------------------
-- How long farming takes: rough numbers for a good spot, said as "about". The best mob (or node) counts.
---------------------------------------------------------------------------------------------------------------------
PL.KILLS_PER_HOUR = { normal = 120, elite = 40, rare = 2, boss = 1 }   -- boss: one dungeon run an hour
PL.GATHER_PER_HOUR = { herb = 60, ore = 40, skin = 80 }               -- a common herb or ore on a good route
local COMMON_NODES = 400                                              -- spawn points of a common herb or vein

local function pctText(rate)
  if rate >= 10 then return ("%d%%"):format(math.floor(rate + 0.5)) end
  if rate >= 1 then return (("%.1f%%"):format(rate):gsub("%.0%%", "%%")) end
  return ("%.2f%%"):format(rate)
end

local function npcKind(id)
  if D.Get("npc", id, "rank") == 4 then return "rare" end
  return D.NpcClass(id)
end

-- best drop per hour: perHour, text
local function bestDrop(item)
  local best, bestText
  for _, npc in ipairs(D.Item(item).npcDrops or {}) do
    local rate = D.DropRate(item, npc)
    if rate then
      local perHour = rate / 100 * PL.KILLS_PER_HOUR[npcKind(npc)]
      if not best or perHour > best then
        local _, zone = D.MainZone("npc", npc)
        best = perHour
        bestText = (D.Name("npc", npc) or "?") .. (zone and (", " .. zone) or "") .. " · " .. pctText(rate)
      end
    end
  end
  return best, bestText
end

local function spawnPoints(objects)
  local n = 0
  for _, o in ipairs(objects or {}) do
    local spawns = D.Get("object", o, "spawns")
    if type(spawns) == "table" then
      for _, list in pairs(spawns) do if type(list) == "table" then n = n + #list end end
    end
  end
  return n
end

-- gathered per hour (with the skill): perHour, text. Rare herbs and veins have few spawn points: fewer an hour.
local function gatherRate(item, kind, depth)
  local base = PL.GATHER_PER_HOUR[kind]
  if not base then return nil end
  local objects = D.Item(item).objectDrops
  if objects and #objects > 0 then
    local share = math.min(1, spawnPoints(objects) / COMMON_NODES)
    return base * math.max(0.1, share)
  end
  -- a bar or cured scraps: as fast as what it is made from
  local list = R.For(item)
  if list and (depth or 0) < 2 then
    local rec = R.Get(list[1])
    local from = rec.reagents[1]
    local rate = from and gatherRate(from[1], kind, (depth or 0) + 1)
    if rate then return rate * rec.out[2] / from[2] end
  end
  return base * 0.5
end

-- hours to farm count of item, and how: hours, text. nil when nothing can be estimated.
function PL.FarmEstimate(item, count)
  if count <= 0 then return 0, nil end
  local options = {}
  local gather = R.Gather(item)
  local skill = gather and R.GATHER_SKILL[gather]
  if gather and gather ~= "de" and PL.HasSkill(skill) then
    local rate = gatherRate(item, gather)
    if rate then options[#options + 1] = { rate, skill } end
  end
  local drop, text = bestDrop(item)
  if drop then options[#options + 1] = { drop, text } end
  local best
  for _, o in ipairs(options) do if not best or o[1] > best[1] then best = o end end
  if not best then return nil end
  return count / best[1], best[2]
end

---------------------------------------------------------------------------------------------------------------------
-- Verdicts
---------------------------------------------------------------------------------------------------------------------
local function myFaction()
  local f = UnitFactionGroup and UnitFactionGroup("player")
  return (f == "Alliance" and "A") or (f == "Horde" and "H") or nil
end

local function vendorWhy(item)
  local vendors = D.Item(item).vendors or {}
  local mine, pick = myFaction(), nil
  for _, id in ipairs(vendors) do
    local friendly = D.Get("npc", id, "friendlyToFaction")
    if D.Name("npc", id) and (not mine or not friendly or friendly:find(mine, 1, true)) then pick = id break end
  end
  pick = pick or vendors[1]
  if not pick then return "sold by vendors" end
  local _, zone = D.MainZone("npc", pick)
  local s = (D.Name("npc", pick) or "a vendor") .. (zone and (", " .. zone) or "")
  if #vendors > 1 then s = s .. (" +%d more"):format(#vendors - 1) end
  return s
end

-- why there is no farming estimate
local function noFarmWhy(item)
  local info = D.Item(item)
  local gather = R.Gather(item)
  if gather == "de" then return "from disenchanting" end
  if gather and not PL.HasSkill(R.GATHER_SKILL[gather]) then return "you don't have " .. R.GATHER_SKILL[gather] end
  if info.npcDrops and #info.npcDrops > 0 then
    local from = "drops from " .. (D.Name("npc", info.npcDrops[1]) or "?")
    if not ns.Drops.Available() then return from .. "; drop chances need the TomeOfForever_Drops addon" end
    -- neither Wowhead (through the database) nor the CMaNGOS database has a chance for it
    return from .. "; no drop chance known"
  end
  if info.objectDrops and #info.objectDrops > 0 then return "found in " .. (D.Name("object", info.objectDrops[1]) or "?") end
  if info.questRewards and #info.questRewards > 0 then
    return "quest reward: " .. (D.Name("quest", info.questRewards[1]) or "?")
  end
  if info.itemDrops and #info.itemDrops > 0 then return "inside " .. (D.Name("item", info.itemDrops[1]) or "?") end
  return "no other source known"
end

--[[ The verdict for lack more of item: group, why, priceEach, hours.
  vendor when a vendor sells it at least as cheap as the AH. Else buy when the AH cost is no more than the farming
  time is worth at your gold per hour, farm when it is. Without a price or an estimate, the side we know wins. ]]
function PL.Judge(item, lack)
  local price, where = R.BuyPrice(item)
  if where == "vendor" then return "vendor", vendorWhy(item), price, nil end
  local ah = R.AuctionPrice(item)
  local hours, how = PL.FarmEstimate(item, math.max(lack, 1))
  if ah and hours then
    if ah * lack <= hours * PL.GoldPerHour() then
      return "buy", "cheaper than " .. PL.Duration(hours) .. " of farming", ah, hours
    end
    return "farm", "about " .. PL.Duration(hours) .. ": " .. how, ah, hours
  end
  if hours then return "farm", "about " .. PL.Duration(hours) .. ": " .. how .. " (no AH price)", nil, hours end
  local why = noFarmWhy(item)
  if ah then return "buy", why, ah, nil end
  -- neither side is known: quest rewards and drops are farmed, the rest is asked for on the AH
  local info = D.Item(item)
  local farmable = (info.npcDrops and #info.npcDrops > 0) or (info.objectDrops and #info.objectDrops > 0)
    or (info.questRewards and #info.questRewards > 0)
  if farmable and not (R.Gather(item) and not PL.HasSkill(R.GATHER_SKILL[R.Gather(item)])) then
    return "farm", why, nil, nil
  end
  return "buy", why .. (R.HasAuctionator() and " (no AH price yet)" or ""), nil, nil
end

-- what one craft's reagents cost to buy, per item made; nil when a price is missing
local function craftCost(rec)
  local total = 0
  for _, r in ipairs(rec.reagents) do
    local p = R.BuyPrice(r[1])
    if not p then return nil end
    total = total + p * r[2]
  end
  return total / math.max(rec.out[2], 1)
end

-- someone with the profession, for "Mira is an alchemist"
local CRAFTER_IS = { [171] = "is an alchemist", [164] = "is a blacksmith", [165] = "is a leatherworker",
  [197] = "is a tailor", [202] = "is an engineer", [333] = "is an enchanter", [185] = "is a cook",
  [186] = "is a miner", [129] = "has First Aid", [40] = "has Poisons" }

-- Someone else who can make this recipe: a TOF crafter who said they know it ("Mira crafts it"), else one of your
-- characters, else a crafter heard from, with the profession at the recipe's skill ("Mira is an alchemist"). nil
-- when there is nobody.
local function whoCrafts(rid, rec)
  local CR, INV = ns.Crafting, ns.Inventory
  local list = (CR and CR.CraftersFor) and CR.CraftersFor(rid) or {}
  if list[1] then return list[1].name .. " crafts it" .. (#list > 1 and (" (+" .. (#list - 1) .. ")") or "") end
  local need = rec.rank or 1
  local is = CRAFTER_IS[rec.skill] or ("has " .. (R.SkillName(rec.skill) or "it"))
  for _, c in ipairs((INV and INV.Characters) and INV.Characters() or {}) do
    local s = c.key ~= INV.me and c.record.skills and c.record.skills[rec.skill]
    if s and (s[1] or 0) >= need then return c.name .. " " .. is end
  end
  for _, c in ipairs((CR and CR.Crafters) and CR.Crafters() or {}) do
    local r = c.profs and c.profs[rec.skill]
    if r and r >= need then return c.name .. " " .. is end
  end
  return nil
end

-- Do you craft this reagent, or get it another way? craft, why
function PL.CraftChoice(item, rid)
  if not rid or R.CraftIsSecondary(item) then return false, nil end
  local rec = R.Get(rid)
  local skill = R.SkillName(rec.skill) or "this profession"
  if R.Known(rid) then
    local price, cost = R.BuyPrice(item), craftCost(rec)
    if price and cost and price < cost then return false, "cheaper than its reagents" end
    return true, "you know it"
  end
  if R.Scanned(rec.skill) then
    local who = whoCrafts(rid, rec)
    return false, "you don't know this recipe" .. (who and (" · " .. who) or "")
  end
  if PL.HasSkill(skill) then return true, "open " .. skill .. " once to check you know it" end
  return false, whoCrafts(rid, rec) or ("you don't have " .. skill)
end

---------------------------------------------------------------------------------------------------------------------
-- Checkboxes (per character): a checked line is handled; it leaves the totals, the share and the AH search
---------------------------------------------------------------------------------------------------------------------
local function checks()
  ns.char.planChecked = ns.char.planChecked or {}
  return ns.char.planChecked
end

function PL.IsChecked(item) return ns.char ~= nil and checks()[item] == true end

function PL.SetChecked(item, on)
  checks()[item] = on and true or nil
  ns.Fire("PLAN_CHANGED")
end

---------------------------------------------------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------------------------------------------------
-- "14 days", "5 h", "today"
local function span(s)
  if s <= 0 then return "today" end
  if s >= 86400 then
    local d = math.floor(s / 86400 + 0.5)
    return d == 1 and "1 day" or (d .. " days")
  end
  return math.ceil(s / 3600) .. " h"
end

-- A cooldown recipe's crafts for this character: the wait for its running cooldown, then one craft per cooldown.
-- "8 crafts · 14 days (one every 2 days)"
local function cooldownTime(rid, cd, crafts)
  local inv = ns.Inventory and ns.Inventory.Get()
  local at = inv and inv.cooldowns and inv.cooldowns[rid]
  local wait = at and math.max(0, at - time()) or 0
  if crafts <= 1 then return wait > 0 and ("ready in " .. span(wait)) or "ready now" end
  return ("%d crafts · %s (one every %s)"):format(crafts, span(wait + (crafts - 1) * cd), span(cd))
end

local function reagentSummary(rec, crafts)
  local main
  for _, r in ipairs(rec.reagents) do if not main or r[2] > main[2] then main = r end end
  if not main then return nil end
  return ("%d %s"):format(main[2] * math.max(crafts, 1), R.ItemName(main[1]) or ("#" .. main[1]))
end

--[[ plan = {
    goals = { { goal, item, want, have, left, skill, rank, known, reagents, crafted, progress } },
    groups = { { key, label, verdict, rows = { row... } } } (empty groups left out),
    rows = { row... }, totals = { buy, buyMissing, farmHours, open, fees },
  }
  A recipe that needs a machine (Sewing Machine...) puts the machine on the list once; a goal's crafter's fee
  (per craft) goes to totals.fees.
  row = { item, need, have, lack, crafts, group, why, price, cost, hours, checked, done, skill } ]]
function PL.Build()
  local pool, byItem, list = {}, {}, {}
  local decisions = {}

  local function decide(node)
    local d = decisions[node.item]
    if not d then
      local craft, why = PL.CraftChoice(node.item, node.recipe)
      d = { craft = craft, why = why, recipe = node.recipe }
      decisions[node.item] = d
    end
    return d.craft
  end

  local function row(item, isCraft)
    local r = byItem[item]
    if not r then
      r = { item = item, need = 0, have = 0, lack = 0, crafts = 0, isCraft = isCraft }
      byItem[item] = r
      list[#list + 1] = r
    end
    return r
  end

  local machinesNeeded = {}   -- [machine itemID] = the first recipe that needs it
  local function needMachine(rid)
    local m = R.Machine(rid)
    if m and not machinesNeeded[m] then machinesNeeded[m] = rid end
  end
  local fees = 0

  -- a tree's lines onto the list: crafted reagents you make (and their own reagents), and the rest
  local function walk(node, acc)
    for _, c in ipairs(node.children) do
      if c.recipe and c.open then
        local r = row(c.item, true)
        r.need, r.have, r.lack = r.need + c.need, r.have + c.have, r.lack + c.lack
        r.crafts = r.crafts + (c.crafts or 0)
        r.recipe = c.recipe
        needMachine(c.recipe)
        if not acc.seen[c.item] then acc.seen[c.item] = true; acc.crafted = acc.crafted + 1 end
        walk(c, acc)
      else
        local r = row(c.item, false)
        r.need, r.have, r.lack = r.need + c.need, r.have + c.have, r.lack + c.lack
        if not acc.seen[c.item] then acc.seen[c.item] = true; acc.reagents = acc.reagents + 1 end
        acc.leafNeed, acc.leafHave = acc.leafNeed + c.need, acc.leafHave + c.have
      end
    end
  end

  local goals = {}
  for _, g in ipairs(G.List()) do
    if g.kind == "item" then
      local want, have = g.count or 1, R.Have(g.id)
      local info = { goal = g, item = g.id, want = want, have = have, left = math.max(want - have, 0),
        reagents = 0, crafted = 0 }
      local leafNeed, leafHave = 0, 0
      local crafted = R.For(g.id) and not R.CraftIsSecondary(g.id)
      if crafted and info.left > 0 then
        local root = R.Tree(g.id, info.left, decide, nil, pool)
        local rec = R.Get(root.recipe)
        info.skill, info.rank, info.known = R.SkillName(rec.skill), rec.rank, R.Known(root.recipe)
        needMachine(root.recipe)
        if g.fee then
          info.fee = g.fee * math.ceil(info.left / math.max(rec.out[2] or 1, 1))
          fees = fees + info.fee
        end
        local acc = { seen = {}, crafted = 0, reagents = 0, leafNeed = 0, leafHave = 0 }
        walk(root, acc)
        info.crafted, info.reagents = acc.crafted, acc.reagents
        leafNeed, leafHave = acc.leafNeed, acc.leafHave
      elseif info.left > 0 then
        -- not crafted (or crafting is the second way): the goal item itself is on the list
        if pool[g.id] == nil then pool[g.id] = have end
        local got = math.min(pool[g.id], want)
        pool[g.id] = pool[g.id] - got
        local r = row(g.id, false)
        r.need, r.have, r.lack = r.need + want, r.have + got, r.lack + (want - got)
        r.isGoal = true
        info.reagents = 1
      end
      -- progress: the goal items you have, and the reagents gathered toward the rest
      local frac = leafNeed > 0 and (leafHave / leafNeed) or 0
      info.progress = want > 0 and math.min(1, (math.min(have, want) + info.left * frac) / want) or 1
      goals[#goals + 1] = info
    end
  end

  -- a machine a craft needs: one, unless you have one already. You make it yourself (you know its recipe): its
  -- reagents go on the list too. (A machine's own recipe needing a machine is not followed.)
  local machineList = {}
  for m, rid in pairs(machinesNeeded) do machineList[#machineList + 1] = { m = m, rid = rid } end
  table.sort(machineList, function(a, b) return a.m < b.m end)
  for _, e in ipairs(machineList) do
    local m = e.m
    if pool[m] == nil then pool[m] = R.Have(m) end
    local got = math.min(pool[m], 1)
    pool[m] = pool[m] - got
    local mr = R.For(m) and R.For(m)[1]
    local craft, why = false, nil
    if got < 1 and mr then craft, why = PL.CraftChoice(m, mr) end
    local r = row(m, craft and true or false)
    r.need, r.have, r.lack = r.need + 1, r.have + got, r.lack + (1 - got)
    r.machineFor = e.rid
    if craft then
      decisions[m] = { craft = true, why = why, recipe = mr }
      r.recipe, r.crafts = mr, r.crafts + 1
      local mroot = R.Tree(m, 1, decide, mr, pool)
      walk(mroot, { seen = {}, crafted = 0, reagents = 0, leafNeed = 0, leafHave = 0 })
    end
  end

  -- verdicts
  local totals = { buy = 0, buyMissing = 0, farmHours = 0, open = 0, fees = fees }
  local present = {}
  for _, r in ipairs(list) do
    present[r.item] = true
    r.checked = PL.IsChecked(r.item)
    r.done = r.lack <= 0
    if r.isCraft then
      local d = decisions[r.item]
      local rec = R.Get(r.recipe)
      r.group, r.skill = "craft", R.SkillName(rec.skill)
      local why = d and d.why or "craft it"
      local parts = {}
      if r.machineFor then
        local mrec = R.Get(r.machineFor)
        parts[1] = "needed to craft " .. ((mrec and mrec.name) or "it")
      end
      if rec.cd and r.crafts > 0 then
        -- a cooldown craft you know: how long it takes says more than "you know it"
        if why ~= "you know it" then parts[#parts + 1] = why end
        parts[#parts + 1] = cooldownTime(r.recipe, rec.cd, r.crafts)
      else
        parts[#parts + 1] = why
        parts[#parts + 1] = reagentSummary(rec, r.crafts)
      end
      r.why = table.concat(parts, " · ")
      r.price = R.BuyPrice(r.item)
    else
      local d = decisions[r.item]
      r.group, r.why, r.price, r.hours = PL.Judge(r.item, r.lack)
      if r.machineFor then
        local rec = R.Get(r.machineFor)
        r.why = "needed to craft " .. ((rec and rec.name) or "it") .. " · " .. (r.why or "")
      end
      if d and not d.craft and d.why and r.group == "buy" then
        -- a craft you don't do: say why first
        r.why = d.why .. (r.price and "" or (R.HasAuctionator() and " (no AH price yet)" or ""))
        r.skill = R.SkillName(R.Get(d.recipe).skill)
      end
    end
    r.cost = r.price and r.price * math.max(r.lack, 0) or nil
    if not r.done and not r.checked then
      totals.open = totals.open + 1
      if r.group == "buy" or r.group == "vendor" then
        if r.cost then totals.buy = totals.buy + r.cost else totals.buyMissing = totals.buyMissing + 1 end
      elseif r.group == "farm" and r.hours then
        totals.farmHours = totals.farmHours + r.hours
      end
    end
  end
  -- checks of lines that left the list go with them
  if ns.char and ns.char.planChecked then
    for item in pairs(ns.char.planChecked) do if not present[item] then ns.char.planChecked[item] = nil end end
  end

  local groups = {}
  for _, def in ipairs(PL.GROUPS) do
    local rows = {}
    for _, r in ipairs(list) do if r.group == def.key then rows[#rows + 1] = r end end
    table.sort(rows, function(a, b)
      local da, db = a.done or a.checked, b.done or b.checked
      if da ~= db then return not da end
      local na, nb = R.ItemName(a.item) or "", R.ItemName(b.item) or ""
      if na ~= nb then return na < nb end
      return a.item < b.item
    end)
    if #rows > 0 then groups[#groups + 1] = { key = def.key, label = def.label, verdict = def.verdict, rows = rows } end
  end
  return { goals = goals, groups = groups, rows = list, totals = totals }
end

-- What is still open in a group: rows that lack something and aren't checked
function PL.Open(plan, groupKeys)
  local want = {}
  for _, k in ipairs(groupKeys) do want[k] = true end
  local out = {}
  for _, g in ipairs(plan.groups) do
    if want[g.key] then
      for _, r in ipairs(g.rows) do
        if not r.done and not r.checked then out[#out + 1] = r end
      end
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Search the AH for the Buy lines (Auctionator's public API only)
---------------------------------------------------------------------------------------------------------------------
PL.ahOpen = false
ns.Listen("LOADED", function()
  ns.On("AUCTION_HOUSE_SHOW", function() PL.ahOpen = true; ns.Fire("AH_CHANGED") end)
  ns.On("AUCTION_HOUSE_CLOSED", function() PL.ahOpen = false; ns.Fire("AH_CHANGED") end)
end)

local function auctionator()
  return Auctionator and Auctionator.API and Auctionator.API.v1
end

function PL.CanSearchAH()
  local api = auctionator()
  return api ~= nil and (api.MultiSearchExact ~= nil or api.MultiSearch ~= nil or api.CreateShoppingList ~= nil)
end

-- At the auction house: search every Buy line now. Elsewhere: keep them as an Auctionator shopping list named
-- after the addon, for the next visit. Returns ok, message.
function PL.SearchAH(plan)
  local api = auctionator()
  if not api then return false, "Search AH needs Auctionator." end
  local names = {}
  for _, r in ipairs(PL.Open(plan, { "buy" })) do
    local n = R.ItemName(r.item)
    if n then names[#names + 1] = n end
  end
  if #names == 0 then return false, "nothing left to buy." end
  local caller = ns.KEY
  if PL.ahOpen and (api.MultiSearchExact or api.MultiSearch) then
    local ok, err = pcall(api.MultiSearchExact or api.MultiSearch, caller, names)
    if ok then return true, ("searching the AH for %d items."):format(#names) end
    return false, "Auctionator could not search: " .. tostring(err)
  end
  if api.CreateShoppingList then
    local terms = {}
    for i, n in ipairs(names) do
      local term = n
      if api.ConvertToSearchString then
        local ok, s = pcall(api.ConvertToSearchString, caller, { searchString = n, isExact = true })
        if ok and type(s) == "string" then term = s end
      end
      terms[i] = term
    end
    local ok, err = pcall(api.CreateShoppingList, caller, ns.SHORT, terms)
    if ok then
      return true, ("Auctionator shopping list \"%s\" has the %d items to buy. Open the auction house to search it.")
        :format(ns.SHORT, #names)
    end
    return false, "Auctionator could not make the list: " .. tostring(err)
  end
  return false, "open the auction house first."
end
