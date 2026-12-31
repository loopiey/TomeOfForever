-- What every character of the account carries: bags, bank and mailbox, saved when you last saw them (bags when they
-- change, the bank while it is open, the mailbox while it is open) and what each wears. Have = bags + bank + mail of
-- this character (the client counts what it wears with the bags); alts add theirs, worn gear included.
-- Read from events only; nothing runs in the background.
local _, ns = ...

local U = ns.Util
local INV = {}
ns.Inventory = INV

INV.PLACES = { "bags", "bank", "mail" }
INV.HELD = { "bags", "bank", "mail", "worn" }   -- PLACES and the gear worn: counted as owned, never offered for sale
INV.LABEL = { bags = "Bags", bank = "Bank", mail = "Mail" }

local me                      -- this character's record
local bankOpen, mailOpen = false, false

local function key(name, realm) return (realm or "?") .. "-" .. (name or "?") end

local function store()
  ns.db.inventory = ns.db.inventory or {}
  return ns.db.inventory
end

---------------------------------------------------------------------------------------------------------------------
-- Reading containers and the mailbox
---------------------------------------------------------------------------------------------------------------------
local function numSlots(bag)
  local CC = C_Container
  local f = (CC and CC.GetContainerNumSlots) or GetContainerNumSlots
  local n = f and f(bag)
  return (type(n) == "number" and U.Readable(n)) and n or 0
end

local function slotItem(bag, slot)
  local CC = C_Container
  if CC and CC.GetContainerItemInfo then
    local info = CC.GetContainerItemInfo(bag, slot)
    if info then return info.itemID, info.stackCount end
    return nil
  end
  if GetContainerItemInfo then
    local _, count, _, _, _, _, _, _, _, id = GetContainerItemInfo(bag, slot)
    return id, count
  end
end

