-- Small helpers: secret-value guards, chat box access across client API spellings, items, text.
local _, ns = ...

local U = {}
ns.Util = U

---------------------------------------------------------------------------------------------------------------------
-- Secret values (Midnight-era client). Never compare or do math on one: ask first.
---------------------------------------------------------------------------------------------------------------------
local issecretvalue, canaccessvalue = issecretvalue, canaccessvalue

-- true when v may be read, compared and concatenated by addon code
function U.Readable(v)
  if v == nil then return true end
  if canaccessvalue then return canaccessvalue(v) and true or false end
  if issecretvalue then return not issecretvalue(v) end
  return true
end

-- v when it is plain, else nil
function U.Plain(v)
  if U.Readable(v) then return v end
  return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Chat box. Newer clients moved ChatFrame_* / ChatEdit_* into ChatFrameUtil; take whichever exists.
---------------------------------------------------------------------------------------------------------------------
local function pick(utilName, globalName)
  local util = ChatFrameUtil
  if util and util[utilName] then return util[utilName] end
  return _G[globalName]
end

-- The chat box that is open right now, or nil.
function U.ActiveChatBox()
  local f = pick("GetActiveWindow", "ChatEdit_GetActiveWindow")
  return f and f() or nil
end

-- Put text (with links) at the cursor of the open chat box. Returns true when a box took it.
function U.InsertIntoChat(text)
  local f = pick("InsertLink", "ChatEdit_InsertLink")
  if f then return f(text) and true or false end
  return false
end

-- Open the chat box with text in it. A leading slash command (/w name, /g, /p, /s) picks the channel the same
-- way typing it would; Blizzard parses it when the box shows the text.
function U.OpenChat(text)
  local f = pick("OpenChat", "ChatFrame_OpenChat")
  if f then f(text) end
end

