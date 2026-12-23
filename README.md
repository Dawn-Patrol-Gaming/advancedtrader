# AdvancedTrader

An Elder Scrolls Online addon that replaces Master Merchant's trading features with prices from
**Tamriel Trade Centre** and **ESO-Hub**, so no guild history has to be downloaded:

- **Deal rating** on guild trader search results: margin (or profit) against AdvancedTrader's price,
  coloured from red (overpriced) to gold (buy it!).
- **AwesomeGuildStore** deal range filter and "Deal Percent" sort order.
- **Listing price** in AwesomeGuildStore's sell tab: starts at the price you last asked, or at
  AdvancedTrader's price for items you haven't listed before. A button sets that price at any time.
- `/atprice <item link>` shows the price and what went into it.
- **Missed guild sales** are requested in the background, from now back to the last time the history
  was complete. The addon only asks; it never reads the sales. `/athistory` shows the progress,
  `/athistory full` goes back over the whole 30 days the server keeps.

The price is the middle of the suggested price range, averaged over TTC and ESO-Hub when both have
one. Without a suggested price it is the sale average, then what your own guilds sold it for, and as
a last resort the average asking price. Any one source is enough. TTC's and ESO-Hub's desktop clients
keep their prices up to date.

## Client

`client/` is a small Windows tray program (Delphi 13) that does the heavy work outside the game: it
reads the game's guild history files whenever the game saves them, keeps every guild sale once in its
own database, adds the price files of TTC and ESO-Hub, and writes everything as one small addon,
`AdvancedTraderData`. TTC's and ESO-Hub's own addons can then be turned off in game. It only reads the
game's and the sites' files. Other players' names are not stored.

TTC's prices are sorted by item name, which only the game knows. The client lists the items it can't
name, AdvancedTrader looks them up a few at a time while you play, and the client reads the answers
when the game saves them. Each item is asked for once. This part needs the game in English.

The Log page shows what it does; Options has a verbose switch. `client\build.cmd` builds it and runs
its tests (needs UniDAC, OptionsComponentv2 and common_delphi_units).

## LibHistoire stub

`LibHistoireStub/` is deployed as `AddOns\LibHistoire`. It downloads nothing; it only lets
AwesomeGuildStore (which requires LibHistoire) keep loading. See the comment at the top of
`LibHistoireStub/LibHistoire.lua` for how each addon that looks for LibHistoire handles it.

## Development

- `scripts\Deploy.ps1` runs the offline checks and copies the addon and the stub into `AddOns`.
  It never overwrites the real LibHistoire.
- `luajit scripts/check.lua` and `python -I scripts/check_lua.py` are the offline checks.
- `luajit scripts/test_history.lua` runs the history requester against a simulated server, and
  `luajit scripts/test_price.lua` checks the price order and the sell tab.
- `luajit scripts/test_items.lua` checks how the client's questions about items are answered.
- `luajit scripts/test_market.lua` compares the client's price file with the sites' real files; see the
  top of the file.

## Credits

The deal rating tiers, the trader row label and the AwesomeGuildStore filter/sort are ported from
Master Merchant (BSD-3-Clause, `LICENSES/MasterMerchant-BSD-3-Clause.txt`), as are the deal filter
icons in `images/deal/`.
