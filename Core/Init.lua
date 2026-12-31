-- Tome of Forever: namespace, saved variables, events and the slash command.
-- Names: ns.NAME is what players read (window title, addon list), ns.SHORT is how the addon mentions itself
-- (chat, menus, tooltips), ns.KEY names things in code (folder, globals, frames, saved variables).
local ADDON_NAME, ns = ...

ns.NAME = "Tome of Forever"
ns.SHORT = "TOF"
ns.KEY = "TomeOfForever"
ns.ADDON = ADDON_NAME
ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON_NAME, "Version") or "dev"
ns.PATH = "Interface\\AddOns\\" .. ADDON_NAME .. "\\"

-- each part's icon: the tabs, the start page's cards, the pages' headers
local function icon(name) return "Interface\\Icons\\" .. name end
ns.ICONS = {
  welcome = ns.PATH .. "Media\\Icon",
  search = icon("INV_Misc_Spyglass_02"),
  planner = icon("INV_Misc_Note_01"),
  bank = icon("INV_Misc_Bag_08"),
  chars = icon("INV_Misc_Head_Human_01"),
  bell = icon("INV_Misc_Bell_01"),
  prices = icon("INV_Misc_Coin_01"),
  crafters = icon("Trade_BlackSmithing"),
  map = icon("INV_Misc_Map_01"),
  dungeon = icon("Spell_Arcane_PortalIronForge"),
  links = icon("INV_Scroll_03"),
  bug = icon("Spell_Nature_InsectSwarm"),
  soon = icon("INV_Misc_QuestionMark"),
  writs = icon("INV_Scroll_05"),
  vendor = "Interface\\GossipFrame\\VendorGossipIcon",   -- the game's own vendor icon
  settings = icon("Trade_Engineering"),
}

local DEFAULTS = {
  openModifier = "SHIFT",   -- modifier + click on an item link in chat opens it here: SHIFT, ALT, CTRL or NONE
  answerMenu = true,        -- "Answer with TOF" in the chat name right-click menu
  window = nil,             -- { point, x, y, w, h }
}
local CHAR_DEFAULTS = {
  lastQuery = "",
  lastFilter = "all",
}

local function fill(dst, src)
  for k, v in pairs(src) do
    if dst[k] == nil then
      if type(v) == "table" then dst[k] = CopyTable(v) else dst[k] = v end
    end
  end
  return dst
end

---------------------------------------------------------------------------------------------------------------------
-- Events: one frame, many listeners. Listeners get (event, ...).
---------------------------------------------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local listeners = {}

-- Errors are kept (ns.db.errors, newest first, the same message counted once) because the game may not show Lua
-- errors: /db errors lists them, and chat says so once a session.
local MAX_ERRORS = 20
local toldError = false
function ns.Error(err, where)
  local msg = tostring(err):sub(1, 500)
  local db = ns.db
  if type(db) == "table" then
    db.errors = db.errors or {}
    local list, now, found = db.errors, time(), nil
    for i, e in ipairs(list) do if e.msg == msg then found = table.remove(list, i) break end end
    if found then
      found.n, found.last = found.n + 1, now
      table.insert(list, 1, found)
    else
      local _, build = GetBuildInfo()
      table.insert(list, 1, { msg = msg, where = where and tostring(where) or nil, n = 1, first = now, last = now,
        version = ns.VERSION, build = build })
      while #list > MAX_ERRORS do table.remove(list) end
    end
    if not toldError and ns.Print then
      toldError = true
      ns.Print("an error happened: /db errors shows it.")
    end
  end
  geterrorhandler()(err)
end

function ns.On(event, fn)
  local list = listeners[event]
  if not list then
    list = {}
    listeners[event] = list
    eventFrame:RegisterEvent(event)
  end
  list[#list + 1] = fn
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local list = listeners[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], event, ...)
    if not ok then ns.Error(err, event) end
  end
end)

-- Internal messages between modules (no game events).
local callbacks = {}
function ns.Listen(name, fn)
  callbacks[name] = callbacks[name] or {}
  table.insert(callbacks[name], fn)
end
function ns.Fire(name, ...)
  local list = callbacks[name]
  if not list then return end
  for i = 1, #list do   -- one listener failing doesn't stop the others
    local ok, err = pcall(list[i], ...)
    if not ok then ns.Error(err, name) end
  end
