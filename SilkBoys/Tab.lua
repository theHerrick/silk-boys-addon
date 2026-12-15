local _, SB = ...
local UI = SB.UI

--[[
The "Silk Boys" tab on the auction house window: shows the panel built in
UI.lua and switches the window title. This file only deals with Blizzard's
auction house frame.

Never write to Blizzard's tables here (AuctionHouseFrame.Tabs, its tab count
or selected tab, AuctionHouseFrameDisplayMode). Blizzard's code reads them when
the auction house opens and becomes tainted, and the game can then block
protected actions such as using a hearthstone, blaming Silk Boys.
]]

local TAB_TEXT = "Silk Boys"

local TAB_ID = "SilkBoys" -- our id in LibAHTab

-- An empty display mode: AuctionHouseFrame:SetDisplayMode(MODE) hides all of
-- Blizzard's panels. Our own panel is shown by hand.
local MODE = {}

-- Blizzard frames hidden by hand if SetDisplayMode cannot take our mode.
local BLIZZARD_FRAMES = {
  "SearchBar", "CategoriesList", "BrowseResultsFrame", "ItemBuyFrame", "CommoditiesBuyFrame",
  "ItemSellFrame", "CommoditiesSellFrame", "ItemSellList", "CommoditiesSellList", "AuctionsFrame",
  "WoWTokenResults", "WoWTokenSellFrame",
}

-- Hides Blizzard's auction house panels: the fixed list above plus every frame
-- Blizzard's own display modes name, so differently named panels are caught too.
local function hideBlizzardFrames()
  local ah = AuctionHouseFrame
  local names = {}
  for _, key in ipairs(BLIZZARD_FRAMES) do names[key] = true end
  if type(_G.AuctionHouseFrameDisplayMode) == "table" then
    for _, mode in pairs(_G.AuctionHouseFrameDisplayMode) do
      if type(mode) == "table" and mode ~= MODE then
        for _, key in ipairs(mode) do
          if type(key) == "string" then names[key] = true end
        end
      end
    end
  end
  for key in pairs(names) do
    local frame = ah[key]
    if type(frame) == "table" and frame ~= SB.frame and frame.Hide then pcall(frame.Hide, frame) end
  end
end

local function showFrame()
  local ah, f = AuctionHouseFrame, SB.frame
  hideBlizzardFrames()
  f:SetFrameStrata(ah:GetFrameStrata())
  f:SetFrameLevel(math.min(ah:GetFrameLevel() + 50, 9000))
  f:Show()
  f:Raise()
end

local function report(err)
  SB.Print("|cffff5050Error:|r " .. tostring(err))
  if debugstack then SB.Debug(debugstack(2, 6, 0)) end
end

-- The auction house window title. Modern frames have SetTitle; older ones
-- expose the font string directly.
local function titleText()
  local ah = AuctionHouseFrame
  return (ah.TitleContainer and ah.TitleContainer.TitleText) or ah.TitleText or _G.AuctionHouseFrameTitleText
end

local function getTitle()
  local fs = titleText()
  return fs and fs:GetText()
end

local function setTitle(str)
  local ah = AuctionHouseFrame
  if not (ah.SetTitle and pcall(ah.SetTitle, ah, str)) then
    local fs = titleText()
    if fs then fs:SetText(str) end
  end
end

-- Leaves the Silk Boys tab: hides the panel and puts Blizzard's title back,
-- unless Blizzard has already set a new one.
local function leaveTab()
  if not SB.active then return end
  SB.active = false
  SB.frame:Hide()
  if SB.SetTabLooks then SB.SetTabLooks(false) end
  if SB.savedTitle and getTitle() == TAB_TEXT then setTitle(SB.savedTitle) end
  SB.savedTitle = nil
end

function SB:SelectTab()
  self.clicks = (self.clicks or 0) + 1
  SB.Debug("Tab clicked")
  local ah = AuctionHouseFrame
  PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
  if not self.active then self.savedTitle = getTitle() end
  self.active = true
  self.selecting = true -- our own SetDisplayMode call must not count as leaving
  local ok, err = pcall(function()
    if self.tabLib then
      self.tabLib:SetSelected(TAB_ID)
    elseif ah.SetDisplayMode then
      ah:SetDisplayMode(MODE)
      ah.displayMode = nil -- so clicking any Blizzard tab counts as a change
    end
  end)
  self.selecting = false
  self.modeError = not ok and tostring(err) or nil
  if not ok then SB.Debug("SetDisplayMode failed: " .. tostring(err)) end
  SB.SetTabLooks(true)
  setTitle(TAB_TEXT)
  showFrame()
  -- Blizzard may reset the view a moment later; check again next frame.
  if C_Timer then
    C_Timer.After(0, function()
      if self.active and ah:IsShown() and not self.frame:IsShown() then
        SB.Debug("Frame was hidden after the click; showing it again")
        showFrame()
      end
    end)
  end
end

