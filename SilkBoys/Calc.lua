local _, SB = ...

--[[
Bolt profit model, matching the Silk Boys web app (lib/calc.ts). Money is
integer copper.

Auction fees follow the community-measured WoW Forever rules:
  deposit = max(1c, floor(vendor price x units in listing x rate))
  cut     = floor(sale price of listing x cut rate)
Bolts are commodities, so all of them go up as a single listing.
Faction houses: 5/20/60 % deposit for 2/8/24 h, 5 % cut.
Blackwater (neutral): five times the deposit rates, 15 % cut.
The deposit is refunded when the listing sells and lost when it expires.
All cloth bought counts as cost, including cloth left over after crafting.
]]

SB.DEPOSIT_RATES = { [2] = 0.05, [8] = 0.2, [24] = 0.6 }
SB.NEUTRAL_DEPOSIT_MULTIPLIER = 5
SB.CUT_RATE = { faction = 0.05, neutral = 0.15 }

local floor, max = math.floor, math.max

local function nonNeg(n)
  return (type(n) == "number" and n > 0 and n < math.huge) and n or 0
end

function SB.CutRate(neutral)
  return neutral and SB.CUT_RATE.neutral or SB.CUT_RATE.faction
end

function SB.DepositFor(units, vendorPrice, duration, neutral)
  local rate = (SB.DEPOSIT_RATES[duration] or SB.DEPOSIT_RATES[8])
    * (neutral and SB.NEUTRAL_DEPOSIT_MULTIPLIER or 1)
  return max(1, floor(nonNeg(vendorPrice) * units * rate))
end

--[[
input:
  quantity     cloth units selected
  cost         total copper paid for them
  ratio        cloth per bolt
  boltPrice    sell price per bolt
  vendorPrice  vendor sell price of one bolt (drives the deposit)
  neutral, duration, relists
]]
function SB.Calculate(input)
  local quantity = floor(nonNeg(input.quantity))
  local ratio = max(1, floor(input.ratio or 1))
  local bolts = floor(quantity / ratio)
  local cost = floor(nonNeg(input.cost))
  local boltPrice = floor(nonNeg(input.boltPrice))

  local revenue = bolts * boltPrice
  local cut = floor(revenue * SB.CutRate(input.neutral))
  local deposit = bolts > 0 and SB.DepositFor(bolts, input.vendorPrice, input.duration, input.neutral) or 0
  local depositLost = deposit * floor(nonNeg(input.relists))
  local profit = revenue - cut - depositLost - cost

  -- Lowest bolt price that still breaks even (ignores the 1c rounding of the cut).
  local breakEven
  if bolts > 0 then
    breakEven = math.ceil((cost + depositLost) / (bolts * (1 - SB.CutRate(input.neutral))))
  end

  return {
    quantity = quantity,
    bolts = bolts,
    leftover = quantity - bolts * ratio,
    cost = cost,
    boltPrice = boltPrice,
    revenue = revenue,
    cut = cut,
    deposit = deposit,
    depositLost = depositLost,
    profit = profit,
    margin = cost > 0 and profit / cost or nil,
    upfront = cost + deposit,
    breakEven = breakEven,
  }
end
