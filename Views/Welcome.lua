-- The Welcome page (the window's name in the title bar): shown the first time the window opens on this account.
-- What TOF does, as cards that lead to its tabs; tips. (What is worth a look now: the Notifications tab.)
local _, ns = ...

local T, K = ns.Theme, ns.Kit
local C = T.C
local W = {}
ns.Welcome = W

W.CURSEFORGE = "https://www.curseforge.com/wow/addons/tome-of-forever"
W.GITHUB = "https://github.com/loopiey/TomeOfForever"
W.LINKS = { { "CurseForge", W.CURSEFORGE }, { "GitHub", W.GITHUB } }
W.ISSUES = W.GITHUB .. "/issues"

-- the versions a bug report needs
function W.Versions()
  local version, build = GetBuildInfo()
  return ("Tome of Forever %s, WoW %s (%s)"):format(ns.VERSION or "?", tostring(version or "?"), tostring(build or "?"))
end

local CARDS = {
  { tab = "search", icon = ns.ICONS.search, title = "Search",
    text = "Any item, NPC, object or quest: who drops it, who sells it, what it's made from." },
  { tab = "planner", icon = ns.ICONS.planner, title = "Planner",
    text = "Everything you want to make as one shopping list: craft it, buy it or farm it." },
  { tab = "bank", icon = ns.ICONS.bank, title = "Inventory",
    text = "Bags, bank and mail of every character, from anywhere." },
  { tab = "chars", icon = ns.ICONS.chars, title = "Characters",
    text = "Gold, professions, lockouts, attunements and reputations of each character." },
  { tab = "prices", icon = ns.ICONS.prices, title = "Prices",
    text = "Every Auctionator scan, kept. Each item's price against its average." },
  { tab = "notifs", icon = ns.ICONS.bell, title = "Notifications",
    text = "Reagents running low, cooldowns ready, price alerts. A bell on your screen counts them." },
  { tab = "settings", icon = ns.ICONS.settings, title = "Settings",
    text = "Map pins, chat links, tooltips, the bell, guild sharing, AH prices." },
  { tab = "soon", icon = ns.ICONS.soon, title = "Coming soon",
    text = "Items in the game files that nobody has seen in the game yet. Share what you find." },
  { tab = "writs", icon = ns.ICONS.writs, title = "Writs",
    text = "Craftsman's Writs you haven't done, what they cost, and what fills each Waylaid Crate." },
  { link = W.LINKS, icon = ns.ICONS.links, title = "Updates",
    text = "New versions of Tome of Forever, on CurseForge and GitHub." },
  { bug = true, icon = ns.ICONS.bug, title = "Report a bug",
    text = "Where to report it, and your versions to paste in." },
}

local GAP, CARD_H, MAX_W = 12, 96, 1000
local function columns(w) return w >= 920 and 4 or 3 end

-- A link to copy: addons can't open a browser, so the link sits selected in a box for Ctrl+C. TOF's own box, not
-- one of Blizzard's popups (those are shared by the whole interface; an addon showing one can be blamed later for
-- what Blizzard's next popup does).
local linkBox
local ROW = 36
-- links: a link, or { { label, link }, ... } (one box each); title: the box's name (the card's)
function W.ShowLink(links, title)
  if type(links) == "string" then links = { { nil, links } } end
  if not linkBox then
    local name = ns.KEY .. "LinkBox"
    local f = CreateFrame("Frame", name, UIParent)
    f:SetWidth(480)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    T.Fill(f, C.panel)
    T.Border(f, C.border)
    f.title = T.Text(f, "semibold", 13, C.text)
    f.title:SetPoint("TOPLEFT", 16, -14)
    local close = K.IconButton(f, "close", 22)
    close:SetPoint("TOPRIGHT", -8, -8)
    close:SetScript("OnClick", function() f:Hide() end)
    f.rows = {}
    table.insert(UISpecialFrames, name)   -- Escape closes it
    linkBox = f
  end
  local f = linkBox
  for i, l in ipairs(links) do
    local r = f.rows[i]
    if not r then
      r = {}
      r.label = T.Text(f, "medium", 12, C.num)
      r.label:SetPoint("TOPLEFT", 16, -(42 + (i - 1) * ROW) - 7)
      local box = CreateFrame("EditBox", nil, f)
      box:SetPoint("TOPLEFT", 104, -(42 + (i - 1) * ROW))
      box:SetPoint("RIGHT", -16, 0)
      box:SetHeight(28)
      box:SetAutoFocus(false)
      box:SetMaxLetters(0)   -- a long line to copy (your finds)
      box:SetFontObject(T.Font("mono", 12))
      box:SetTextColor(C.text[1], C.text[2], C.text[3])
      box:SetTextInsets(8, 8, 0, 0)
      T.Fill(box, C.input)
      box.edges = T.Border(box, C.chip)
      box:SetScript("OnEscapePressed", function() f:Hide() end)
      box:SetScript("OnEnterPressed", function() f:Hide() end)
      box:SetScript("OnEditFocusGained", function(self) T.SetBorder(self.edges, C.accent); self:HighlightText() end)
      box:SetScript("OnEditFocusLost", function(self) T.SetBorder(self.edges, C.chip); self:HighlightText(0, 0) end)
      box:SetScript("OnTextChanged", function(self, user) if user then self:SetText(self.link); self:HighlightText() end end)
      r.box = box
      f.rows[i] = r
    end
    r.label:SetText(l[1] or "")
    r.box.link = l[2]
    r.box:SetText(l[2])
    r.label:Show()
    r.box:Show()
  end
  for i = #links + 1, #f.rows do f.rows[i].label:Hide(); f.rows[i].box:Hide() end
  f.title:SetText(title or ns.NAME)
  f:SetHeight(42 + #links * ROW + 10)
  f.box = f.rows[1].box
  f:SetFrameStrata(ns.UI.PopupStrata())   -- above the window, whichever layer it is on (it shares the map's)
  f:Show()
  f.rows[1].box:SetFocus()
  f.rows[1].box:HighlightText()
end

-- the notifications (Core/Notify.lua), under their old names
function W.Reminders() return ns.Notify.List() end
function W.LoginReminders() return ns.Notify.LoginChat() end

-- onPick(tab): a card was clicked
function W.Create(parent, onPick)
  local f = CreateFrame("Frame", nil, parent)
  f:Hide()

  local logo = f:CreateTexture(nil, "ARTWORK")
  logo:SetSize(64, 64)
  logo:SetTexture(ns.ICONS.welcome)
  local title = T.Text(f, "semibold", 24, C.text)
  title:SetText(ns.NAME)
  local sub = T.Text(f, "regular", 13, C.sub)
  sub:SetText("WoW Forever's database, without leaving the game.")

  local cards = {}
  for i, spec in ipairs(CARDS) do
    local card = CreateFrame("Button", nil, f)
    card:SetHeight(CARD_H)
    card.bg = T.Fill(card, C.panel)
    card.edges = T.Border(card, C.border)
    card.icon = K.IconBox(card, 40)
    card.icon:SetPoint("TOPLEFT", 14, -14)
    card.icon:SetTexture(spec.icon)
    card.title = T.Text(card, "semibold", 14, C.text)
    card.title:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 12, -1)
    card.title:SetText(spec.title)
    card.text = T.Text(card, "regular", 12, C.sub)
    card.text:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -5)
    card.text:SetPoint("RIGHT", -14, 0)
    card.text:SetJustifyH("LEFT")
    card.text:SetJustifyV("TOP")
    card.text:SetWordWrap(true)
    card.text:SetText(spec.text)
    card:SetScript("OnEnter", function(self)
      T.SetBorder(self.edges, C.accent)
      T.SetColor(self.title, C.accentHi)
    end)
    card:SetScript("OnLeave", function(self)
      T.SetBorder(self.edges, C.border)
      T.SetColor(self.title, C.text)
    end)
    card:SetScript("OnClick", function()
      if spec.bug then
        W.ShowLink({ { "Report", W.ISSUES }, { "Versions", W.Versions() } }, spec.title)
      elseif spec.link then
        W.ShowLink(spec.link, spec.title)
      else
        onPick(spec.tab, spec)
      end
    end)
    cards[i] = card
  end

  local tips = T.Text(f, "regular", 12, C.dim)
  tips:SetJustifyH("CENTER")
  tips:SetWordWrap(true)

  local function layout()
    local w = math.min(f:GetWidth() - 40, MAX_W)
    if w <= 0 then return end
    local COLS = columns(w)
    local rows = math.ceil(#cards / COLS)
    local cardsH = rows * CARD_H + (rows - 1) * GAP
    local total = 64 + 14 + 30 + 22 + 28 + cardsH + 24 + 36
    local top = math.max(16, (f:GetHeight() - total) / 2)
    logo:ClearAllPoints()
    logo:SetPoint("TOP", f, "TOP", 0, -top)
    title:ClearAllPoints()
    title:SetPoint("TOP", logo, "BOTTOM", 0, -14)
    sub:ClearAllPoints()
    sub:SetPoint("TOP", title, "BOTTOM", 0, -8)
    local cw = (w - GAP * (COLS - 1)) / COLS
    local left = (f:GetWidth() - w) / 2
    local y = top + 64 + 14 + 30 + 22 + 28
    for i, card in ipairs(cards) do
      local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
      local inRow = math.min(COLS, #cards - row * COLS)          -- a last row that isn't full sits in the middle
      local shift = (COLS - inRow) * (cw + GAP) / 2
      card:ClearAllPoints()
      card:SetPoint("TOPLEFT", f, "TOPLEFT", left + shift + col * (cw + GAP), -(y + row * (CARD_H + GAP)))
      card:SetWidth(cw)
    end
    y = y + cardsH + 24
    tips:ClearAllPoints()
    tips:SetPoint("TOP", f, "TOP", 0, -y)
    tips:SetWidth(w)
  end

  function f:Refresh()
    local key = GetBindingKey and GetBindingKey("TOMEOFFOREVER_LOOKUP")
    local keyText = key and ((GetBindingText and GetBindingText(key) or key) .. " looks up the item under your mouse")
      or "Set a key to look up the item under your mouse: Options, Keybindings, AddOns, Tome of Forever"
    tips:SetText("/tof opens this window  ·  Shift-click a link in chat to open it here\n" .. keyText)
    layout()
  end

  f:SetScript("OnSizeChanged", layout)
  f:SetScript("OnShow", function(self)
    self:Refresh()
    C_Timer.After(0, function() if self:IsVisible() then layout() end end)   -- sized on the next frame
  end)
  return f
end