-- The keyring is no place to look for things: keys there aren't "in the bank". It is container -2 on the classic
-- clients, a container for keys (bag family 256), or a special (negative) container holding nothing but keys.
local KEY_FAMILY = 256
local KEY_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Key or 13
local KEYRING = (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or KEYRING_CONTAINER or -2

local function keyFamily(bag)
  local CC = C_Container
  local f = (CC and CC.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not f then return false end
  local _, family = f(bag)
  return type(family) == "number" and U.Readable(family) and math.floor(family / KEY_FAMILY) % 2 == 1
end

local function isKey(id)
  local _, _, _, _, _, classID = U.GetItemInfoInstant(id)
  return classID == KEY_CLASS
end

-- also returns how many slots there were: 0 means the client hasn't loaded these containers (yet)
local function readBags(bags)
  local out, slots = {}, 0
  for _, bag in ipairs(bags) do
    if bag ~= KEYRING and bag ~= -2 and not keyFamily(bag) then
      local n = numSlots(bag)
      local got, items, keys = {}, 0, 0
      for slot = 1, n do
        local id, count = slotItem(bag, slot)
        if type(id) == "number" and type(count) == "number" and U.Readable(id) and U.Readable(count) then
          got[id] = (got[id] or 0) + count
          items = items + 1
          if isKey(id) then keys = keys + 1 end
        end
      end
      local keyring = bag < -1 and items > 0 and keys == items
      if not keyring then
        slots = slots + n
        for id, c in pairs(got) do out[id] = (out[id] or 0) + c end
      end
    end
  end
  return out, slots
end

-- what the keyring holds now (it is always readable, like the bags)
local function readKeyring()
  local out = {}
  for slot = 1, numSlots(KEYRING) do
    local id, count = slotItem(KEYRING, slot)
    if type(id) == "number" and type(count) == "number" and U.Readable(id) and U.Readable(count) then
      out[id] = (out[id] or 0) + count
    end
  end
  return out
end

-- Container numbers come from the client (Enum.BagIndex) where it has them. Forever has a reagent bag at 5, so the
-- bank's bags start after it; counting bank bags from NUM_BAG_SLOTS + 1 read the reagent bag as a bank bag.
local BI = Enum and Enum.BagIndex

-- each container once (the client's bank-bag and bank-tab numbers can be the same containers)
local function addIf(list, id)
  if type(id) ~= "number" then return end
  for _, x in ipairs(list) do if x == id then return end end
  list[#list + 1] = id
end

local function bagIDs()
  local list = {}
  if BI and BI.Backpack then
    addIf(list, BI.Backpack)
    for i = 1, 4 do addIf(list, BI["Bag_" .. i]) end
    addIf(list, BI.ReagentBag)
  else
    for b = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do list[#list + 1] = b end
  end
  return list
end

local function bankIDs()
  local list = {}
  if BI and BI.Bank then
    addIf(list, BI.Bank)
    for i = 1, 7 do addIf(list, BI["BankBag_" .. i]) end
    for i = 1, 6 do addIf(list, BI["CharacterBankTab_" .. i]) end
    addIf(list, BI.Reagentbank)
  else
    list[1] = BANK_CONTAINER or -1
    local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do list[#list + 1] = b end
  end
  return list
end
INV.BagIDs, INV.BankIDs = bagIDs, bankIDs

-- Bank copies saved before 0.7.0 may hold the reagent bag too: this character's is dropped (the next bank visit
-- saves it again); other characters' totals were right, only split wrongly between bags and bank.
-- Format 2 copies may hold the keyring's keys: what the keyring holds now comes off them once (format 3).
local BANK_FORMAT = 3

local function readMail()
  local out, soonest, money = {}, nil, 0
  local n = GetInboxNumItems and GetInboxNumItems() or 0
  if type(n) ~= "number" or not U.Readable(n) then return out, nil, 0 end
  for i = 1, n do
    local _, _, _, _, gold, _, daysLeft = GetInboxHeaderInfo(i)
    if type(gold) == "number" and U.Readable(gold) and gold > 0 then money = money + gold end
    local any = false
    for a = 1, (ATTACHMENTS_MAX_RECEIVE or 12) do
      local _, id, _, count = GetInboxItem(i, a)
      if type(id) == "number" and type(count) == "number" and U.Readable(id) and U.Readable(count) then
        out[id] = (out[id] or 0) + count
        any = true
      end
    end
    if any and type(daysLeft) == "number" and U.Readable(daysLeft) then
      local at = time() + daysLeft * 86400
      if not soonest or at < soonest then soonest = at end
    end
  end
  return out, soonest, money
end

---------------------------------------------------------------------------------------------------------------------
-- Saving
---------------------------------------------------------------------------------------------------------------------
local function fire() ns.Fire("INVENTORY_CHANGED") end

local function saveBags()
  if not me then return end
  me.bags, me.bagsTime = readBags(bagIDs()), time()
end

local function saveWorn()
  if not me then return end
  local worn = {}
  for slot = 1, 19 do
    local id = GetInventoryItemID("player", slot)
    if type(id) == "number" and U.Readable(id) then worn[id] = (worn[id] or 0) + 1 end
  end
  me.worn = worn
end

-- A bank whose slots read 0 isn't loaded yet (the bank frame opens before its contents arrive): keep the last copy
-- rather than save it as empty. Its contents arriving fire the bag events that save it again.
local function saveBank()
  if not me or not bankOpen then return end
  local items, slots = readBags(bankIDs())
  if slots == 0 then return end
  me.bank, me.bankTime = items, time()
  me.bankFormat = BANK_FORMAT
  fire()
end

-- Only while the mailbox is open: once it closes the client may no longer list the mail.
local function saveMail()
  if not me or not mailOpen then return end
  me.mail, me.mailExpires, me.mailMoney = readMail()
  me.mailTime = time()
  if ns.Mailbox then ns.Mailbox.Arrived(me) end   -- what was sent here is in the box now (or still on its way)
  fire()
end

-- Who this character is: its full name (on WoW Forever, first name and surname: several characters share a first
-- name). Run at load and again at login, in case the surname wasn't there yet at load.
local madeThisSession      -- a key this session created, dropped if a better name turns up before it holds anything
local function identify()
  local name, first = U.PlayerName()
  local realm = GetRealmName and GetRealmName()
  if not name or not U.Readable(realm) then return end
  local all = store()
  local k = key(name, realm)
  if INV.me == k then return end
  if madeThisSession and INV.me and not (me.bags or me.bank or me.mail) then all[INV.me] = nil end
  -- before 0.8.0 every Forever character with this first name shared one record: mixed up, it can't be split
  local old = key(first, realm)
  if name ~= first and all[old] and all[old].name == first then all[old] = nil end
  if not all[k] then all[k], madeThisSession = {}, true end
  me = all[k]
  me.name, me.realm = name, realm
  local _, class = UnitClass("player")
  me.class = U.Readable(class) and class or me.class
  local faction = UnitFactionGroup("player")
  me.faction = U.Readable(faction) and faction or me.faction
  INV.me = k
  if me.bank and (me.bankFormat or 0) < 2 then
    me.bank, me.bankTime = nil, nil
  end
end

ns.Listen("LOADED", function()
  identify()
  ns.On("PLAYER_LOGIN", identify)
  -- format 2: take the keyring's keys out once the containers are loaded
  local function dropKeyring()
    if not (me and me.bank and me.bankFormat == 2) then return end
    for id, n in pairs(readKeyring()) do
      local left = (me.bank[id] or 0) - n
      me.bank[id] = left > 0 and left or nil
    end
    me.bankFormat = BANK_FORMAT
  end
  ns.On("PLAYER_ENTERING_WORLD", dropKeyring)

  ns.On("PLAYER_ENTERING_WORLD", saveBags)
  ns.On("PLAYER_ENTERING_WORLD", saveWorn)
  ns.On("PLAYER_EQUIPMENT_CHANGED", saveWorn)
  ns.On("BAG_UPDATE_DELAYED", function()
    saveBags()
    if bankOpen then saveBank() end
  end)
  ns.On("BANKFRAME_OPENED", function() bankOpen = true; saveBank() end)
  ns.On("BANKFRAME_CLOSED", function() bankOpen = false end)
  ns.On("PLAYERBANKSLOTS_CHANGED", saveBank)
  ns.On("MAIL_SHOW", function() mailOpen = true end)
  ns.On("MAIL_INBOX_UPDATE", function() mailOpen = true; saveMail() end)
  ns.On("MAIL_CLOSED", function() mailOpen = false end)
end)

---------------------------------------------------------------------------------------------------------------------
-- Reading it back
---------------------------------------------------------------------------------------------------------------------
-- characters with something saved, this one first, then by name: { key, name, realm, class, record }
function INV.Characters()
  local list = {}
  for k, rec in pairs(ns.db and ns.db.inventory or {}) do
    list[#list + 1] = { key = k, name = rec.name or k, realm = rec.realm, class = rec.class, record = rec }
  end
  table.sort(list, function(a, b)
    if (a.key == INV.me) ~= (b.key == INV.me) then return a.key == INV.me end
    return a.name < b.name
  end)
  return list
end

function INV.Get(k) return ns.db and ns.db.inventory and ns.db.inventory[k or INV.me] end

-- bank and mail of this character from the last visit (bags are always live)
function INV.Bank(itemID) return me and me.bank and me.bank[itemID] or 0 end
function INV.Mail(itemID) return me and me.mail and me.mail[itemID] or 0 end
function INV.BankSeen() return me and me.bankTime end
function INV.MailSeen() return me and me.mailTime end

-- other characters holding itemID: { { name, realm, count, class } }, most first
function INV.Alts(itemID)
  local out = {}
  for k, rec in pairs(ns.db and ns.db.inventory or {}) do
    if k ~= INV.me then
      local n = 0
      for _, place in ipairs(INV.HELD) do n = n + (rec[place] and rec[place][itemID] or 0) end
      if n > 0 then out[#out + 1] = { name = rec.name or k, realm = rec.realm, count = n, class = rec.class } end
    end
  end
  table.sort(out, function(a, b) return a.count > b.count end)
  return out
end

-- "today", "yesterday", "3 days ago", "2 h ago"
function INV.Ago(t)
  if not t then return nil end
  local s = math.max(0, time() - t)
  if s < 3600 then return "just now" end
  if s < 86400 then return ("%d h ago"):format(math.floor(s / 3600)) end
  local d = math.floor(s / 86400)
  return d == 1 and "yesterday" or ("%d days ago"):format(d)
end

-- Tooltip lines for an item: where you have it, when each place was seen, and alts. add(text, r, g, b)
function INV.AddTooltipLines(itemID, add)
  local bags = ns.Recipes.BagCount(itemID)
  local bank, mail = ns.Recipes.BankCount(itemID), INV.Mail(itemID)
  if bags + bank + mail > 0 then
    local parts = {}
    if bags > 0 then parts[#parts + 1] = "Bags " .. bags end
    if bank > 0 then parts[#parts + 1] = "Bank " .. bank .. (INV.BankSeen() and (" (seen " .. INV.Ago(INV.BankSeen()) .. ")") or "") end
    if mail > 0 then parts[#parts + 1] = "Mail " .. mail end
    add(table.concat(parts, "  ·  "), 0.8, 0.82, 0.86)
  end
  local alts = INV.Alts(itemID)
  for i = 1, math.min(#alts, 4) do
    add(("%s: %d"):format(alts[i].name, alts[i].count), 0.6, 0.64, 0.7)
  end
  if #alts > 4 then add(("+%d more characters"):format(#alts - 4), 0.6, 0.64, 0.7) end
end
