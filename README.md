# AdvancedTrader

An addon for **The Elder Scrolls Online** (PC) that helps you buy and sell at guild traders. It shows what
things are worth, points out good deals, and gives you a better guild store window.

It gets its prices from **Tamriel Trade Centre (TTC)** and **ESO-Hub**, so it doesn't have to work through
your guilds' sales history inside the game.

> AdvancedTrader is still being tested. There is no finished release and it isn't on ESOUI or Minion yet, so
> for now you install and update it by hand, as described below.

**Jump to:** [What you get](#what-you-get) · [What it replaces](#what-it-replaces) · [Installing](#installing) ·
[Using it](#using-it) · [Settings](#settings) · [Updating and removing](#updating-and-removing) ·
[Problems](#if-something-isnt-right) · [The client](#the-client-optional) · [For developers](#for-developers)

## What you get

- **A new guild store window** with three pages:
  - **Buy:** search with filters for price, level, quality, category and how good the deal is. You can save
    searches and use them again.
  - **Sell:** list items from your backpack or craft bag, and from your bank when you're at a banker. It
    remembers your last price for each item and suggests one for items you've never listed. You can split a
    stack into several listings in one go.
  - **My listings:** everything you have for sale in a guild, with a button to take things down.
- **Deal colors.** Each result shows how far it is below or above the usual price. Red is overpriced; then it
  goes from white, green, blue and purple up to gold, the best deals.
- **Prices on tooltips.** Point at an item to see its price, what the whole stack is worth, and the average,
  lowest and highest prices.
- **Trader prices in your inventory.** The Value column shows what a stack should bring at a guild trader
  instead of what a merchant pays.
- **Item preview.** See furniture and other items before you buy them, without closing the store.

## What it replaces

| Addon | What to do with it |
|---|---|
| **Master Merchant** (with LibGuildStore and its data addons, named like `GS01Data` or `MM01Data`) | Turn it off. AdvancedTrader has its own prices, deal colors and tooltips. |
| **AwesomeGuildStore** | Turn it off. AdvancedTrader's store window only appears while AwesomeGuildStore is off. |
| **LibHistoire** | Turn it off if nothing else you use needs it. The game's addon list tells you when an addon is missing something. |
| **Tamriel Trade Centre** and **ESO-Hub Trading** | **Keep them.** This is where the prices come from. One of them is enough; both together are better. |

Turning an addon off is enough. You don't have to delete anything, so you can always go back.

**What you would give up:** AdvancedTrader doesn't do everything those addons do. It has no "you sold
something" messages, no sales statistics or sales columns for your guild's members, no price history graph on
tooltips, no list of all guild traders, and fewer filters than AwesomeGuildStore (none for item sets, styles or
writ vouchers, for example).

## Installing

### 1. Get the addons it works with

Install these with [Minion](https://minion.mmoui.com/) or from [ESOUI](https://www.esoui.com/):

- **Tamriel Trade Centre**, **ESO-Hub Trading**, or both, for the prices. Each also has a small program for
  your computer that downloads new prices. Follow their own instructions to set it up; without it, prices get
  old.
- **LibAddonMenu-2.0**, for the settings page.

### 2. Download AdvancedTrader

On [this project's GitHub page](https://github.com/Dawn-Patrol-Gaming/advancedtrader), click the green **Code**
button, then **Download ZIP**. Right-click the downloaded file and choose **Extract All**.

### 3. Copy it into your AddOns folder

1. **Close the game.**
2. Open your **Documents** folder, then `Elder Scrolls Online`, `live`, `AddOns`.
3. Make a new folder there and name it exactly `AdvancedTrader`.
4. From the extracted folder, copy only these into it:
   - the folders `AdvancedTraderSearches`, `images`, `LICENSES` and `store`
   - the file `AdvancedTrader.txt`
   - all files ending in `.lua`

When you're done, it should look like this:

```
Documents\Elder Scrolls Online\live\AddOns\AdvancedTrader\
    AdvancedTraderSearches\
    images\
    LICENSES\
    store\
    AdvancedTrader.lua
    AdvancedTrader.txt
    Main.lua
    ... and the other .lua files
```

**Don't copy the other folders** (`client`, `LibHistoireStub`, `scripts`, `tests`). They are for development, and
the game would load parts of them as extra addons.

If Windows hides file endings, `AdvancedTrader.txt` shows up as a text document named `AdvancedTrader`.

### 4. Turn things on and off in the game

1. Start the game. On the character selection screen, open **Add-Ons**.
2. Tick **AdvancedTrader**, **AdvancedTrader Searches**, **LibAddonMenu-2.0**, and Tamriel Trade Centre and/or
   ESO-Hub's addon (it may be listed as **LibEsoHubPrices**).
3. Untick **Master Merchant**.
4. Do you use **AwesomeGuildStore**?
   - **No, or you don't need your saved searches:** untick it. You're done.
   - **Yes, and you want to keep your saved searches and last prices:** leave it on for now. Log in with a
     character. A chat message says how many searches and prices AdvancedTrader took over. Log out, untick
     AwesomeGuildStore and log back in.

Master Merchant's sales history isn't taken over.

## Using it

**Buying.** Talk to a guild trader and the store opens on the Buy page. Pick a category or type a name.
Double-click an item to buy it; you're asked before any gold is spent. To see the trader's usual conversation
instead, hold **Shift** while you talk to them.

**Selling.** Open the guild store at a banker, or at your own guild's trader, and go to the **Sell** page. Click an
item, check the price and quantity, and list it. As always in ESO, you can only sell in the stores of guilds you
belong to.

**More options.** Right-click an item in the store window. You can preview it, link it in chat, see what others
ask for it, or open its page on TTC or ESO-Hub in your browser.

**Moving the window.** Drag it by the bar at the top.

**Where a price comes from.** AdvancedTrader uses the first of these it can find:

1. the price TTC and ESO-Hub suggest (the middle of the two, if both have one)
2. the average price the item really sold for
3. what it sold for in your own guilds (only with [the client](#the-client-optional))
4. the average price people are asking

Things you can type in chat:

| Command | What it does |
|---|---|
| `/atprice` and an item link | Shows an item's price and where it came from |
| `/athistory` | Only with the client: how far the download of missed guild sales has got |
| `/atitems` | Only with the client: how many item names are still being looked up |

## Settings

In the game, open **Settings**, **Addons**, **AdvancedTrader**. Some you may want to change:

- **Turn off TTC's and ESO-Hub's tooltips:** if tooltips get too long, this leaves only AdvancedTrader's.
- **Suggested listing price** and **Percent over or under it:** for example, always suggest 5% under the
  average so that things sell faster.
- **Guild trader price in the Value column:** untick it to see what merchants pay again.
- **Guild store:** the store window itself, whether you're asked before buying, and your saved searches as text,
  so you can take them to another computer.

## Updating and removing

**To update:** close the game, download the ZIP again, delete the `AdvancedTrader` folder in `AddOns`, and copy
the new one in as in step 3. Your settings and saved searches are kept somewhere else, so they stay.

**To remove it:**

1. If you ticked **Turn off TTC's and ESO-Hub's tooltips**, untick it first. Otherwise those tooltips stay off.
2. Close the game and delete the `AdvancedTrader` folder in `AddOns`.
3. Turn Master Merchant and AwesomeGuildStore back on if you want them.

## If something isn't right

| Problem | Try this |
|---|---|
| AdvancedTrader isn't in the Add-Ons list | Check that `AdvancedTrader.txt` is directly inside `AddOns\AdvancedTrader`, not one folder deeper. Then close the game completely and start it again. |
| The store still looks like AwesomeGuildStore | Turn AwesomeGuildStore off under Add-Ons. |
| The store still looks like the game's own | In the settings under **Guild store**, tick **Use AdvancedTrader's store window**. |
| No prices | Check that Tamriel Trade Centre or ESO-Hub's addon is turned on and that its program has downloaded prices. Some rare items have no price anywhere. |
| Prices look old | Run TTC's or ESO-Hub's program, then type `/reloadui` in chat. |
| No settings page | Install LibAddonMenu-2.0 and turn it on. |
| Another addon says LibHistoire is missing | That addon needs the real LibHistoire, so turn it back on. AdvancedTrader works next to it. |
| The store window is in the wrong place | In the settings under **Guild store**, click **Window back to its place**. |

Still stuck? [Open an issue](https://github.com/Dawn-Patrol-Gaming/advancedtrader/issues) and say what you did and
what happened.

## The client (optional)

The client is a small Windows program that runs beside the game, next to the clock. **You don't need it.** With it:

- prices also include what things sold for in your own guilds
- you can see, search and export every sale in your guilds, and which ones were yours
- it starts TTC's and ESO-Hub's programs for you when their prices are old, and each time ESO starts. Both can be
  turned off on its Options page.

It only reads the game's files. What it collects, including the account names of buyers and sellers, stays on your
computer; keep that in mind before you share an export. Item names need the game in English.

**There is no ready-made download yet.** For now it can only be built from the source code, which needs Delphi and
several components.

## For developers

- `scripts\Setup.ps1` sets up a development computer with the game closed: it moves Master Merchant,
  AwesomeGuildStore and the real LibHistoire to `AddOns_backup` beside `AddOns`, deploys the addon and the LibHistoire
  stub, and builds the client if Delphi 13 is installed. Nothing is deleted.
- `scripts\Deploy.ps1` runs the offline checks and copies the addon into `AddOns`.
- The offline tests are `scripts\test_*.lua` and `tests\test_tests.lua`; run them with LuaJIT from the repository's
  folder. `tests\test_tests.lua` needs the `addontestlog` repository beside this one, and `scripts\test_market.lua`
  needs the sites' real files (see its first lines).
- `client\build.cmd` builds the client and runs its tests. It needs Delphi 13, UniDAC, OptionsComponentv2 and
  `common_delphi_units`.
- `LibHistoireStub\` stands in for LibHistoire so that AwesomeGuildStore keeps loading without it. It downloads
  nothing. The comment at the top of its `LibHistoire.lua` has the details.

## Credits

- **Master Merchant:** the deal levels, the deal label in trader results, the deal filter and sorting for
  AwesomeGuildStore, and the deal icons come from it (BSD-3-Clause, see
  `LICENSES/MasterMerchant-BSD-3-Clause.txt`).
- **AwesomeGuildStore:** the features its store window made popular. None of its code is used.
- **Tamriel Trade Centre** and **ESO-Hub:** the prices.
- Most of the code was written with Claude, an AI assistant.

This Add-on is not created by, affiliated with or sponsored by ZeniMax Media Inc. or its affiliates. The Elder
Scrolls® and related logos are registered trademarks or trademarks of ZeniMax Media Inc. in the United States
and/or other countries. All rights reserved. You can read the full terms at
<https://account.elderscrollsonline.com/add-on-terms>.