end

function ns.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffe0b44c" .. ns.SHORT .. "|r: " .. tostring(msg))
end

---------------------------------------------------------------------------------------------------------------------
-- Load
---------------------------------------------------------------------------------------------------------------------
ns.On("ADDON_LOADED", function(_, name)
  if name ~= ADDON_NAME then return end
  TomeOfForeverDB = fill(TomeOfForeverDB or {}, DEFAULTS)
  TomeOfForeverCharDB = fill(TomeOfForeverCharDB or {}, CHAR_DEFAULTS)
  ns.db = TomeOfForeverDB
  ns.char = TomeOfForeverCharDB

  local ok, why = ns.Data.Init()
  if not ok then
    ns.disabled = why
    ns.Print("|cffff6060disabled|r: " .. tostring(why))
  end
  ns.Fire("LOADED")
end)

---------------------------------------------------------------------------------------------------------------------
-- Slash command: /db [text]
---------------------------------------------------------------------------------------------------------------------
local MODIFIERS = { shift = "SHIFT", alt = "ALT", ctrl = "CTRL", none = "NONE", off = "NONE" }

local function help()
  ns.Print("/db  opens the window.  /db <text>  searches for it.")
  ns.Print("/db mod shift|alt|ctrl|none  which key + click on a chat item link opens it here (now: "
    .. ns.db.openModifier:lower() .. ").")
  ns.Print("/db plan  opens the Planner: everything you plan as one shopping list (add items with Add to Planner).")
  ns.Print("/db plan show|hide  the Planner tracker on your screen.  /db plan clear  empties the Planner.")
  ns.Print("/db inv  your bags, bank and mail, on every character.")
  ns.Print("/db chars  the Characters tab: gold, professions, raid lockouts, attunements and reputations of every character.")
  ns.Print("/db notifs  the Notifications tab: reagents running low, cooldowns ready, price alerts. /db bell reset: the bell back beside the minimap.")
  ns.Print("/db crafters  the Crafters tab: list yourself as a crafter, ask who crafts, requests, the fees you paid.")
  ns.Print("/db prices  the Prices tab: every item's AH price against its average, and how much is recorded.")
  ns.Print("/db soon  Coming soon: items in the game files nobody has seen in the game yet, and your finds to share.")
  ns.Print("/db writs  the Writs tab: Craftsman's Writs you haven't done, and what fills each Waylaid Crate.")
  ns.Print("/db settings  the Settings tab (keys: Options, Keybindings, AddOns, Tome of Forever).")
  ns.Print("/db map clear  take TOF's pins off the world map (\"Show on map\" on a page puts them there).")
  ns.Print("/db minimap on|off  the minimap button (now: " .. ((ns.db.minimap and ns.db.minimap.hide) and "off" or "on") .. ").")
  ns.Print("/db answer on|off  the \"Answer with " .. ns.SHORT .. "\" entry when you right-click a name in chat (now: "
    .. (ns.db.answerMenu and "on" or "off") .. ").")
  ns.Print("/db errors  the errors TOF ran into (for a bug report).  /db errors clear  forgets them.")
end

local function showErrors(rest)
  if (rest or ""):lower() == "clear" then
    ns.db.errors = nil
    ns.Print("errors cleared.")
    return
  end
  local list = ns.db.errors or {}
  if #list == 0 then ns.Print("no errors.") return end
  for i, e in ipairs(list) do
    ns.Print(("%d. %s x%d, %s, TOF %s, build %s"):format(i, date("%d %b %H:%M", e.last), e.n, e.where or "?",
      tostring(e.version), tostring(e.build)))
    DEFAULT_CHAT_FRAME:AddMessage("   " .. e.msg)
  end
end

-- /db with a link opens that page: shift-click an item (or quest, NPC...) into the box after /db
local LINK_KINDS = { item = "item", quest = "quest", unit = "npc" }

local function openLink(msg)
  if not ns.Util.Readable(msg) then return false end
  local kind, id = msg:match("|H(%a+):(%d+)")
  kind = kind and LINK_KINDS[kind]
  id = tonumber(id)
  if not kind or not id then return false end
  ns.UI.Open(kind, id)
  return true
