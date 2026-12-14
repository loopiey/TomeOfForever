-- What each character is at, for the Characters tab: level, gold, professions, raid lockouts, attunements and keys
-- (the quests that give them), reputations. Read from the game at login and logout and when it changes, and kept on
-- the character's inventory record, so every character's show from any of them.
local _, ns = ...

local U = ns.Util
local CH = {}
ns.Characters = CH

-- Attunements: the quest that gives each; a pair is Alliance's and Horde's quest. notOut: the raid isn't on Forever
-- yet. More to add when they come out: Blackwing Lair 7761 (Blackhand's Command), Naxxramas 9121/9122/9123.
CH.ATTUNEMENTS = {
  { name = "Molten Core", quests = { 7848 }, notOut = true },           -- Attunement to the Core
  { name = "Onyxia's Lair", quests = { 6502, 6602 }, notOut = true },   -- Drakefire Amulet / Blood of the Black Dragon Champion
}

-- the professions' skill lines, by the name the skill list uses
local SKILLS = {
  ["First Aid"] = 129, Alchemy = 171, Blacksmithing = 164, Cooking = 185, Enchanting = 333, Engineering = 202,
  Fishing = 356, Herbalism = 182, Leatherworking = 165, Mining = 186, Skinning = 393, Tailoring = 197,
}
CH.SKILL_NAME = {}
for name, id in pairs(SKILLS) do CH.SKILL_NAME[id] = name end
CH.PRIMARY = { [171] = true, [164] = true, [333] = true, [202] = true, [182] = true, [165] = true, [186] = true,
  [393] = true, [197] = true }

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
function CH.StandingName(s)
  return (s and _G["FACTION_STANDING_LABEL" .. s]) or STANDING[s or 0] or "?"
end

local function me() return ns.Inventory and ns.Inventory.Get() end
local function num(v) return type(v) == "number" and U.Readable(v) end
local function str(v) return type(v) == "string" and U.Readable(v) and v ~= "" end

-- gold: the game says 0 while logging in and out. A 0 only counts when the money changed (PLAYER_MONEY), or as the
-- first amount TOF hears of.
local function readBasics(event)
  local rec = me()
  if not rec then return end
  local level = UnitLevel and UnitLevel("player")
  if num(level) and level > 0 then rec.level = level end
  local money = GetMoney and GetMoney()
  if num(money) and (money > 0 or event == "PLAYER_MONEY" or rec.money == nil) then rec.money = money end
  rec.seen = time()
  if rec.money and event ~= "PLAYER_LOGOUT" then CH.NoteGold() end
end

-- professions: { [skill line] = { rank, max, name } }. Skills under a folded header aren't listed: those keep what was read
-- before.
local function readSkills()
  local rec = me()
  if not rec then return end
  local found = {}
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, header, _, rank, _, _, max = GetSkillLineInfo(i)
      local id = str(name) and not header and SKILLS[name]
      if id and num(rank) and num(max) then found[id] = { rank, max, name } end
    end
  elseif GetProfessions and GetProfessionInfo then
    local list = { GetProfessions() }
    for i = 1, 6 do
      local idx = list[i]
      if idx then
        local name, _, rank, max, _, _, line = GetProfessionInfo(idx)
        if num(line) and num(rank) and num(max) then found[line] = { rank, max, str(name) and name or nil } end
      end
    end
  end
  if next(found) then
    rec.skills = rec.skills or {}
    for id, v in pairs(found) do rec.skills[id] = v end
  end
end

-- raid lockouts: { { name, resetAt, done, total } }
local function readLockouts()
  local rec = me()
  if not (rec and GetNumSavedInstances and GetSavedInstanceInfo) then return end
  local n = GetNumSavedInstances()
  if not num(n) then return end
  local list, now = {}, time()
  for i = 1, n do
    local name, _, reset, _, locked, extended, _, _, _, _, total, done = GetSavedInstanceInfo(i)
    if str(name) and num(reset) and reset > 0 and U.Readable(locked) and U.Readable(extended) and (locked or extended) then
      list[#list + 1] = { name = name, resetAt = now + reset, total = num(total) and total or nil,
        done = num(done) and done or nil }
    end
  end
  rec.lockouts, rec.lockoutsTime = list, now
end

local function questDone(id)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(id) end
  if IsQuestFlaggedCompleted then return IsQuestFlaggedCompleted(id) end
end

local function readAttunements()
  local rec = me()
  if not rec then return end
  local done = rec.attuned or {}   -- a quest done stays done (the game may flag one just turned in a moment later)
  for _, a in ipairs(CH.ATTUNEMENTS) do
    for _, q in ipairs(a.quests) do
      local ok = questDone(q)
      if U.Readable(ok) and ok then done[q] = true end
    end
  end
  rec.attuned, rec.attunedTime = done, time()
end

-- reputations: { [faction] = { name, standing, value, max, group } }, value and max within the standing. Factions
-- under a folded header aren't listed: those keep what was read before.
local function readReps()
  local rec = me()
  local CR = C_Reputation
  local count = (CR and CR.GetNumFactions) or GetNumFactions   -- newer clients: C_Reputation only
  local byIndex = CR and CR.GetFactionDataByIndex
  if not (rec and count and (byIndex or GetFactionInfo)) then return end
  local n = count()
  if not num(n) then return end
  rec.reps = rec.reps or {}
  local group
  for i = 1, n do
    local name, standing, low, high, value, header, hasRep, id
    if byIndex then
      local d = byIndex(i)
      if type(d) == "table" then
        name, standing, low, high, value = d.name, d.reaction, d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding
        header, hasRep, id = d.isHeader, d.isHeaderWithRep, d.factionID
      end
    else
      local r = { GetFactionInfo(i) }
      name, standing, low, high, value, header, hasRep, id = r[1], r[3], r[4], r[5], r[6], r[9], r[11], r[14]
    end
    if str(name) and U.Readable(header) and U.Readable(hasRep) then
      if header then group = name end
      if (not header or hasRep) and num(standing) and num(low) and num(high) and num(value) then
        local key = num(id) and id > 0 and id or name
        rec.reps[key] = { name = name, standing = standing, value = value - low, max = high - low, group = group, order = i }
      end
    end
  end
  rec.repsTime = time()
end

-- everything that is cheap to read again; the Characters tab calls it before it shows this character
-- (at logout without the gold and level: the game no longer has them)
function CH.Read(event)
  if InCombatLockdown and InCombatLockdown() then return end
  if event ~= "PLAYER_LOGOUT" then readBasics(event) end
  readSkills()
  readReps()
  readAttunements()
end

ns.Listen("LOADED", function()
  ns.On("PLAYER_ENTERING_WORLD", function(event)
    CH.Read(event)
    if RequestRaidInfo then RequestRaidInfo() end   -- the game answers with UPDATE_INSTANCE_INFO
  end)
  ns.On("PLAYER_LOGOUT", CH.Read)
  ns.On("PLAYER_MONEY", readBasics)
  ns.On("PLAYER_LEVEL_UP", readBasics)
  ns.On("BAG_UPDATE_DELAYED", readBasics)   -- after login, once the bags are in
  ns.On("UPDATE_INSTANCE_INFO", readLockouts)
  ns.On("TRADE_SKILL_SHOW", readSkills)
  ns.On("QUEST_TURNED_IN", function(_, questID)
    local rec = me()
    if not (rec and num(questID)) then return end
    for _, a in ipairs(CH.ATTUNEMENTS) do
      for _, q in ipairs(a.quests) do
        if q == questID then rec.attuned = rec.attuned or {}; rec.attuned[q] = true end
      end
    end
  end)
  -- a boss down may start a lockout: ask again (BOSS_KILL is missing on some clients)
  pcall(ns.On, "BOSS_KILL", function() if RequestRaidInfo then RequestRaidInfo() end end)
end)

---------------------------------------------------------------------------------------------------------------------
-- Reading it back
---------------------------------------------------------------------------------------------------------------------
-- a character's lockouts that haven't reset yet, soonest first
function CH.Lockouts(rec)
  local out, now = {}, time()
  for _, l in ipairs(rec and rec.lockouts or {}) do
    if l.resetAt and l.resetAt > now then out[#out + 1] = l end
  end
  table.sort(out, function(a, b) if a.resetAt ~= b.resetAt then return a.resetAt < b.resetAt end return a.name < b.name end)
  return out
end

-- is this character attuned: true, false, or nil when not read yet. Also the quest to show (its faction's).
function CH.Attuned(rec, a)
  local quest = a.quests[1]
  if #a.quests == 2 and rec and rec.faction == "Horde" then quest = a.quests[2] end
  if not (rec and rec.attunedTime) then return nil, quest end
  for _, q in ipairs(a.quests) do
    if rec.attuned and rec.attuned[q] then return true, quest end
  end
  return false, quest
end

-- reputations in the game's order: { { name, standing, value, max, group } }
function CH.Reps(rec)
  local out = {}
  for _, r in pairs(rec and rec.reps or {}) do out[#out + 1] = r end
  table.sort(out, function(a, b)
    if (a.order or 0) ~= (b.order or 0) then return (a.order or 0) < (b.order or 0) end
    return a.name < b.name
  end)
  return out
end

-- gold on every character
function CH.TotalMoney()
  local sum = 0
  for _, c in ipairs(ns.Inventory.Characters()) do sum = sum + (c.record.money or 0) + (c.record.mailMoney or 0) end
  return sum
end

-- Gold on every character, once per day (the last amount of the day): ns.db.goldDays[day] = copper. Kept GOLD_DAYS.
CH.GOLD_DAYS = 180
local function dayNow() return math.floor(time() / 86400) end
function CH.NoteGold()
  if not ns.db then return end
  ns.db.goldDays = ns.db.goldDays or {}
  local g, today = ns.db.goldDays, dayNow()
  g[today] = CH.TotalMoney()
  for d in pairs(g) do if d < today - CH.GOLD_DAYS then g[d] = nil end end
end

-- { { day, copper }, ... } newest first; DayTime(day) is when it starts
function CH.GoldHistory()
  local out = {}
  for d, v in pairs(ns.db and ns.db.goldDays or {}) do out[#out + 1] = { d, v } end
  table.sort(out, function(a, b) return a[1] > b[1] end)
  return out
end
function CH.DayTime(day) return day * 86400 end

-- "3 days", "5 h", "20 min"
function CH.Left(sec)
  if sec >= 86400 then
    local d = math.floor(sec / 86400 + 0.5)
    return d == 1 and "1 day" or (d .. " days")
  end
  if sec >= 3600 then return ("%d h"):format(math.floor(sec / 3600 + 0.5)) end
  return ("%d min"):format(math.max(1, math.floor(sec / 60 + 0.5)))
end
