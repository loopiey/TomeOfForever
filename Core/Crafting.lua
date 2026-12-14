-- Crafting with other players:
--  * the fees you pay: a trade where you gave a crafter materials and paid gold, and got a crafted item back
--  * the trade helper's list: what of your plan to hand over (Views/Crafting.lua shows it beside the trade window)
--  * you as a crafter (per character): listed or not, your fee, a note
--  * the crafter network: TOF players ask "who can craft this?" and post craft requests; listed crafters who know the
--    recipe answer by whisper. Addon messages through your guild only: on Forever a chat channel drops addon messages,
--    so TOF joins none (it leaves the TOFCrafters channel older versions joined). Online means "answered a moment
--    ago": nothing is checked on a timer.
local _, ns = ...

local U, R = ns.Util, ns.Recipes
local CR = {}
ns.Crafting = CR

local PREFIX = "TOF"            -- registered in Core/Opened.lua
local CHANNEL = "TOFCrafters"
local REQUEST_LIFE = 2 * 3600   -- a craft request stays open this long
local ONLINE_FOR = 15 * 60      -- answered within this: online
local ASK_AGAIN = 20            -- seconds before the same question goes out again
local KEEP_CRAFTERS = 30 * 86400
local MAX_FEES = 300
local FEE_WINDOW = 30 * 60      -- materials, the item back and the gold can come in several trades

local function str(v) return type(v) == "string" and U.Readable(v) and v ~= "" and v or nil end
local function num(v) return type(v) == "number" and U.Readable(v) and v or nil end

---------------------------------------------------------------------------------------------------------------------
-- Fees you paid
---------------------------------------------------------------------------------------------------------------------
local function fees()
  ns.db.feesPaid = ns.db.feesPaid or {}
  return ns.db.feesPaid
end

-- item: what was crafted (may be nil), fee: copper, crafter: their name
function CR.RecordFee(item, fee, crafter)
  if not (fee and fee > 0) then return end
  local list = fees()
  table.insert(list, 1, { at = time(), item = item, fee = fee, crafter = crafter, who = ns.Inventory.me })
  while #list > MAX_FEES do table.remove(list) end
  ns.Fire("FEES_CHANGED")
end