-- The last player who whispered you (Blizzard's own record, then ours).
local lastWhisperFrom
function U.LastTellTarget()
  local f = pick("GetLastTellTarget", "ChatEdit_GetLastTellTarget")
  local name = f and f()
  if name and U.Readable(name) and name ~= "" then return name end
  return lastWhisperFrom
end

ns.On("CHAT_MSG_WHISPER", function(_, _, sender)
  if sender and U.Readable(sender) and sender ~= "" then lastWhisperFrom = sender end
end)

-- How many bytes a chat line may hold.
-- What a chat line may hold: (visible bytes, raw bytes). Older chat boxes count a link's hidden code, about 60
-- bytes a link, against 255 raw bytes. Newer ones only count the text you see ("[Bruiseweed]") against a visible
-- limit and let the hidden codes run longer. The chat box says which kind it is.
local RAW_CAP = 1000
local function boxNumber(box, method)
  local fn = box and box[method]
  if type(fn) ~= "function" then return nil end
  local ok, n = pcall(fn, box)
  if ok and type(n) == "number" and n > 0 then return n end
end

function U.ChatLimits()
  local box = ChatFrame1EditBox
  local visible = boxNumber(box, "GetVisibleTextByteLimit")
  if visible then
    return math.min(visible, 255), math.min(boxNumber(box, "GetMaxBytes") or RAW_CAP, RAW_CAP)
  end
  local n = math.min(boxNumber(box, "GetMaxBytes") or 255, boxNumber(box, "GetMaxLetters") or 255, 255)
  return n, n
end

-- the text a chat line shows: link and color codes taken out
function U.VisibleLen(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
  return #s
end

---------------------------------------------------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------------------------------------------------
local C_Item = C_Item
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetItemIconByID = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
local GetItemQualityByID = C_Item and C_Item.GetItemQualityByID

U.GetItemInfo = GetItemInfo
U.GetItemInfoInstant = GetItemInfoInstant

function U.ItemIcon(id)
  return (GetItemIconByID and GetItemIconByID(id)) or 134400   -- question mark
end

-- quality or nil when the client has not loaded the item yet
function U.ItemQuality(id)
  local q = GetItemQualityByID and GetItemQualityByID(id)
  if q == nil then
    local _, _, quality = GetItemInfo(id)
    q = quality
  end
  return q
end

-- the game's build number (71309 of "1.60.1.71309")
function U.GameBuild()
  local _, build = GetBuildInfo()
  return tonumber(tostring(build or ""):match("(%d+)$") or "")
end

function U.ItemLink(id)
  local _, link = GetItemInfo(id)
  return link
end

-- Items the client can't load: no record of the ID, or the server said no. Asking again would never end.
local unloadable = {}
function U.CanLoadItem(id)
  if unloadable[id] then return false end
  if C_Item and C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(id) then
    unloadable[id] = true
    return false
  end
  return true
end

-- Run fn once the client knows the item (name, quality, link). Runs at once when it already does.
-- Never runs for an item that can't load (U.CanLoadItem): callers keep what they have.
local waiting = {}
function U.WhenItemLoaded(id, fn)
  if GetItemInfo(id) then fn(id) return end
  if not U.CanLoadItem(id) then return end
  local list = waiting[id]
  if list then list[#list + 1] = fn return end
  waiting[id] = { fn }
  if Item and Item.CreateFromItemID then
    local item = Item:CreateFromItemID(id)
    if item:IsItemEmpty() then waiting[id] = nil; unloadable[id] = true return end
    item:ContinueOnItemLoad(function()
      local cbs = waiting[id]
      waiting[id] = nil
      for i = 1, #(cbs or {}) do
        local ok, err = pcall(cbs[i], id)
        if not ok then ns.Error(err, "item " .. id) end
      end
    end)
  elseif C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
  end
end

ns.On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
  local cbs = id and waiting[id]
  if not cbs then return end
  waiting[id] = nil
  -- a failed load still answers (callers keep a plain name); marked, so nobody asks for it again
  if ok == false then unloadable[id] = true end
  for i = 1, #cbs do
    local okCb, err = pcall(cbs[i], id)
    if not okCb then ns.Error(err, "item " .. id) end
  end
end)

local QUALITY_HEX = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "00ccff" }
function U.QualityHex(q)
  if q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex then
    return (ITEM_QUALITY_COLORS[q].hex:gsub("^|c%x%x", ""))
  end
  return QUALITY_HEX[q or 1] or "ffffff"
end

---------------------------------------------------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------------------------------------------------
function U.Color(hex, text) return "|cff" .. hex .. text .. "|r" end

-- This character's name as other players see it, and its first name. On WoW Forever every character has a first name
-- and a surname ("Loopie Heals"; UnitName returns the two apart) and several can share the first name. Elsewhere the
-- second value is a realm, which is nil for yourself.
function U.PlayerName()
  local first, second = UnitName("player")
  if type(first) ~= "string" or first == "" or not U.Readable(first) then return nil end
  if type(second) == "string" and second ~= "" and U.Readable(second) then return first .. " " .. second, first end
  return first, first
end

-- a class's color as hex ("MAGE" -> "3fc7eb"), nil when unknown
function U.ClassHex(class)
  if type(class) ~= "string" then return nil end
  local c = (C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(class))
    or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
  if not (c and c.r) then return nil end
  return ("%02x%02x%02x"):format(math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
end

function U.Coords(x, y)
  if type(x) ~= "number" or type(y) ~= "number" or x < 0 or y < 0 then return nil end
  return ("%.1f, %.1f"):format(x, y)
end

-- "Alpha, Beta, Gamma +2 more", the longest version that fits in budget bytes (with prefix and suffix)
function U.FitList(prefix, names, suffix, budget, sep)
  sep = sep or ", "
  for k = #names, 1, -1 do
    local list = table.concat(names, sep, 1, k)
    if k < #names then list = list .. (" +%d more"):format(#names - k) end
    local s = prefix .. list .. suffix
    if #s <= budget then return s end
  end
  return nil
end
