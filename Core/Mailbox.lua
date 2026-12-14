-- The mailbox, both ways:
--   What you bought at the auction house: noted when you buy (the game's PlaceAuctionBid, hooked after it ran), kept
--   once the game says you won it; an "Auction won" mail's invoice is read too, for bids won later. What you bought
--   waits in your mailbox, so it counts as mail at once.
--   Mail you send to your own characters: its items count as that character's mail at once, so the Planner and
--   Inventory have them without logging in on it. Its next look at its mailbox replaces this with what is there.
-- Kept in ns.db.purchases = { { id, n, paid (copper, whole stack), seller, at, market, who }, ... } oldest first, and
-- on a character's record: incoming = { { id, n, from, at } or { money, from, at } } until it opens its mailbox.
local _, ns = ...
local U = ns.Util

local MB = {}
ns.Mailbox = MB

local KEEP = 5000          -- purchases kept, newest
local MAIL_DAYS = 30       -- an auction house mail lasts 30 days: when it came follows from its days left
local SAME = 1800          -- seconds: a mail read again (or a purchase seen twice) lands within this of the first
local TRANSIT = 3600       -- seconds: mail with items may take up to an hour to arrive

local function readable(...)
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if v == nil or not U.Readable(v) then return false end
  end
  return true
end

local function inv() return ns.Inventory end

---------------------------------------------------------------------------------------------------------------------
-- Purchases
---------------------------------------------------------------------------------------------------------------------
local function purchases()
  ns.db.purchases = ns.db.purchases or {}
  return ns.db.purchases
end

local function marketOf(sender)
  if type(sender) ~= "string" then return nil end
  if sender:find("Alliance") then return "Alliance" end
  if sender:find("Horde") then return "Horde" end
  return "Neutral"
end

-- how many kept purchases look like this one (same item, count, price, seller, within SAME): several identical
-- stacks bought together are several purchases, so a match is counted, not just found
local function sameKey(o, e)
  return o.id == e.id and o.n == e.n and o.paid == e.paid and math.abs(o.at - e.at) <= SAME
    and (o.seller == nil or e.seller == nil or o.seller == e.seller)
end
local function countKnown(all, e)
  local n = 0
  for i = #all, math.max(1, #all - 500), -1 do
    if sameKey(all[i], e) then n = n + 1 end
  end
  return n
end

-- an item bought waits in the buyer's mailbox: count it there now
local function intoMail(rec, id, n)
  if not rec then return end
  rec.mail = rec.mail or {}
  rec.mail[id] = (rec.mail[id] or 0) + n
end

-- copies: how many purchases like e there are (a mailbox with three identical "Auction won" mails: 3). Only those
-- not kept yet are added. A purchase the game just confirmed is always new (copies nil).
local function keep(e, toMail, copies)
  local all = purchases()
  if copies and countKnown(all, e) >= copies then return false end
  all[#all + 1] = e
  table.sort(all, function(a, b) return a.at < b.at end)
  while #all > KEEP do table.remove(all, 1) end
  if toMail then intoMail(inv().Get(), e.id, e.n) end
  ns.Fire("PURCHASES_CHANGED")
  ns.Fire("INVENTORY_CHANGED")
  return true
end

-- bought, waiting for the game to say so: { name, e, at }
local pending = {}

local function onBid(listType, index, bid)
  if not (GetAuctionItemInfo and readable(listType, index, bid)) or type(bid) ~= "number" then return end
  local name, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = GetAuctionItemInfo(listType, index)
  if not readable(name, count, buyout) or type(buyout) ~= "number" or buyout <= 0 or bid < buyout then return end
  if type(itemID) ~= "number" or not U.Readable(itemID) then
    local link = GetAuctionItemLink and GetAuctionItemLink(listType, index)
    itemID = U.Readable(link) and type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
  end
  if not itemID then return end
  local PH = ns.Prices
  pending[#pending + 1] = { name = name, at = time(), e = { id = itemID, n = (type(count) == "number" and count > 0) and count or 1,
    paid = bid, seller = (type(owner) == "string" and U.Readable(owner) and owner ~= "") and owner or nil, at = time(),
    market = PH and PH.MarketHere and PH.MarketHere() or nil, who = inv().me } }
end

-- "You won an auction for %s": the buy went through
local wonPattern
local function onSystem(_, msg)
  if type(msg) ~= "string" or not U.Readable(msg) or #pending == 0 then return end
  if not wonPattern then
    local fmt = ERR_AUCTION_WON_S or "You won an auction for %s"
    local escaped = fmt:gsub("[%%%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")   -- "%s" is now "%%s"
    wonPattern = "^" .. escaped:gsub("%%%%s", "(.+)") .. "$"
  end
  local name = msg:match(wonPattern)
  if not name then return end
  local now = time()
  for i, p in ipairs(pending) do
    if p.name == name and now - p.at <= 120 then
      table.remove(pending, i)
      keep(p.e, true)
      return
    end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Sales: the "Auction successful" mail's invoice (item name, buyer, price, the house's cut), read when the mailbox