function SB:Diagnose()
  local ah = AuctionHouseFrame
  local p = SB.Print
  if not ah then return p("Auction house UI not loaded. Open the auction house first.") end
  local f, tab = self.frame, self.tab
  p(("Tab: %s, id %s, shared tab library %s, tabs %s, clicks %d"):format(tab and "yes" or "no",
    tab and tab:GetID() or "-", tostring(self.tabLib ~= nil), ah.Tabs and #ah.Tabs or "none", self.clicks or 0))
  if f then
    p(("Frame: shown %s, visible %s, size %dx%d, level %d (auction house %d), strata %s"):format(
      tostring(f:IsShown()), tostring(f:IsVisible()), f:GetWidth(), f:GetHeight(),
      f:GetFrameLevel(), ah:GetFrameLevel(), f:GetFrameStrata()))
  else
    p("Frame: not created")
  end
  p(("SetDisplayMode: %s, display mode registry: %s, our tab is active: %s"):format(
    ah.SetDisplayMode and "yes" or "no", type(_G.AuctionHouseFrameDisplayMode),
    tostring(self.active == true)))
  if self.modeError then p("Last SetDisplayMode error: " .. self.modeError) end
  p(("Market search: %s, posting: %s"):format(tostring(SB.Market:Available()), tostring(SB.Market:CanPost())))
  local h = SB.Market.house
  p(("House: %s%s"):format(SB.Market:HouseName(), h and (", detected from " .. h.source) or ", not detected yet"))
  local visible = {}
  for key, child in pairs(ah) do
    if type(key) == "string" and type(child) == "table" and child.IsShown and child ~= f
      and child.GetObjectType and child:GetObjectType() == "Frame" and child:IsShown() then
      table.insert(visible, key)
    end
  end
  table.sort(visible)
  p("Visible auction house panels: " .. (#visible > 0 and table.concat(visible, ", ") or "none"))
end

-- Runs one optional setup step; reports and returns false if it fails.
local function step(name, fn)
  local ok, err = pcall(fn)
  if not ok then
    SB.Print(("|cffffa040Tab setup step '%s' failed:|r %s"):format(name, tostring(err)))
  end
  return ok
end

-- Selected look for our tab, and Blizzard's. Our tab is not part of
-- AuctionHouseFrame.Tabs, so PanelTemplates_SetTab cannot do it for us.
local function setTabLooks(ourTabSelected)
  local tab = SB.tab
  if not tab then return end
  if ourTabSelected then
    if PanelTemplates_SelectTab then pcall(PanelTemplates_SelectTab, tab) end
    for _, t in ipairs(AuctionHouseFrame.Tabs or {}) do
      if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, t) end
    end
  else
    if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, tab) end
  end
end
SB.SetTabLooks = setTabLooks

-- LibAHTab comes with addons such as Auctionator. Sharing it puts our tab in
-- line with theirs instead of on top of them.
local function createSharedTab()
  local lib = LibStub and LibStub("LibAHTab-1-0", true)
  if not lib or not SB.frame then return end
  local ok = step("shared tab", function() lib:CreateTab(TAB_ID, SB.frame, TAB_TEXT) end)
  if not ok then return end
  SB.tabLib = lib
  return lib:GetButton(TAB_ID)
end

local function createOwnTab(last)
  local template
  for _, t in ipairs({ "AuctionHouseFrameTabTemplate", "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate" }) do
    if UI.hasTemplate(t) then template = t; break end
  end
  local tab = CreateFrame("Button", "AuctionHouseFrameSilkBoysTab", AuctionHouseFrame, template)
  step("text", function() tab:SetText(TAB_TEXT) end)
  if last then step("position", function() tab:SetPoint("LEFT", last, "RIGHT", 3, 0) end) end
  step("resize", function()
    if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
  end)
  return tab
end

local function createTab()
  local ah = AuctionHouseFrame
  local tabs = ah.Tabs
  local last = (type(tabs) == "table" and tabs[#tabs]) or _G.AuctionHouseFrameAuctionsTab

  local tab = createSharedTab() or createOwnTab(last)
  SB.tab = tab
  tab:RegisterForClicks("LeftButtonUp")
  tab:SetScript("OnClick", function()
    xpcall(function() SB:SelectTab() end, report)
  end)
  step("deselect", function() setTabLooks(false) end)

  -- Blizzard's tabs, and other addons' tabs, switch the display mode.
  step("display mode hook", function()
    if ah.SetDisplayMode then
      hooksecurefunc(ah, "SetDisplayMode", function()
        if not SB.selecting then leaveTab() end
      end)
    end
  end)
  -- Blizzard's tabs might not go through SetDisplayMode: hide on their click too.
  for _, t in ipairs(type(tabs) == "table" and tabs or {}) do
    t:HookScript("OnClick", leaveTab)
  end
  ah:HookScript("OnHide", leaveTab)
end

local function setup()
  if SB.frame or not AuctionHouseFrame then return end
  local ok, err = pcall(UI.CreatePanel, AuctionHouseFrame)
  if not ok then SB.Print("|cffff5050Could not build the Silk Boys panel:|r " .. tostring(err)) end
  ok, err = pcall(createTab)
  if not ok then SB.Print("|cffff5050Could not build the Silk Boys tab:|r " .. tostring(err)) end
end

SB:On("ADDON_LOADED", function(name)
  if name == "Blizzard_AuctionHouseUI" then setup() end
end)
SB:On("AUCTION_HOUSE_SHOW", setup)
SB:On("PLAYER_LOGIN", function()
  local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded)("Blizzard_AuctionHouseUI")
  if loaded then setup() end
end)
