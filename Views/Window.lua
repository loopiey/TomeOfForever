-- The main window. Built the first time it opens; until then nothing but this file's functions exist.
local _, ns = ...

local T, K = ns.Theme, ns.Kit
local UI = {}
ns.UI = UI

local win

-- The game sizes a new frame on the frame after it is made: anything laid out in between measures 0 wide (and a font
-- used for the first time measures 0 too). So one frame after the window opens, or after a tab builds its view, size
-- text-sized widgets again and lay every view out again.
local relayoutQueued = false
local function relayoutNextFrame()
  if relayoutQueued then return end
  relayoutQueued = true
  C_Timer.After(0, function()
    relayoutQueued = false
    K.RemeasureAll()
    ns.Fire("RELAYOUT")
  end)
  -- and once more a moment later, for text in a font the game was still loading
  C_Timer.After(0.25, function()
    K.RemeasureAll()
    ns.Fire("RELAYOUT")
  end)
end

local function build()
  ns.db.window = ns.db.window or {}
  win = K.Window(ns.KEY .. "MainWindow", {
    title = ns.NAME, icon = ns.PATH .. "Media\\Icon", width = 1040, height = 660, minWidth = 860, minHeight = 480, save = ns.db.window,
  })

  local I = ns.ICONS
  win.tabs:Add("search", "Search", I.search)
  win.tabs:Add("planner", "Planner", I.planner)
  win.tabs:Add("bank", "Inventory", I.bank)
  win.tabs:Add("chars", "Characters", I.chars)
  win.tabs:Add("prices", "Prices", I.prices)
  win.tabs:Add("crafters", "Crafters", I.crafters)
  win.tabs:Add("soon", "Coming soon", I.soon)
  win.tabs:Add("writs", "Writs", I.writs)
  win.tabs:Add("settings", "Settings", I.settings)
  -- Notifications: the bell, its name and how many (in red)
  local bellTab = win.tabs:Add("notifs", "Notifications", I.bell)
  bellTab.icon:SetTexCoord(0, 1, 0, 1)
  local function bellCount()
    local n = ns.Notify.Count()
    local count = n > 0 and ns.Util.Color("ff6b5e", tostring(n)) or nil
    win.tabs:SetLabel("notifs", count and ("Notifications " .. count) or "Notifications", count)
  end
  bellCount()
  ns.Listen("NOTIFY_CHANGED", bellCount)

  -- the room the tabs have: up to the hint and the close button. Too little for every name: icons only.
  local function fitTabs()
    local left, right = win.tabs:GetLeft(), win:GetRight()
    if not left or not right then return end
    local hint = (win.hint:IsShown() and (win.hint:GetText() or "") ~= "") and ((win.hint:GetStringWidth() or 0) + 14) or 0
    win.tabs:Fit(right - left - 52 - hint)
  end
  win:HookScript("OnSizeChanged", fitTabs)
  ns.Listen("RELAYOUT", fitTabs)

  win.search = ns.SearchView.Create(win.body)
  win.search:SetPoint("TOPLEFT")
  win.search:SetPoint("BOTTOMLEFT")
  win.search:SetWidth(330)

  win.detail = ns.DetailView.Create(win.body)
  win.detail:SetPoint("TOPLEFT", win.search, "TOPRIGHT", 0, 0)
  win.detail:SetPoint("BOTTOMRIGHT")

  -- tabs: Search (search + page) or Planner, built the first time it opens
  -- Bank: bags, bank and mail of every character, as last seen (a page of its own, built on first open)
  local plannerView, bankView, settingsView, pricesView, charsView, notifsView, craftersView, soonView, writsView
  win.tabs.onSelect = function(key)
    win.welcome:SetShown(key == "welcome")
    local planner, bank, settings, prices = key == "planner", key == "bank", key == "settings", key == "prices"
    if planner and not plannerView then
      plannerView = ns.PlannerView.Create(win.body, win)
      plannerView:SetAllPoints(win.body)
      plannerView:Hide()
      win.planner = plannerView
    end
    if bank and not bankView then
      bankView = ns.DetailView.Create(win.body)
      bankView:SetAllPoints(win.body)
      win.bank = bankView
    end
    local chars = key == "chars"
    if chars and not charsView then
      charsView = ns.DetailView.Create(win.body)
      charsView:SetAllPoints(win.body)
      win.chars = charsView
    end
    if prices and not pricesView then
      pricesView = ns.DetailView.Create(win.body)
      pricesView:SetAllPoints(win.body)
      win.prices = pricesView
    end
    local crafters = key == "crafters"
    if crafters and not craftersView then
      craftersView = ns.DetailView.Create(win.body)
      craftersView:SetAllPoints(win.body)
      win.crafters = craftersView
    end
    local soon = key == "soon"
    if soon and not soonView then
      soonView = ns.DetailView.Create(win.body)
      soonView:SetAllPoints(win.body)
      win.soon = soonView
    end
    local writs = key == "writs"
    if writs and not writsView then
      writsView = ns.DetailView.Create(win.body)
      writsView:SetAllPoints(win.body)
      win.writs = writsView
    end
    local notifs = key == "notifs"
    if notifs and not notifsView then
      notifsView = ns.DetailView.Create(win.body)
      notifsView:SetAllPoints(win.body)
      win.notifs = notifsView
    end
    if settings and not settingsView then
      settingsView = ns.DetailView.Create(win.body)
      settingsView:SetAllPoints(win.body)
      win.settings = settingsView
    end
    if ns.SharePopup then ns.SharePopup.Hide() end
    if ns.GoalPopup then ns.GoalPopup.Hide() end
    if ns.ReagentPopup then ns.ReagentPopup.Hide() end
    if ns.TextPopup then ns.TextPopup.Hide() end
    win.search:SetShown(key == "search")
    win.detail:SetShown(key == "search")
    if plannerView then
      plannerView:SetShown(planner)
      plannerView.gold:SetShown(planner)
    end
    if bankView then
      bankView:SetShown(bank)
      if bank then
        if bankView:IsCurrent("bank", 0) then bankView:Reload() else bankView:ShowPage("bank", 0) end
      end
    end
    if pricesView then
      pricesView:SetShown(prices)
      if prices then
        if pricesView:IsCurrent("prices", 0) then pricesView:Reload() else pricesView:ShowPage("prices", 0) end
      end
    end
    if craftersView then
      craftersView:SetShown(crafters)
      if crafters then
        if craftersView:IsCurrent("crafters", 0) then craftersView:Reload() else craftersView:ShowPage("crafters", 0) end
      end
    end
    if soonView then
      soonView:SetShown(soon)
      if soon then
        if soonView:IsCurrent("soon", 0) then soonView:Reload() else soonView:ShowPage("soon", 0) end
      end
    end
    if writsView then
      writsView:SetShown(writs)
      if writs then
        if writsView:IsCurrent("writs", 0) then writsView:Reload() else writsView:ShowPage("writs", 0) end
      end
    end
    if notifsView then
      notifsView:SetShown(notifs)
      if notifs then
        if notifsView:IsCurrent("notifs", 0) then notifsView:Reload() else notifsView:ShowPage("notifs", 0) end
      end
    end
    if charsView then
      charsView:SetShown(chars)
      if chars then
        if charsView:IsCurrent("chars") then charsView:Reload() else charsView:ShowPage("chars", 0) end
      end
    end
    if settingsView then
      settingsView:SetShown(settings)
      if settings then settingsView:ShowPage("settings", 0) end
    end
    ns.char.tab = key
    if win:IsShown() then relayoutNextFrame() end   -- a view built just now (Bank, Planner) was laid out at 0 wide
  end
  -- the start page: cards that lead to the tabs; the book in the title bar shows it again
  win.welcome = ns.Welcome.Create(win.body, function(tab, spec)
    win.tabs:Select(tab)
    if spec.title == "Map" or tab == "search" then win.search:Focus() end
  end)
  win.welcome:SetAllPoints(win.body)
  function win.ShowWelcome() win.tabs:Select("welcome") end
  -- the window's icon and name are the Welcome tab: lit like a tab while it is open
  local homeBg = win.head:CreateTexture(nil, "BORDER")
  homeBg:SetColorTexture(T.C.tabOn[1], T.C.tabOn[2], T.C.tabOn[3])
  homeBg:SetPoint("TOPLEFT", win.head, "TOPLEFT", 4, -6)
  homeBg:SetPoint("BOTTOMLEFT", win.head, "BOTTOMLEFT", 4, 6)
  homeBg:SetPoint("RIGHT", win.title, "RIGHT", 10, 0)
  homeBg:Hide()
  local home = CreateFrame("Button", nil, win.head)
  home:SetAllPoints(homeBg)
  home:SetScript("OnClick", function() win.tabs:Select("welcome") end)
  home:SetScript("OnEnter", function() if win.tabs.selected ~= "welcome" then T.SetColor(win.title, T.C.accentHi) end end)
  home:SetScript("OnLeave", function() T.SetColor(win.title, T.C.text) end)
  win.tabs:AddExternal("welcome", function(on) homeBg:SetShown(on) end)

  -- where you left off: the tab, and the page the Search tab showed
  local tab = ns.char.tab
  local TABS = { welcome = true, planner = true, bank = true, chars = true, prices = true, settings = true, soon = true, writs = true }
  win.tabs:Select(TABS[tab] and tab or "search")
  local last = ns.char.lastPage
  if type(last) == "table" and last.kind and last.id then win.detail:ShowPage(last.kind, last.id) end
  -- the first time on this account: the start page
  if not ns.db.welcomed then
    ns.db.welcomed = true
    win.ShowWelcome()
  end

  win:SetScript("OnShow", function()
    ns.Index.Build()
    win.search:OnWindowShown()
    relayoutNextFrame()
  end)
  win:SetScript("OnHide", function()
    if ns.SharePopup then ns.SharePopup.Hide() end
    if ns.GoalPopup then ns.GoalPopup.Hide() end
  end)