-- opens, before you take the money. Kept in ns.db.sales = { { id, name, n, price, cut, deposit, buyer, at, market,
-- who }, ... } oldest first. The invoice names the item, not its ID: looked up by name.
---------------------------------------------------------------------------------------------------------------------
local function sales()
  ns.db.sales = ns.db.sales or {}
  return ns.db.sales
end

local function nameIs(id, want)
  local n = ns.Recipes.ItemName(id)
  return type(n) == "string" and n:lower() == want
end

-- an item's ID from its name: the game's (an item it has seen, as an item you sold), your characters' items, the
-- items with AH prices (what you sell is mostly scanned), then every item TOF knows
local function idByName(name)
  local want = name:lower()
  local link = select(2, U.GetItemInfo(name))
  local id = type(link) == "string" and U.Readable(link) and tonumber(link:match("item:(%d+)"))
  if id then return id end
  for _, rec in pairs(ns.db and ns.db.inventory or {}) do
    for _, place in ipairs(inv().PLACES or {}) do
      for i in pairs(rec[place] or {}) do if nameIs(i, want) then return i end end
    end
  end
  for _, m in pairs(ns.db and ns.db.prices and ns.db.prices.markets or {}) do
    for i in pairs(m.today and m.today.items or {}) do if nameIs(i, want) then return i end end
    for i in pairs(m.items or {}) do if nameIs(i, want) then return i end end
  end
  local bucket = ns.Index and ns.Index.names and ns.Index.names.item
  if bucket then
    for i = 1, bucket.n or 0 do
      if bucket.lower[i] == want then return bucket.ids[i] end
    end
  end
end

-- One mail read twice is one sale. Its time comes from the mail's days left, so it is the same to the second on each
-- read; two sales of the same stack at the same price differ in it. The buyer may be missing on the first read (the
-- game fills the invoice in once the mail is open): a sale without one matches either, and gets it.
local SALE_SAME = 10   -- seconds
local function sameSale(o, e)
  return o.name == e.name and o.price == e.price and (o.n or 1) == (e.n or 1) and math.abs(o.at - e.at) <= SALE_SAME
    and (o.buyer == nil or e.buyer == nil or o.buyer == e.buyer)
end