-- newest first; item nil: all of them
function CR.Fees(item)
  local out = {}
  for _, e in ipairs(ns.db and ns.db.feesPaid or {}) do
    if item == nil or e.item == item then out[#out + 1] = e end
  end
  return out
end

function CR.LastFee(item) return CR.Fees(item)[1] end

---------------------------------------------------------------------------------------------------------------------
-- The trade window: what is in it (events only); a finished trade may be a crafter's
---------------------------------------------------------------------------------------------------------------------
local trade              -- { partner, gave = { [id] = n }, got = { [id] = n }, money } while a trade is open
local recent = {}        -- [partner] = { at, money, gaveMats, crafted, recorded }: trades with them lately

local function unitName(unit)
  local first, second = UnitName(unit)
  first, second = str(first), str(second)
  if not first then return nil end
  return second and (first .. " " .. second) or first
end

local function slotItem(linkFn, infoFn, i)
  local link = linkFn and linkFn(i)
  if not str(link) then return nil end
  local id = tonumber(link:match("item:(%d+)"))
  local _, _, n = infoFn(i)
  return id, num(n) or 1
end

local function snapshot()
  if not trade then return end
  local gave, got = {}, {}
  for i = 1, 6 do   -- 7 is "will not be traded": the item an enchanter works on
    local id, n = slotItem(GetTradePlayerItemLink, GetTradePlayerItemInfo, i)
    if id then gave[id] = (gave[id] or 0) + n end
    id, n = slotItem(GetTradeTargetItemLink, GetTradeTargetItemInfo, i)
    if id then got[id] = (got[id] or 0) + n end
  end
  trade.gave, trade.got = gave, got
  trade.money = num(GetPlayerTradeMoney and GetPlayerTradeMoney()) or 0
  ns.Fire("TRADE_CHANGED")
end

function CR.Trade() return trade end

local function completed()
  local t = trade
  if not (t and t.partner) then return end
  local r = recent[t.partner]
  if not r or time() - r.at > FEE_WINDOW then
    r = { money = 0 }
    recent[t.partner] = r
  end
  r.at = time()
  r.money = r.money + (t.money or 0)
  if next(t.gave or {}) then r.gaveMats = true end
  for id in pairs(t.got or {}) do
    if not r.crafted and R.For(id) then r.crafted = id end
  end
  -- materials handed over, a crafted item back, gold paid: a fee (buying a finished item is not)
  if r.crafted and r.gaveMats and r.money > 0 and not r.recorded then
    r.recorded = true
    CR.RecordFee(r.crafted, r.money, t.partner)
  end
end

-- What of your plan to hand a crafter: your crafted goals you don't make yourself, each with its reagents (one level),
-- the machine its recipe needs, and the fee. { { item, recipe, lines = { { id, need, given } }, fee, feeGiven } }
function CR.TradeList()
  local out = {}
  local gave = trade and trade.gave or {}
  local money = trade and trade.money or 0
  for _, g in ipairs(ns.Goals.List()) do
    local left = (g.count or 1) - R.Have(g.id)
    local rids = g.kind == "item" and left > 0 and R.For(g.id)
    local rid = rids and R.Pick(g.id)
    if rid and not R.CraftIsSecondary(g.id) and not R.Known(rid) then
      local root = R.Tree(g.id, left, function() return false end, rid)
      local e = { item = g.id, recipe = rid, lines = {}, fee = g.fee }
      for _, c in ipairs(root.children) do
        e.lines[#e.lines + 1] = { id = c.item, need = c.need, given = gave[c.item] or 0 }
      end
      local m = R.Machine(rid)
      if m then e.lines[#e.lines + 1] = { id = m, need = 1, given = gave[m] or 0, machine = true } end
      e.feeGiven = g.fee and money >= g.fee or false
      out[#out + 1] = e
    end
  end
  return out
end

function CR.TradeHelpOn() return not (ns.db and ns.db.tradeHelpOff) end
function CR.SetTradeHelpOn(on) ns.db.tradeHelpOff = (not on) or nil; ns.Fire("TRADE_CHANGED") end

---------------------------------------------------------------------------------------------------------------------
-- You as a crafter (per character) and the network (account)
---------------------------------------------------------------------------------------------------------------------
local function me()
  ns.char.crafter = ns.char.crafter or {}
  return ns.char.crafter
end

function CR.Listed() return ns.char ~= nil and me().listed == true end
function CR.SetListed(on) me().listed = on or nil; ns.Fire("CRAFTERS_CHANGED"); ns.Notify.Changed() end
function CR.MyFee() return ns.char and me().fee or nil end
function CR.SetMyFee(c) me().fee = (c and c > 0) and math.floor(c) or nil; ns.Fire("CRAFTERS_CHANGED") end
function CR.MyNote() return ns.char and me().note or nil end
local function clean(text)
  text = (text or ""):gsub("|", "/"):gsub("[\r\n]", " "):match("^%s*(.-)%s*$")
  return text ~= "" and text:sub(1, 60) or nil
end
function CR.SetMyNote(text) me().note = clean(text); ns.Fire("CRAFTERS_CHANGED") end

-- "guild" (the default) or "off". "all" (guild and a hidden channel) was an older choice: it is "guild" now.
function CR.Network() return (ns.db and ns.db.craftNet == "off") and "off" or "guild" end

local function channelId()
  if not GetChannelName then return nil end
  local id = num((GetChannelName(CHANNEL)))
  return (id and id > 0) and id or nil
end

-- the channel older versions joined: it took a low number (/1) from the player's own channels
local function leaveOldChannel()
  if ns.db and ns.db.craftNet == "all" then ns.db.craftNet = nil end
  if channelId() and LeaveChannelByName then LeaveChannelByName(CHANNEL) end
end

function CR.SetNetwork(v)
  ns.db.craftNet = (v == "off") and "off" or nil
  ns.Fire("CRAFTERS_CHANGED")
end

-- where a question goes: { "guild" }, empty when nowhere
function CR.Reach()
  local out = {}
  if CR.Network() == "off" then return out end
  if IsInGuild and IsInGuild() then out[#out + 1] = "guild" end
  return out
end

local function broadcast(msg)
  local CI = C_ChatInfo
  if not (CI and CI.SendAddonMessage) then return false end
  local sent = false
  for _, where in ipairs(CR.Reach()) do
    if where == "guild" then pcall(CI.SendAddonMessage, PREFIX, msg, "GUILD") end
    sent = true
  end
  return sent
end

local function whisper(msg, to)
  local CI = C_ChatInfo
  if CI and CI.SendAddonMessage and to then pcall(CI.SendAddonMessage, PREFIX, msg, "WHISPER", to) end
end

-- your crafting professions: "165:300,197:285"
local function profText()
  local rec = ns.Inventory.Get()
  local bits = {}
  for skill, v in pairs(rec and rec.skills or {}) do
    if R.SkillName(skill) and type(v) == "table" and v[1] then bits[#bits + 1] = skill .. ":" .. v[1] end
  end
  table.sort(bits)
  return table.concat(bits, ",")
end

-- seconds until a cooldown recipe is ready again (0: ready), "" for other recipes
local function cdText(rid)
  local rec = ns.Inventory.Get()
  local at = rec and rec.cooldowns and rec.cooldowns[rid]
  if not (R.Get(rid) and R.Get(rid).cd) or at == nil then return "" end
  return tostring(math.max(0, at - time()))
end

local function answer(rid, to)
  whisper(("C1|A|%d|%d|%s|%s|%s"):format(rid, CR.MyFee() or 0, cdText(rid), profText(), CR.MyNote() or ""), to)
end

---------------------------------------------------------------------------------------------------------------------
-- The directory: crafters heard from. ns.db.crafters[name] = { whisper, fee, note, profs, recipes, cd, seen }
---------------------------------------------------------------------------------------------------------------------
local function crafters()
  ns.db.crafters = ns.db.crafters or {}
  return ns.db.crafters
end

local function heard(name, sender, fee, profs, note)
  local c = crafters()[name] or { recipes = {}, cd = {} }
  crafters()[name] = c
  c.whisper, c.seen = sender, time()
  c.fee = (fee and fee > 0) and fee or nil
  c.note = clean(note)
  c.profs = {}
  for skill, rank in (profs or ""):gmatch("(%d+):(%d+)") do c.profs[tonumber(skill)] = tonumber(rank) end
  return c
end

function CR.Online(c) return c.seen ~= nil and time() - c.seen <= ONLINE_FOR end

local function byOnline(a, b)
  local oa, ob = CR.Online(a), CR.Online(b)
  if oa ~= ob then return oa end
  if (a.fee or 0) ~= (b.fee or 0) then return (a.fee or 0) < (b.fee or 0) end
  return a.name < b.name
end

-- everyone heard from: { { name, whisper, fee, note, profs, recipes, cd, seen } }, online first, then cheapest
function CR.Crafters()
  local out = {}
  for name, c in pairs(crafters()) do c.name = name; out[#out + 1] = c end
  table.sort(out, byOnline)
  return out
end

-- those who said they know this recipe
function CR.CraftersFor(rid)
  local out = {}
  for _, c in ipairs(CR.Crafters()) do if c.recipes[rid] then out[#out + 1] = c end end
  return out
end

local asked = {}
local function rateOk(key)
  local now = GetTime and GetTime() or time()
  if asked[key] and now - asked[key] < ASK_AGAIN then return false end
  asked[key] = now
  return true
end

-- "who can craft this?": returns true when the question went out
function CR.Ask(rid)
  if not rateOk("Q" .. rid) then return true end
  return broadcast("C1|Q|" .. rid)
end

-- "which crafters are on?"
function CR.Who()
  if not rateOk("W") then return true end
  return broadcast("C1|W")
end

---------------------------------------------------------------------------------------------------------------------
-- Craft requests: yours (ns.db.myRequests[rid] = { at, fee, note }) and others' (ns.db.craftRequests)
---------------------------------------------------------------------------------------------------------------------
local function mine()
  ns.db.myRequests = ns.db.myRequests or {}
  return ns.db.myRequests
end
local function theirs()
  ns.db.craftRequests = ns.db.craftRequests or {}
  return ns.db.craftRequests
end

local function open(r) return r and time() - r.at < REQUEST_LIFE end

function CR.MyRequest(rid)
  local r = mine()[rid]
  return open(r) and r or nil
end

-- post one: returns true when it went out
function CR.Request(rid, fee, note)
  mine()[rid] = { at = time(), fee = fee, note = clean(note) }
  ns.Fire("CRAFTERS_CHANGED")
  return broadcast(("C1|R|%d|%d|%s"):format(rid, fee or 0, clean(note) or ""))
end

function CR.CancelRequest(rid)
  mine()[rid] = nil
  broadcast("C1|X|" .. rid)
  ns.Fire("CRAFTERS_CHANGED")
end

-- your open requests: { { rid, at, fee, note } } newest first
function CR.MyRequests()
  local out = {}
  for rid, r in pairs(mine()) do
    if open(r) then out[#out + 1] = { rid = rid, at = r.at, fee = r.fee, note = r.note } else mine()[rid] = nil end
  end
  table.sort(out, function(a, b) return a.at > b.at end)
  return out
end

-- others' open requests for recipes this character knows: { { from, whisper, rid, fee, note, at } } newest first
function CR.RequestsForMe()
  local out = {}
  for key, r in pairs(theirs()) do
    if not open(r) then theirs()[key] = nil
    elseif R.Known(r.rid) then out[#out + 1] = r end
  end
  table.sort(out, function(a, b) return a.at > b.at end)
  return out
end

-- once, when the soonest open request runs out (a request ending fires no event)
local wakeAt
local function wakeForRequests()
  local soonest
  for _, r in pairs(theirs()) do
    local ends = r.at + REQUEST_LIFE
    if ends > time() and (not soonest or ends < soonest) then soonest = ends end
  end
  if not soonest or soonest == wakeAt or not C_Timer then return end
  wakeAt = soonest
  C_Timer.After(soonest - time() + 1, function()
    if wakeAt ~= soonest then return end
    wakeAt = nil
    ns.Fire("CRAFTERS_CHANGED")
    ns.Notify.Changed()
    wakeForRequests()
  end)
end

---------------------------------------------------------------------------------------------------------------------
-- Messages: C1|Q|rid  C1|W  C1|R|rid|fee|note  C1|X|rid  (asked of all) · C1|A|rid|fee|cd|profs|note  C1|I|fee|profs|note
-- (answers, whispered)
---------------------------------------------------------------------------------------------------------------------
local function fields(text)
  local out = {}
  for f in (text .. "|"):gmatch("([^|]*)|") do out[#out + 1] = f end
  return out
end

local function receive(prefix, text, channel, sender)
  if prefix ~= PREFIX or not str(text) or not str(sender) then return end
  if text:sub(1, 3) ~= "C1|" then return end
  local name = Ambiguate and Ambiguate(sender, "none") or sender
  if not str(name) or name == U.PlayerName() then return end
  if CR.Network() == "off" then return end
  local f = fields(text)
  local kind = f[2]
  if kind == "Q" then
    local rid = tonumber(f[3])
    if rid and CR.Listed() and R.Known(rid) then answer(rid, sender) end
  elseif kind == "W" then
    if CR.Listed() then
      whisper(("C1|I|%d|%s|%s"):format(CR.MyFee() or 0, profText(), CR.MyNote() or ""), sender)
    end
  elseif kind == "A" then
    local rid = tonumber(f[3])
    if not rid then return end
    local c = heard(name, sender, tonumber(f[4]), f[6], f[7])
    c.recipes[rid] = true
    local left = tonumber(f[5])
    c.cd[rid] = left and (time() + left) or nil
    ns.Fire("CRAFTERS_CHANGED")
  elseif kind == "I" then
    heard(name, sender, tonumber(f[3]), f[4], f[5])
    ns.Fire("CRAFTERS_CHANGED")
  elseif kind == "R" then
    local rid = tonumber(f[3])
    if not (rid and R.Get(rid)) then return end
    theirs()[name .. "#" .. rid] = { from = name, whisper = sender, rid = rid, fee = tonumber(f[4]), note = clean(f[5]),
      at = time() }
    if CR.Listed() and R.Known(rid) then answer(rid, sender) end
    wakeForRequests()
    ns.Fire("CRAFTERS_CHANGED")
    ns.Notify.Changed()
  elseif kind == "X" then
    local rid = tonumber(f[3])
    if rid then theirs()[name .. "#" .. rid] = nil end
    ns.Fire("CRAFTERS_CHANGED")
    ns.Notify.Changed()
  end
end
CR.Receive = receive   -- (tests)

-- open a whisper to a crafter (the chat box, with /w and their name)
function CR.Whisper(target)
  if not target then return end
  local send = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
  if send then send(target) end
end

ns.Listen("LOADED", function()
  -- forget crafters not heard from in a month, and requests that ran out
  for name, c in pairs(crafters()) do
    if not c.seen or time() - c.seen > KEEP_CRAFTERS then crafters()[name] = nil end
  end
  CR.RequestsForMe()
  CR.MyRequests()
  wakeForRequests()

  ns.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender) receive(prefix, text, channel, sender) end)
  -- out of the channel older versions joined, once the game has joined its own
  ns.On("PLAYER_ENTERING_WORLD", function(_, initial)
    if initial and C_Timer then C_Timer.After(8, leaveOldChannel) end
  end)

  ns.On("TRADE_SHOW", function()
    trade = { partner = unitName("NPC"), gave = {}, got = {}, money = 0 }
    snapshot()
  end)
  for _, ev in ipairs({ "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED",
    "TRADE_ACCEPT_UPDATE" }) do
    ns.On(ev, snapshot)
  end
  ns.On("UI_INFO_MESSAGE", function(_, _, message)
    if ERR_TRADE_COMPLETE and str(message) and message == ERR_TRADE_COMPLETE then completed(); trade = nil; ns.Fire("TRADE_CHANGED") end
  end)
  ns.On("TRADE_CLOSED", function() trade = nil; ns.Fire("TRADE_CHANGED") end)
end)
