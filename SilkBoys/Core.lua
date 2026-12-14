local ADDON, SB = ...
_G.SilkBoys = SB

SB.CLOTHS = {
  { key = "silk", name = "Silk", itemID = 4306, boltID = 4305, ratio = 4 },
  { key = "mageweave", name = "Mageweave", itemID = 4338, boltID = 4339, ratio = 5 },
  { key = "runecloth", name = "Runecloth", itemID = 14047, boltID = 14048, ratio = 5 },
}

SB.BY_ITEM, SB.BY_KEY, SB.BY_BOLT = {}, {}, {}
for _, cloth in ipairs(SB.CLOTHS) do
  SB.BY_ITEM[cloth.itemID] = cloth
  SB.BY_KEY[cloth.key] = cloth
  SB.BY_BOLT[cloth.boltID] = cloth
end

local PREFIX = "|cffd6b46aSilk Boys|r: "
function SB.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

function SB.Debug(msg)
  if SB.db and SB.db.debug then SB.Print("|cff888888" .. tostring(msg) .. "|r") end
end

---------------------------------------------------------------------------
-- Saved data (per character)
--   purchases: open buyouts { id, item, qty, total, time }
--   sales:     sold batches { time, item, qty, cost, bolts, boltPrice,
--              revenue, cut, depositLost, profit, neutral, purchases }
---------------------------------------------------------------------------

local function fill(target, defaults)
  for k, v in pairs(defaults) do
    if target[k] == nil then
      target[k] = type(v) == "table" and fill({}, v) or v
    elseif type(v) == "table" and type(target[k]) == "table" then
      fill(target[k], v)
    end
  end
  return target
end

local DEFAULTS = {
  version = 1,
  nextID = 1,
  purchases = {},
  sales = {},
  settings = {
    neutral = false, -- Blackwater (neutral) house: 15 % cut, 5x deposit; set from the auctioneer
    duration = 8, -- listing hours: 2, 8 or 24
    relists = 0, -- times a listing expires before it sells
    boltPrice = {}, -- last sell price typed per cloth key (copper per bolt)
    selected = "silk", -- cloth tab shown in the Silk Boys panel
  },
}

function SB:InitDB()
  SilkBoysCharDB = fill(SilkBoysCharDB or {}, DEFAULTS)
  self.db = SilkBoysCharDB
  -- Sales saved before they had ids get one now, so they can be selected.
  for _, sale in ipairs(self.db.sales) do
    if not sale.id then sale.id = self:NextID() end
  end
end

function SB:NextID()
  local id = self.db.nextID
  self.db.nextID = id + 1
  return id
end

function SB:AddPurchase(itemID, qty, total, when)
  local db = self.db
  local p = { id = self:NextID(), item = itemID, qty = qty, total = total, time = when or time() }
  table.insert(db.purchases, p)
  if self.OnDataChanged then self:OnDataChanged() end
  return p
end

function SB:PurchasesFor(itemID)
  local list = {}
  for _, p in ipairs(self.db.purchases) do
    if p.item == itemID then table.insert(list, p) end
  end
  table.sort(list, function(a, b) return a.time > b.time end)
  return list
end

function SB:SalesFor(itemID)
  local list = {}
  for _, s in ipairs(self.db.sales) do
    if s.item == itemID then table.insert(list, s) end
  end
  table.sort(list, function(a, b) return a.time > b.time end)
  return list
end

-- Removes sales whose id is in `ids` (a set) and returns them.
function SB:TakeSales(ids)
  local kept, taken = {}, {}
  for _, s in ipairs(self.db.sales) do
    if ids[s.id] then table.insert(taken, s) else table.insert(kept, s) end
  end
  self.db.sales = kept
  return taken
end

-- Removes purchases whose id is in `ids` (a set) and returns them.
function SB:TakePurchases(ids)
  local kept, taken = {}, {}
  for _, p in ipairs(self.db.purchases) do
    if ids[p.id] then table.insert(taken, p) else table.insert(kept, p) end
  end
  self.db.purchases = kept
  return taken
end

---------------------------------------------------------------------------
-- Money
---------------------------------------------------------------------------

local GOLD, SILVER, COPPER = "|cffffd700g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"

-- Compact coin text, e.g. "12g 05s 40c". Negative values get a minus sign.
-- color (e.g. "ff40d040") colours the numbers; each coin letter keeps its own colour.
function SB.FormatMoney(copper, color)
  copper = math.floor((copper or 0) + 0.5)
  local sign = copper < 0 and "-" or ""
  copper = math.abs(copper)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local function n(fmt, v)
    local str = string.format(fmt, v)
    return color and ("|c" .. color .. str .. "|r") or str
  end
  local out
  if g > 0 then
    out = n("%d", g) .. GOLD .. " " .. n("%02d", s) .. SILVER .. " " .. n("%02d", c) .. COPPER
  elseif s > 0 then
    out = n("%d", s) .. SILVER .. " " .. n("%02d", c) .. COPPER
  else
    out = n("%d", c) .. COPPER
  end
  return (sign ~= "" and n("%s", sign) or "") .. out
end

-- Parses "1g20s5c", "1g 20s", "35s" or a plain number of copper.
function SB.ParseMoney(text)
  text = (text or ""):lower():gsub("%s+", "")
  if text == "" then return nil end
  if text:match("^%d+$") then return tonumber(text) end
  local total, matched = 0, false
  for amount, unit in text:gmatch("(%d+)([gsc])") do
    matched = true
    total = total + tonumber(amount) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
  end
  if not matched or text:gsub("%d+[gsc]", "") ~= "" then return nil end
  return total
end

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------

local function usage()
  SB.Print("/silkboys add <silk|mageweave|runecloth> <qty> <price each, e.g. 1g20s> - record a purchase by hand")
  SB.Print("/silkboys debug - toggle logging")
  SB.Print("/silkboys diag - report the state of the Silk Boys tab")
end

SLASH_SILKBOYS1 = "/silkboys"
SlashCmdList.SILKBOYS = function(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "add" then
    local key, qty, price = rest:match("^(%S+)%s+(%d+)%s+(.+)$")
    local cloth = key and SB.BY_KEY[key:lower()]
    local each = price and SB.ParseMoney(price)
    qty = tonumber(qty)
    if not cloth or not qty or qty < 1 or not each then return usage() end
    SB:AddPurchase(cloth.itemID, qty, qty * each)
    SB.Print(string.format("Added %d %s at %s each.", qty, cloth.name, SB.FormatMoney(each)))
  elseif cmd == "diag" then
    if SB.Diagnose then SB:Diagnose() end
  elseif cmd == "debug" then
    SB.db.debug = not SB.db.debug
    SB.Print("Debug " .. (SB.db.debug and "on" or "off") .. ".")
  else
    usage()
  end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
SB.events = events
local handlers = {}

function SB:On(event, fn)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], fn)
  events:RegisterEvent(event)
end

events:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do fn(...) end
end)

SB:On("ADDON_LOADED", function(name)
  if name == ADDON then SB:InitDB() end
end)