local function keepSale(e)
  local all = sales()
  for i = #all, math.max(1, #all - 500), -1 do
    local o = all[i]
    if sameSale(o, e) then
      local changed = false
      if not o.buyer and e.buyer then o.buyer, changed = e.buyer, true end
      if not o.id and e.id then o.id, changed = e.id, true end
      if changed then ns.Fire("PURCHASES_CHANGED") end
      return
    end
  end
  all[#all + 1] = e
  table.sort(all, function(a, b) return a.at < b.at end)
  while #all > KEEP do table.remove(all, 1) end
  ns.Fire("PURCHASES_CHANGED")
end

-- sales kept twice before this was so (the first read without the buyer): one, with the buyer
local function mergeSales()
  local all, out = sales(), {}
  for _, e in ipairs(all) do
    local dup
    for j = math.max(1, #out - 20), #out do
      if out[j] and sameSale(out[j], e) then dup = out[j] break end
    end
    if dup then
      dup.buyer, dup.id = dup.buyer or e.buyer, dup.id or e.id
    else
      out[#out + 1] = e
    end
  end
  ns.db.sales = out
end

-- how many sold: the invoice's count where this client gives one (a number after its boolean isTemp), else the
-- subject's "(20)", else 1
local function soldCount(subject, ...)
  for i = 10, select("#", ...) do
    local v = select(i, ...)
    if type(v) == "number" and U.Readable(v) and v > 0 and v == math.floor(v) then return v end
  end
  local n = type(subject) == "string" and U.Readable(subject) and tonumber(subject:match("%((%d+)%)%s*$"))
  return n or 1
end

local function readSale(i, now)
  local res = { pcall(GetInboxInvoiceInfo, i) }
  if not res[1] then return end
  local kind, name, buyer, bid, _, deposit, cut = res[2], res[3], res[4], res[5], res[6], res[7], res[8]
  if not (readable(kind, name, bid) and kind == "seller" and type(name) == "string" and name ~= ""
    and type(bid) == "number" and bid > 0) then return end
  local _, _, sender, subject, _, _, daysLeft = GetInboxHeaderInfo(i)
  if not (readable(daysLeft) and type(daysLeft) == "number") then return end
  keepSale({ id = idByName(name), name = name, n = soldCount(U.Readable(subject) and subject or nil, unpack(res, 2)),
    price = bid, cut = (type(cut) == "number" and U.Readable(cut)) and cut or 0,
    deposit = (type(deposit) == "number" and U.Readable(deposit)) and deposit or 0,
    buyer = (type(buyer) == "string" and U.Readable(buyer) and buyer ~= "") and buyer or nil,
    at = math.floor(now - (MAIL_DAYS - daysLeft) * 86400), market = marketOf(U.Readable(sender) and sender or nil),
    who = inv().me })
end

-- newest first; market: only that auction house's. A sale whose item wasn't found by name is looked for again (once
-- a session per name: the game may know it by now).
local tried = {}
function MB.Sales(market)
  local out = {}
  local all = ns.db and ns.db.sales or {}
  for i = #all, 1, -1 do
    local e = all[i]
    if not e.id and e.name and not tried[e.name] then
      local id = idByName(e.name)
      if id then
        for _, o in ipairs(all) do if o.name == e.name and not o.id then o.id = id end end
      else
        tried[e.name] = true
      end
    end
    if not market or e.market == nil or e.market == market then out[#out + 1] = e end
  end
  return out
end

-- copper earned (after the house's cut) since a time (nil: ever)
function MB.Earned(since, market)
  local sum = 0
  for _, e in ipairs(MB.Sales(market)) do
    if not since or e.at >= since then sum = sum + e.price - e.cut end
  end
  return sum
end

-- "Auction won" mails: their invoice (a bid won after you left the auction house, or anything the hook missed)
local function readInvoices()
  if not (GetInboxNumItems and GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
  local n = GetInboxNumItems()
  if type(n) ~= "number" or not U.Readable(n) then return end
  local now = time()
  local found = {}
  for i = 1, n do
    readSale(i, now)
    local ok, kind, _, seller, bid = pcall(GetInboxInvoiceInfo, i)
    if ok and readable(kind, bid) and kind == "buyer" and type(bid) == "number" and bid > 0 then
      local _, _, sender, _, _, _, daysLeft = GetInboxHeaderInfo(i)
      local _, id, _, count = GetInboxItem(i, 1)
      if readable(id, count, daysLeft) and type(id) == "number" and type(count) == "number" and type(daysLeft) == "number" then
        found[#found + 1] = { id = id, n = count, paid = bid, seller = (type(seller) == "string" and U.Readable(seller)) and seller or nil,
          at = math.floor(now - (MAIL_DAYS - daysLeft) * 86400), market = marketOf(U.Readable(sender) and sender or nil),
          who = inv().me }
      end
    end
  end
  -- identical mails are separate purchases: each kept up to the number of such mails in the box
  for i, e in ipairs(found) do
    local copies = 0
    for j = 1, #found do if sameKey(found[j], e) then copies = copies + 1 end end
    keep(e, false, copies)   -- read from the mailbox itself: already counted there
  end
end

-- newest first; id: only that item's; market: only that auction house's
function MB.Purchases(id, market)
  local out = {}
  local all = ns.db and ns.db.purchases or {}
  for i = #all, 1, -1 do
    local e = all[i]
    if (not id or e.id == id) and (not market or e.market == nil or e.market == market) then out[#out + 1] = e end
  end
  return out
end

-- copper spent since a time (nil: ever)
function MB.Spent(since, market)
  local sum, count = 0, 0
  for _, e in ipairs(MB.Purchases(nil, market)) do
    if not since or e.at >= since then sum, count = sum + e.paid, count + 1 end
  end
  return sum, count
end

---------------------------------------------------------------------------------------------------------------------
-- Mail to your own characters
---------------------------------------------------------------------------------------------------------------------
local function letters(s) return (s:lower():gsub("[^%a]", "")) end

-- the account's character a mail goes to (not this one), or nil: "Loopie Blinks", "loopieblinks", or a first name
-- only one of them has
function MB.FindCharacter(recipient)
  if type(recipient) ~= "string" or not U.Readable(recipient) or recipient == "" then return nil end
  local want = letters(recipient)
  local first = letters(recipient:match("^[^%s%-]+") or recipient)
  local byFirst, firstCount
  firstCount = 0
  for k, rec in pairs(ns.db and ns.db.inventory or {}) do
    if k ~= inv().me and rec.name then
      if letters(rec.name) == want then return k, rec end
      if letters(rec.name:match("^%S+") or rec.name) == first then byFirst, firstCount = k, firstCount + 1 end
    end
  end
  if firstCount == 1 then return byFirst, ns.db.inventory[byFirst] end
  return nil
end

local sending   -- what SendMail was called with, until the game says it went

local function onSendMail(recipient)
  sending = nil
  local key = MB.FindCharacter(recipient)
  if not key then return end
  local items = {}
  for a = 1, (ATTACHMENTS_MAX_SEND or 12) do
    local _, id, _, count = GetSendMailItem(a)
    if type(id) ~= "number" and GetSendMailItemLink then
      local link = GetSendMailItemLink(a)
      id = (type(link) == "string" and U.Readable(link)) and tonumber(link:match("item:(%d+)")) or nil
    end
    if readable(id, count) and type(id) == "number" and type(count) == "number" and count > 0 then
      items[#items + 1] = { id = id, n = count }
    end
  end
  local money = GetSendMailMoney and GetSendMailMoney()
  money = (readable(money) and type(money) == "number" and money > 0) and money or nil
  if #items == 0 and not money then return end
  sending = { key = key, items = items, money = money }
end

local function onSent()
  local s = sending
  sending = nil
  if not s then return end
  local rec = ns.db.inventory[s.key]
  if not rec then return end
  local me = inv().Get()
  local from, now = me and me.name or "?", time()
  rec.incoming = rec.incoming or {}
  for _, it in ipairs(s.items) do
    rec.incoming[#rec.incoming + 1] = { id = it.id, n = it.n, from = from, at = now }
    intoMail(rec, it.id, it.n)
  end
  if s.money then
    rec.incoming[#rec.incoming + 1] = { money = s.money, from = from, at = now }
    rec.mailMoney = (rec.mailMoney or 0) + s.money
  end
  ns.Fire("INVENTORY_CHANGED")
end

-- This character's mailbox was just read (Core/Inventory.lua): what was sent to it is in there now. Mail under an hour
-- old may still be on its way: what the box doesn't hold yet stays counted.
function MB.Arrived(rec)
  if not (rec and rec.incoming) then return end
  local now, still = time(), {}
  local inBox = {}
  for id, n in pairs(rec.mail or {}) do inBox[id] = n end
  for _, e in ipairs(rec.incoming) do
    if now - e.at < TRANSIT then
      if e.id then
        local have = inBox[e.id] or 0
        if have >= e.n then inBox[e.id] = have - e.n else
          still[#still + 1] = e
          rec.mail[e.id] = (rec.mail[e.id] or 0) + (e.n - have)
          inBox[e.id] = 0
        end
      elseif e.money then
        still[#still + 1] = e   -- money can't be told apart: it stays counted until the hour is up
        rec.mailMoney = (rec.mailMoney or 0) + e.money
      end
    end
  end
  rec.incoming = #still > 0 and still or nil
end

-- what was sent to a character and not seen in its mailbox yet, newest first
function MB.Incoming(rec)
  local out = {}
  for i = #(rec and rec.incoming or {}), 1, -1 do out[#out + 1] = rec.incoming[i] end
  return out
end

ns.Listen("LOADED", function()
  if ns.db.sales then mergeSales() end
  -- sent mail comes back after 30 days: drop what is that old
  local cutoff = time() - MAIL_DAYS * 86400
  for _, rec in pairs(ns.db.inventory or {}) do
    if rec.incoming then
      local keepList = {}
      for _, e in ipairs(rec.incoming) do if e.at > cutoff then keepList[#keepList + 1] = e end end
      rec.incoming = #keepList > 0 and keepList or nil
    end
  end
  if PlaceAuctionBid then hooksecurefunc("PlaceAuctionBid", onBid) end
  if SendMail then hooksecurefunc("SendMail", onSendMail) end
  ns.On("CHAT_MSG_SYSTEM", onSystem)
  ns.On("MAIL_SEND_SUCCESS", onSent)
  ns.On("MAIL_FAILED", function() sending = nil end)
  ns.On("MAIL_INBOX_UPDATE", readInvoices)
  ns.On("AUCTION_HOUSE_CLOSED", function() pending = {} end)
end)