end

local function slash(msg)
  msg = strtrim(msg or "")
  if openLink(msg) then return end
  msg = msg:gsub("^%[(.+)%]$", "%1")   -- a name typed with its brackets
  local cmd, rest = msg:match("^(%S+)%s*(.-)$")
  cmd = cmd and cmd:lower()
  if cmd == "help" or cmd == "?" then
    help()
  elseif cmd == "mod" then
    local m = MODIFIERS[(rest or ""):lower()]
    if m then
      ns.db.openModifier = m
      ns.Print("open from chat: " .. (m == "NONE" and "off" or (m:lower() .. "-click")))
    else
      help()
    end
  elseif cmd == "plan" or cmd == "planner" or cmd == "goals" then
    -- /db goals is the old name, still understood
    local v = (rest or ""):lower()
    if v == "show" or v == "hide" then
      ns.SetTrackerShown(v == "show")
      ns.Print("Planner tracker: " .. (v == "show" and "shown" or "hidden"))
    elseif v == "clear" then
      local n = ns.Goals.Clear()
      ns.Print(n == 1 and "removed 1 item from the Planner." or ("removed %d items from the Planner."):format(n))
    elseif v == "" then
      ns.UI.ShowPlanner()
    else
      help()
    end
  elseif cmd == "inventory" or cmd == "inv" then
    ns.UI.ShowBank()
  elseif cmd == "chars" or cmd == "characters" or cmd == "alts" then
    ns.UI.ShowCharacters()
  elseif cmd == "crafters" or cmd == "crafter" then
    ns.UI.ShowTab("crafters")
  elseif cmd == "notifs" or cmd == "notifications" or cmd == "bell" then
    if (rest or ""):lower() == "reset" then   -- the bell back beside the minimap
      ns.Bell.Reset()
      ns.Print("bell: back beside the minimap.")
    else
      ns.UI.ShowNotifications()
    end
  elseif cmd == "settings" or cmd == "options" or cmd == "config" then
    ns.UI.ShowSettings()
  elseif (cmd == "soon" or cmd == "finds") and (rest or "") == "" then
    ns.UI.ShowSoon()
  elseif (cmd == "writs" or cmd == "crates") and (rest or "") == "" then
    if cmd == "crates" then ns.db.writsView = "crates" end
    ns.UI.ShowTab("writs")
  elseif cmd == "prices" then
    ns.UI.ShowPrices()
    local st = ns.Prices.Status()
    ns.Print(("AH prices: %d items recorded, %d seen today, about %.1f MB saved%s."):format(st.items, st.today,
      st.bytes / 1048576, st.hooked and "" or " (Auctionator not found)"))
  elseif cmd == "map" then
    local v = (rest or ""):lower()
    if v == "clear" or v == "off" or v == "hide" then
      ns.Map.Clear()
      ns.Print("map pins cleared.")
    else
      ns.Print("open a page and press \"Show on map\"; /db map clear takes the pins off.")
    end
  elseif cmd == "bank" or cmd == "mail" or cmd == "bags" then
    ns.UI.ShowBank()
  elseif cmd == "minimap" then
    local v = (rest or ""):lower()
    if v == "on" or v == "off" then
      ns.MinimapButton.SetShown(v == "on")
    end
    ns.Print("minimap button: " .. ((ns.db.minimap and ns.db.minimap.hide) and "off" or "on")
      .. " (" .. ns.MinimapButton.Status() .. ")")
  elseif cmd == "errors" or cmd == "error" then
    showErrors(rest)
  elseif cmd == "answer" then
    local v = (rest or ""):lower()
    if v == "on" or v == "off" then
      ns.db.answerMenu = (v == "on")
      ns.Print("\"Answer with " .. ns.SHORT .. "\" menu entry: " .. v)
    else
      help()
    end
  elseif msg == "" then
    ns.UI.Toggle()
  else
    ns.UI.Search(msg)
  end
end

local key = ns.KEY:upper()
_G["SLASH_" .. key .. "1"] = "/db"
_G["SLASH_" .. key .. "2"] = "/" .. ns.SHORT:lower()
SlashCmdList[key] = slash
