# Silk Boys addon

A WoW Forever addon that goes with the Silk Boys web app. It adds a **Silk Boys** tab to the auction house where you
can:

- see the Silk Cloth, Mageweave Cloth and Runecloth you have bought out
- tick purchases and see the profit of turning them into bolts
- post the bolts against the current auctions
- keep a history of what you sold and the profit you made

## Install

1. Copy the `SilkBoys` folder into the game's AddOns folder, for example
   `World of Warcraft/_forever_/Interface/AddOns/`, so that you end up with
   `Interface/AddOns/SilkBoys/SilkBoys.toc`.
2. Restart the game, or type `/reload` if it is already running.
3. Open the auction house and click the **Silk Boys** tab next to Buy / Sell / Auctions.

## The Silk Boys tab

While the tab is open, the window title reads "Silk Boys".

```
[ Horde auction house (5% cut)                  Listing 2h 8h 24h   Relists 0 ]
[ Silk      ] [ Silk purchases       History ] [ Bolt of Silk Cloth             ]
[ Mageweave ] [ ☐ Bought  Qty  Each   Total  ] [ Price per bolt, profit figures ]
[ Runecloth ] [ ...                          ] [ Post: quantity, deposit, Post  ]
[           ] [ Mark sold           Delete   ] [ Auctions: price each, available]
```

### Settings bar

- **House:** picked up from the auctioneer when the auction house opens. Alliance and Horde houses take a 5% cut. The
  neutral Blackwater house takes 15% and five times the deposit. If the auctioneer can't be read, Booty Bay, Gadgetzan
  and Everlook count as Blackwater. Hover over the house name to see how it was detected.
- **Listing:** 2, 8 or 24 hours. Used for posting and for the deposit.
- **Relists:** how many times you expect the bolts to expire before they sell. Each expiry loses the deposit.

### Cloth tabs (left)

Silk (4 cloth makes 1 bolt), Mageweave (5 to 1) and Runecloth (5 to 1). Each tab shows how much of that cloth you have
in open purchases. The last tab you picked is remembered.

### Purchases (middle)

- **Buying:** when you buy out one of the three cloths, the purchase is recorded with its quantity, price and time. The
  amount is your actual money change, so it matches the gold that left your bags. A chat line confirms each one.
- **Tick boxes:** tick purchases to work out their profit and to set the post quantity. The top box ticks them all.
- **Mark sold:** moves the ticked purchases into **History** with the profit at the current price per bolt.
- **Delete:** removes ticked purchases, for example a mistake. It asks first.
- **History:** your sales, with bolts, price per bolt and profit. Hovering over a sale shows the full breakdown. Tick
  sales and press **Delete** to remove them; the totals at the bottom update.

### Profit (top right)

For the ticked purchases at the **price per bolt**, it shows:
- bolts made and cloth left over
- cloth cost and bolt revenue
- auction cut and deposits lost
- profit and margin
- break-even price per bolt and gold needed up front

### Post (right)

Posts bolts from your bags at the price per bolt, for the listing length in the settings bar, and shows the deposit.
- **Quantity:** follows the ticked purchases (the bolts they make, up to what is in your bags). Nothing ticked means
  everything in your bags.
- **Override:** typing a quantity or pressing **Max** (everything in your bags) overrides the ticks until you tick or
  untick again.

### Auctions (bottom right)

The current listings for the bolt, cheapest first, with your own marked **Yours**. They load when you open the tab or
switch cloth (at most once a minute), and when you press **Refresh**.
- **Clicking a listing:** undercuts it. The undercut is 1s if every listing is a whole number of silver, otherwise 1c.
- **Clicking one of yours:** matches its price.
- **No price set yet:** the cheapest listing is undercut automatically.

## Slash commands

| Command | What it does |
|---|---|
| `/silkboys add silk 20 45s` | Records a purchase by hand: 20 Silk Cloth at 45s each. Use `silk`, `mageweave` or `runecloth`. The price is per cloth and can be written `1g20s5c`, `1g 20s`, `35s` or plain copper (`3500`). |
| `/silkboys debug` | Turns logging on or off for buyouts, tab clicks, searches and house detection. |
| `/silkboys diag` | Reports the state of the Silk Boys tab, the auction house panels, search and posting support, and the detected house. |

## How the profit is worked out

The maths in `Calc.lua` mirrors the web app's `lib/calc.ts`:

- **Bolts:** cloth ticked ÷ cloth per bolt, rounded down.
- **Cost:** everything paid for the ticked cloth, including cloth left over after making bolts.
- **Revenue:** bolts × price per bolt.
- **Cut:** 5% of revenue at a faction house, 15% at Blackwater.
- **Deposit:** the bolts' vendor price × number of bolts × 5%, 20% or 60% (for 2, 8 or 24 hours), at least 1c.
  Blackwater charges five times that. You get the deposit back when the bolts sell, so only relists count as a cost.
- **Profit:** revenue − cut − deposits lost − cost. **Margin** is profit ÷ cost.

## Saved data

Purchases, sales and settings are saved per character in `SilkBoysCharDB`, in the game's `WTF` folder.

## Troubleshooting

- **Something doesn't work:** errors from the addon show in chat. Run `/silkboys debug`, try again, then run
  `/silkboys diag`.
- **A buyout wasn't recorded:** only buyouts are recorded. Bids, and items bought any other way, are not. Add a missed
  one with `/silkboys add`.
- **The addon shows as out of date:** `## Interface: 16001` in `SilkBoys.toc` must match the game's build. Check the
  build with `/dump select(4, GetBuildInfo())`.

## Files

| File | Purpose |
|---|---|
| `SilkBoys.toc` | Addon manifest and load order |
| `Core.lua` | Cloth data, saved variables, money formatting, slash commands, events |
| `Calc.lua` | Profit and fee calculation |
| `Capture.lua` | Records cloth buyouts |
| `Market.lua` | Bolt auction search, house detection, deposits and posting |
| `UI.lua` | The panel: cloth tabs, purchases, profit, post and auctions |
| `Tab.lua` | Adds the Silk Boys tab to the auction house window and sets its title |

## Development

The game loads the copy in `Interface/AddOns/SilkBoys`, not this repo. After a change, copy the folder over and
`/reload`. You can skip the copying by replacing the AddOns copy with a symlink to this repo's `SilkBoys` folder.
