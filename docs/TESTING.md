# AdvancedTrader in-game tests

Log in fresh after the first deploy (new addon folder), `/reloadui` after later deploys. Note anything
unexpected along with the exact chat output. A Lua error popup at any point is a failure; copy its
first few lines.

## Phase 1 (2026-11-15)

Before testing: Master Merchant and the real LibHistoire are moved to
`live\AddOns_backup_2026-11-15\`, and the stub is in `AddOns\LibHistoire`.

| # | Do | Expect |
|---|---|---|
| L1 | Log in | No Lua error. In the addon list: AdvancedTrader, LibHistoire (AdvancedTrader stub), AwesomeGuildStore, Tamriel Trade Centre, LibEsoHubPrices, WritCrafter all enabled; Master Merchant gone |
| L2 | Open Guild → History (PerfectPixel restyles LibHistoire's window here) | No Lua error |
| P1 | Shift-click a common item (e.g. a crafting material) into chat, then `/atprice <link>` | Blended price with sale counts; TTC and ESO-Hub lines match their tooltips for that item |
| P2 | `/atprice` with an item neither site knows | `no TTC or ESO-Hub price` |
| D1 | Search a guild trader | Most rows show a coloured margin % under the time left; red = overpriced, gold = buy it |
| D2 | Settings → AdvancedTrader → Show profit instead of margin, search again | Rows show gold amounts instead |
| D3 | AwesomeGuildStore filters: Deal Range | Six icon buttons; picking "Good" and up hides worse and unpriced rows |
| D4 | AwesomeGuildStore sort: Deal Percent, toggle direction | Results reorder by margin, both directions |
| S1 | Sell tab: pick an item you've never listed | Unit price starts at the blended price (`/atprice` number), not vendor x3 |
| S2 | Sell tab: pick an item you've listed before | Unit price is your last listed price, as before |
| S3 | Sell tab: a master writ | AwesomeGuildStore's own behaviour (not changed) |
| M1 | Open an "Item Sold" mail | No error; AwesomeGuildStore just doesn't show the matched sale |
