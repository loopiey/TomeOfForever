-- Profession cooldowns (Mooncloth, the transmutes...): when each character's are ready again, for the Welcome page's
-- reminders. Read from the game's cooldowns of the recipes this character knows (after its profession window was
-- opened once), at login and when cooldowns change out of combat; kept on its inventory record so every character's
-- show. Settings: Reminders.
local _, ns = ...

local U, R = ns.Util, ns.Recipes
local CD = {}
ns.Cooldowns = CD

function CD.Enabled() return not (ns.db and ns.db.cooldownsOff) end

local function spellCooldown(id)
  if C_Spell and C_Spell.GetSpellCooldown then
    local info = C_Spell.GetSpellCooldown(id)
    if type(info) == "table" then return info.startTime, info.duration end
    return nil
  end
  if GetSpellCooldown then return GetSpellCooldown(id) end
end

-- this character's recipes that have a cooldown (a handful): the ones its profession window showed, and the ones the
-- game says it knows (no window needed); found again at login and when it learns recipes
local cached
local function knows(rid)
  local fn = IsPlayerSpell or IsSpellKnown
  if not fn then return false end
  local ok, v = pcall(fn, rid)
  return ok and v == true
end
local function known()
  if not cached then
    cached = {}
    local mine = ns.char and ns.char.known or {}
    for rid, rec in pairs(R.Data().recipes) do
      if rec.cd and (mine[rid] or knows(rid)) then cached[#cached + 1] = rid end
    end
  end
  return cached
end

local WRAP = 4294967.296

-- note when each is ready: the time() it is or got ready
function CD.Read()
  if InCombatLockdown and InCombatLockdown() then return end
  local rec = ns.Inventory.Get()
  if not rec then return end
  local list = known()
  if #list == 0 then return end
  rec.cooldowns = rec.cooldowns or {}
  local now, clock = time(), GetTime()
  local changed = false
  for _, rid in ipairs(list) do
    local start, duration = spellCooldown(rid)
    if type(start) == "number" and type(duration) == "number" and U.Readable(start) and U.Readable(duration) then
      -- a cooldown started before the computer was switched on comes back 2^32 ms (49.7 days) late
      -- (then before 0: start 0 alone means no cooldown)
      local left = 0
      if start ~= 0 and duration > 2 then
        if start > clock then start = start - WRAP end
        left = start + duration - clock
      end
      local old = rec.cooldowns[rid]
      -- ready: the time it got ready (else first seen ready), so each time it gets ready is its own notice: told once,
      -- and a dismissed one doesn't hide the next
      local at = left > 0 and math.floor(now + left) or ((old and old > 0 and old <= now) and old or now)
      if old == nil or math.abs(old - at) > 2 then changed = true end   -- a second's drift between reads isn't a change
      rec.cooldowns[rid] = at
    end
  end
  if changed then ns.Fire("COOLDOWNS_CHANGED") end
end

ns.Listen("LOADED", function()
  -- times saved before that was handled: 49.7 days too late
  local now = time()
  for _, rec in pairs(ns.db.inventory or {}) do
    for rid, at in pairs(rec.cooldowns or {}) do
      if at - now > 30 * 86400 then rec.cooldowns[rid] = math.floor(at - WRAP) end
    end
  end
  ns.On("PLAYER_ENTERING_WORLD", function()
    cached = nil
    CD.Read()
    if C_Timer then C_Timer.After(5, CD.Announce) end
  end)
  ns.Listen("COOLDOWNS_CHANGED", function() CD.Announce() end)
  ns.On("SPELL_UPDATE_COOLDOWN", CD.Read)
  ns.On("TRADE_SKILL_SHOW", CD.Read)
  ns.Listen("KNOWN_CHANGED", function() cached = nil; CD.Read() end)
end)

-- what is ready now, per character: { { name, class, recipes = { "Mooncloth", "Transmute" }, skill }, ... }
-- The transmutes share one cooldown: they show as one "Transmute".
function CD.Ready()
  local out = {}
  if not CD.Enabled() then return out end
  local now = time()
  for _, c in ipairs(ns.Inventory.Characters()) do
    local names, seen, skill, last = {}, {}, nil, 0
    for rid, at in pairs(c.record.cooldowns or {}) do
      local rec = R.Get(rid)
      if rec and at <= now then
        last = math.max(last, at)
        local name = (rec.name or ""):find("^Transmute") and "Transmute" or (rec.name or ("Recipe " .. rid))
        if not seen[name] then seen[name] = true; names[#names + 1] = name end
        skill = skill or rec.skill
      end
    end
    if #names > 0 then
      table.sort(names)
      out[#out + 1] = { name = c.name, class = c.class, recipes = names, skill = skill, key = c.key, at = last }
    end
  end
  return out
end

-- Told once in chat and on screen when it gets ready, for every character: the ones that got ready while you were away
-- a moment after login, the next one by a timer. Cooldowns under ANNOUNCE_MIN (the hourly transmutes) only count on
-- the bell. ns.db.cooldownTold[character:name] = the time it got ready.
local ANNOUNCE_MIN = 20 * 3600
local timer

local function groupName(rec, rid)
  return (rec.name or ""):find("^Transmute") and "Transmute" or (rec.name or ("Recipe " .. rid))
end

function CD.Announce()
  if timer then timer:Cancel(); timer = nil end
  if not (CD.Enabled() and ns.db) then return end
  ns.db.cooldownTold = ns.db.cooldownTold or {}
  local told, now, nextAt, live = ns.db.cooldownTold, time(), nil, {}
  for _, c in ipairs(ns.Inventory.Characters()) do
    local groups = {}
    for rid, at in pairs(c.record.cooldowns or {}) do
      local rec = R.Get(rid)
      if rec and (rec.cd or 0) >= ANNOUNCE_MIN then
        local name = groupName(rec, rid)
        if not groups[name] or at > groups[name] then groups[name] = at end
      end
    end
    for name, at in pairs(groups) do
      local id = tostring(c.key) .. ":" .. name
      live[id] = true
      if at > now then
        if not nextAt or at < nextAt then nextAt = at end
      elseif told[id] ~= at then
        told[id] = at
        local hex = U.ClassHex(c.class)
        local text = name .. " ready on " .. (hex and U.Color(hex, c.name) or tostring(c.name)) .. "."
        ns.Print(text)
        if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(text, 0.38, 0.82, 0.44) end
      end
    end
  end
  for id in pairs(told) do if not live[id] then told[id] = nil end end
  if nextAt and C_Timer and C_Timer.NewTimer then
    timer = C_Timer.NewTimer(math.min(nextAt - now + 1, 86400), CD.Announce)
  end
end