end

---------------------------------------------------------------------------------------------------------------------
-- TOF and the world map: one layer while the map is open, so whichever was clicked last is in front (the window raises
-- itself when clicked; a click on the map puts it behind). Only TOF's own frame changes; the map is never touched.
---------------------------------------------------------------------------------------------------------------------
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local WIN_STRATA = "HIGH"

local function mapOpen() return WorldMapFrame ~= nil and WorldMapFrame:IsShown() end

-- the layer for TOF's popups: one above the window's
function UI.PopupStrata()
  local cur = win and win:GetFrameStrata() or WIN_STRATA
  for i, s in ipairs(STRATA) do
    if s == cur then return STRATA[math.min(i + 1, #STRATA - 1)] end
  end
  return "DIALOG"
end

local function matchMap()
  if not win then return end
  local want = mapOpen() and WorldMapFrame:GetFrameStrata() or WIN_STRATA
  if want == "TOOLTIP" then want = "FULLSCREEN_DIALOG" end
  if win:GetFrameStrata() ~= want then win:SetFrameStrata(want) end
end

-- the map in front of TOF (it just opened, or was clicked)
function UI.BehindMap()
  if not (win and win:IsShown() and mapOpen()) then return end
  matchMap()
  win:Lower()
end

-- is this frame the map or a part of it?
local function onMap(frame)
  local hops = 0
  while frame and hops < 30 do
    if frame == WorldMapFrame then return true end
    frame = frame.GetParent and frame:GetParent() or nil
    hops = hops + 1
  end
  return false
end

ns.Listen("LOADED", function()
  if not WorldMapFrame then return end
  WorldMapFrame:HookScript("OnShow", function() UI.BehindMap() end)
  WorldMapFrame:HookScript("OnHide", function() matchMap() end)
  -- a click on the map while both are open: the map comes in front
  pcall(ns.On, "GLOBAL_MOUSE_DOWN", function()
    if not (win and win:IsShown() and mapOpen()) then return end
    local focus
    if GetMouseFoci then focus = GetMouseFoci()[1] elseif GetMouseFocus then focus = GetMouseFocus() end
    if focus and onMap(focus) then win:Lower() end
  end)
end)

local function ready()
  if ns.disabled then
    ns.Print("is disabled: " .. tostring(ns.disabled))
    return false
  end
  if not win then build(); matchMap() end
  return true
end

function UI.Window() return win end

-- the page the Search tab shows is kept for the next session
local PAGE_KINDS = { item = true, npc = true, object = true, quest = true }
ns.Listen("PAGE_CHANGED", function(kind, id)
  if PAGE_KINDS[kind] and ns.char then ns.char.lastPage = { kind = kind, id = id } end
end)

function UI.ShowWelcome()
  if not ready() then return end
  win:Show()
  win.ShowWelcome()
end

function UI.Toggle()
  if not ready() then return end
  win:SetShown(not win:IsShown())
end

function UI.Show()
  if not ready() then return end
  win:Show()
end

local function searchTab()
  if win.tabs.selected ~= "search" then win.tabs:Select("search") end
end

-- Open a page: kind "item", "npc", "object" or "quest".
function UI.Open(kind, id)
  if not ready() then return end
  win:Show()
  searchTab()
  win.detail:ShowPage(kind, id, true)
end

function UI.Search(text)
  if not ready() then return end
  win:Show()
  searchTab()
  win.search:SetQuery(text)
end

function UI.ShowBank()
  if not ready() then return end
  win:Show()
  win.tabs:Select("bank")
end

function UI.ShowCharacters()
  if not ready() then return end
  win:Show()
  win.tabs:Select("chars")
end

function UI.ShowNotifications()
  if not ready() then return end
  win:Show()
  win.tabs:Select("notifs")
end

-- the Coming soon tab (Views/Pages.lua)
function UI.ShowSoon()
  if not ready() then return end
  win:Show()
  win.tabs:Select("soon")
end

-- the Coming soon tab's Raid loot view
function UI.ShowRaidLoot()
  if not ready() then return end
  ns.db.soonView = "raid"
  win:Show()
  win.tabs:Select("soon")
  ns.Fire("SOON_CHANGED")   -- the tab's page is built again with that view
end

-- a tab by its key ("prices", "bank", "chars", ...)
function UI.ShowTab(key)
  if not ready() then return end
  win:Show()
  win.tabs:Select(key)
end

function UI.ShowPrices()
  if not ready() then return end
  win:Show()
  win.tabs:Select("prices")
end

function UI.ShowSettings()
  if not ready() then return end
  win:Show()
  win.tabs:Select("settings")
end

function UI.ShowPlanner()
  if not ready() then return end
  win:Show()
  win.tabs:Select("planner")
end

-- From the chat name menu: answer a whisper. Share then defaults to whispering them.
function UI.Answer(name)
  if not ready() then return end
  win:Show()
  searchTab()
  win.search:SetAnswering(name)
  win.search:Focus()
end

---------------------------------------------------------------------------------------------------------------------
-- Key bindings (Bindings.xml): Options > Keybindings > AddOns > Tome of Forever
---------------------------------------------------------------------------------------------------------------------
BINDING_HEADER_TOMEOFFOREVER = ns.NAME
BINDING_NAME_TOMEOFFOREVER_TOGGLE = "Open or close " .. ns.NAME
BINDING_NAME_TOMEOFFOREVER_LOOKUP = "Look up the item under the mouse"
BINDING_NAME_TOMEOFFOREVER_PLANNER = "Open the Planner"

function TomeOfForever_ToggleWindow() UI.Toggle() end
function TomeOfForever_ShowPlanner() UI.ShowPlanner() end

-- A new install gets one key: Ctrl-D looks up the item under the mouse. Only when no action has Ctrl-D and the lookup
-- has no key yet; once per account, after that the keys are the player's.
local DEFAULT_KEY, DEFAULT_ACTION = "CTRL-D", "TOMEOFFOREVER_LOOKUP"
ns.On("PLAYER_LOGIN", function()
  local db = ns.db
  if not db or db.defaultKeyDone or InCombatLockdown() then return end
  if not (SetBinding and SaveBindings and GetBindingKey and GetBindingAction and GetCurrentBindingSet) then return end
  if not GetBindingKey("TOGGLEGAMEMENU") then return end   -- the game's keys aren't loaded yet: try next login
  db.defaultKeyDone = true
  if GetBindingKey(DEFAULT_ACTION) or (GetBindingAction(DEFAULT_KEY) or "") ~= "" then return end
  if SetBinding(DEFAULT_KEY, DEFAULT_ACTION) then
    SaveBindings(GetCurrentBindingSet())
    ns.Print("Ctrl-D looks up the item under your mouse (Keybindings, AddOns, Tome of Forever).")
  end
end)

-- the item in the tooltip showing now (bags, bank, loot, the auction house, a chat link...)
local function hoveredItem()
  local link
  if TooltipUtil and TooltipUtil.GetDisplayedItem then
    local ok, _, l = pcall(TooltipUtil.GetDisplayedItem, GameTooltip)
    if ok then link = l end
  end
  if not link and GameTooltip.GetItem then
    local ok, _, l = pcall(GameTooltip.GetItem, GameTooltip)
    if ok then link = l end
  end
  if type(link) ~= "string" or not ns.Util.Readable(link) then return nil end
  return tonumber(link:match("item:(%d+)"))
end

function TomeOfForever_LookUpHovered()
  if not GameTooltip:IsShown() then ns.Print("hover an item, then press the key.") return end
  local id = hoveredItem()
  if id then UI.Open("item", id) else ns.Print("hover an item, then press the key.") end
end

---------------------------------------------------------------------------------------------------------------------
-- An entry in the game's Options > AddOns that leads to the Settings tab
---------------------------------------------------------------------------------------------------------------------
ns.Listen("LOADED", function()
  if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
  local T, K = ns.Theme, ns.Kit
  local panel = CreateFrame("Frame")
  panel:Hide()
  local title = T.Text(panel, "semibold", 18, T.C.text)
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText(ns.NAME)
  local text = T.Text(panel, "regular", 13, T.C.sub)
  text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
  text:SetWidth(520)
  text:SetWordWrap(true)
  text:SetText("Tome of Forever's settings are in its own window: the Settings tab. /db settings opens it too.")
  local open = K.Button(panel, "Open Tome of Forever settings", "primary")
  open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -16)
  -- TOF's window comes up in front; the game's Options stay as they are (closing them from an addon's code leaves
  -- Blizzard's settings code "tainted", and the game then blocks its next protected action, blaming the addon)
  open:SetScript("OnClick", function()
    if InCombatLockdown() then ns.Print("after combat: /db settings") return end
    UI.ShowSettings()
    if win then win:Raise() end
  end)
  local category = Settings.RegisterCanvasLayoutCategory(panel, ns.NAME)
  Settings.RegisterAddOnCategory(category)
end)
