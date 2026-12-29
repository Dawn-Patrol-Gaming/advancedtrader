# AdvancedTrader

An Elder Scrolls Online addon that replaces Master Merchant's trading features and AwesomeGuildStore's
window, with prices from **Tamriel Trade Centre** and **ESO-Hub**:

- **Guild store window** (`store/`) with pages for buying, selling and your listings: filters for price,
  price each, level, quality, category, deal and what you don't know yet; saved and recent searches;
  your last price and quantity for every item; a suggested price, if you like some percent over or under; several listings from one stack, say ten of 20. At a banker
  it also lists straight from your bank. A click shows furniture, furnishing plans and other items in the
  game's preview, and the window stays as it was. It is used while AwesomeGuildStore is off.
- **Deal rating** on guild trader search results: margin (or profit) against AdvancedTrader's price,
  coloured with the price from red (overpriced) to gold (buy it!).
- **AwesomeGuildStore** deal range filter and "Deal Percent" sort order.
- **Listing price** in AwesomeGuildStore's sell tab: starts at the price you last asked, or at
  AdvancedTrader's price for items you haven't listed before. A button sets that price at any time.
- **Tooltips** show the price, the value of the stack, the average, lowest and highest of all sales and of
  all asking prices, and what each source says. One setting turns off the price blocks TTC and ESO-Hub add
  themselves.
- **Value column** of the inventory, bank, craft bag and deconstruction lists: the lowest,
  average or highest guild trader price for the whole stack. Bound items keep what a merchant pays.
- `/atprice <item link>` shows the price and what went into it.
- **Missed guild sales** are requested in the background when the client is in use, from now back to the
  last time the history was complete. The addon only asks; it never reads the sales. `/athistory` shows the progress,
  `/athistory full` goes back over the whole 30 days the server keeps.

Saved searches are kept in a file of their own by the small nested addon `AdvancedTraderSearches`, with
a second copy in AdvancedTrader's file; the newer one that can be read is used. They can be written out
and read in as text in the settings. AwesomeGuildStore's saved searches, last prices and settings are
taken over at the first login with both addons on.

The price is the middle of the suggested price range, averaged over TTC and ESO-Hub when both have
one. Without a suggested price it is the sale average, then what your own guilds sold it for, and as
a last resort the average asking price. Any one source is enough. TTC's and ESO-Hub's desktop clients
keep their prices up to date.

## Client

`client/` is a small Windows tray program (Delphi 13) that does the heavy work outside the game: it
reads the game's guild history files whenever the game saves them, keeps every guild sale once in its
own database, adds the price files of TTC and ESO-Hub, and writes everything as one small addon,
`AdvancedTraderData`. Every item's average, lowest and highest price is finished in there; the game only
looks them up, and puts TTC's and ESO-Hub's numbers together itself only for an item that is missing.
Their own addons can then be turned off in game. The client only reads the game's and the sites' files.
It keeps everything the history files hold: seller, buyer and enchantment of every sale, and the events of
the guild roster, bank and other lists. The account names in there stay in the database on your computer.
Its Sales page shows every guild sale, or only your own, and exports what it shows, account names
included, to a CSV file for Excel and other spreadsheets.

When a site's prices are more than 20 hours old, the client starts that site's own program, reads the
new prices as soon as they are there, and closes the program again after a minute, or after five when
there is nothing new. It only closes what it has started, and leaves a program alone that is already
running. It also runs both programs once each time ESO is started, however old the prices are. Both can be
turned off on the Options page.

TTC's prices are sorted by item name, which only the game knows. The client lists the items it can't
name, AdvancedTrader looks them up a few at a time while you play, and the client reads the answers
when the game saves them. Each item is asked for once. This part needs the game in English. The Items page
is the list of every item seen so far, and shows which ones still wait for a name.

The Sales page lists every sale in your guilds: what, when, for how much, in which guild, and who
sold it to whom. Your own are
in green, with what arrived by mail after the trader's 7% cut. It can be sorted, searched, and limited to a
period, a guild or your own sales. Item names show up once the game has supplied them.

The Log page shows what it does; Options has a verbose switch. `client\build.cmd` builds it and runs
its tests (needs UniDAC, OptionsComponentv2 and common_delphi_units).

## LibHistoire stub

`LibHistoireStub/` is deployed as `AddOns\LibHistoire`. It downloads nothing; it only lets
AwesomeGuildStore (which requires LibHistoire) keep loading. See the comment at the top of
`LibHistoireStub/LibHistoire.lua` for how each addon that looks for LibHistoire handles it.

## Development

- `scripts\Setup.ps1` sets up a computer, with the game closed: it moves Master Merchant, the real
  LibHistoire and AwesomeGuildStore to `AddOns_backup` beside `AddOns`, deploys the addon, and builds the
  client if Delphi is installed. It can be run again at any time.
- `scripts\Deploy.ps1` runs the offline checks and copies the addon and the stub into `AddOns`.
  It never overwrites the real LibHistoire.
- `luajit scripts/check.lua` and `python -I scripts/check_lua.py` are the offline checks.
- `luajit scripts/test_history.lua` runs the history requester against a simulated server, and
  `luajit scripts/test_price.lua` checks the price order and the sell tab.
- `luajit scripts/test_inventory.lua` checks the Value column and turning off other tooltips.
- `luajit scripts/test_store.lua` runs the store window in a made-up game (`scripts/fakegame.lua`), and
  `luajit scripts/draw_store.lua <folder>` draws its pages as HTML to look at the layout.
- `luajit scripts/test_main.lua` checks that settings are kept per account and server.
- `luajit scripts/test_items.lua` checks how the client's questions about items are answered.
- `luajit scripts/test_market.lua` compares the client's price file with the sites' real files; see the
  top of the file.

## Credits

The deal rating tiers, the trader row label and the AwesomeGuildStore filter/sort are ported from
Master Merchant (BSD-3-Clause, `LICENSES/MasterMerchant-BSD-3-Clause.txt`), as are the deal filter
icons in `images/deal/`.
