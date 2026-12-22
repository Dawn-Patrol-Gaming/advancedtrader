# AdvancedTrader

An Elder Scrolls Online addon that replaces Master Merchant's trading features with prices from
**Tamriel Trade Centre** and **ESO-Hub**, so no guild history has to be downloaded:

- **Deal rating** on guild trader search results: margin (or profit) against the blended price,
  coloured from red (overpriced) to gold (buy it!).
- **AwesomeGuildStore** deal range filter and "Deal Percent" sort order.
- **Listing price pre-fill** in AwesomeGuildStore's sell tab for items you haven't listed before.
- `/atprice <item link>` shows the blended price and what went into it.
- **Missed guild sales** are requested in the background, from now back to the last time the history
  was complete. The addon only asks; it never reads the sales. `/athistory` shows the progress,
  `/athistory full` goes back over the whole 30 days the server keeps.

The blended price is the mean of TTC's and ESO-Hub's sale averages, weighted by how many sales each
saw; listing averages are used when neither has sales. Average prices themselves are shown by the
TTC and ESO-Hub tooltips. Keep both up to date with their desktop clients.

## LibHistoire stub

`LibHistoireStub/` is deployed as `AddOns\LibHistoire`. It downloads nothing; it only lets
AwesomeGuildStore (which requires LibHistoire) keep loading. See the comment at the top of
`LibHistoireStub/LibHistoire.lua` for how each addon that looks for LibHistoire handles it.

## Development

- `scripts\Deploy.ps1` runs the offline checks and copies the addon and the stub into `AddOns`.
  It never overwrites the real LibHistoire.
- `luajit scripts/check.lua` and `python -I scripts/check_lua.py` are the offline checks.
- `luajit scripts/test_history.lua` runs the history requester against a simulated server.

## Credits

The deal rating tiers, the trader row label and the AwesomeGuildStore filter/sort are ported from
Master Merchant (BSD-3-Clause, `LICENSES/MasterMerchant-BSD-3-Clause.txt`), as are the deal filter
icons in `images/deal/`.
