# Replace MasterMerchant + LibHistoire with a small crowd-price addon

## Context
LibHistoire resets every sales-history range on each load (upstream bug at
`LibHistoire/guildHistoryCache/GuildHistoryCacheCategory.lua:68`), so MasterMerchant's
guild-sales database has holes, and the whole stack (LibHistoire + MasterMerchant +
LibGuildStore + ~8 MB of GS data) is slow. The only features needed are:

1. average pricing  2. TTC prices  3. ESO-Hub prices  4. good-deal rating on trader
search results  5. price suggestion when listing — plus AwesomeGuildStore's trader UI.

2 and 3 already come from **TamrielTradeCentre** (`PriceTableNA.lua`, updated by the TTC
Client app) and **LibEsoHubPrices** (`PriceDataNA*.lua`, updated by ESO-Hub). Neither
needs guild history. Decision (user): use **crowd data now** (blend of TTC and ESO-Hub
*sale* averages); own-guild averages via a Delphi pipeline is a **later phase**.

So: build one small addon, **AdvancedTrader**, that provides 1/4/5 from TTC + ESO-Hub data,
replace LibHistoire with a stub that only keeps AwesomeGuildStore loading, and remove MasterMerchant.

## Repository and deploy (same conventions as `D:\Projects\Dawn-Patrol-Gaming\WritCrafter`)
Repo: `D:\Projects\Dawn-Patrol-Gaming\advancedtrader` (empty, branch `main`, remote
`Dawn-Patrol-Gaming/advancedtrader`). Repo root = addon root:
- `AdvancedTrader.addon` — ZOS disclaimer header, `## Title: AdvancedTrader`, author/APIVersion as in `WritCrafter.addon`, `## AddOnVersion: 100`, `## OptionalDependsOn: TamrielTradeCentre LibEsoHubPrices AwesomeGuildStore LibAddonMenu-2.0 LibDebugLogger`, `## SavedVariables: AdvancedTraderVars`.
- `Price.lua`, `Deal.lua`, `AGS.lua`, `Suggest.lua`, `Settings.lua` (LAM panel: deal display margin/profit, enable pre-fill), `Main.lua` (init on `EVENT_ADD_ON_LOADED`).
- `LibHistoireStub/` — the stub addon (own `LibHistoire.addon` + `LibHistoire.lua`); not part of AdvancedTrader's files.
- `scripts/` — adapt WritCrafter's `check.lua` (allowed globals `AdvancedTrader`; checks `LibHistoireStub/` separately with `LibHistoire` allowed), `check_lua.py`, and `Deploy.ps1` (runs both checks, robocopy-mirrors the repo to `AddOns\AdvancedTrader` excluding `.git docs scripts LibHistoireStub`, and mirrors `LibHistoireStub` to `AddOns\LibHistoire` **only if that folder is missing or already the stub** — it refuses to overwrite the real library).
- `docs/PLAN.md` (this plan), `docs/TESTING.md` (the verification table below), `README.md`, `.gitignore`.
- No commits by Claude: the user commits by hand.

## Phase 1 — AdvancedTrader addon

**`Price.lua` — reference price (`AdvancedTrader.GetReferencePrice(itemLink)` → price, sampleCount, sourcesText)**
- TTC: `TamrielTradeCentrePrice:GetPriceInfo(itemLink)` → `.SaleAvg`/`.SaleEntryCount`, fallback `.Avg`/`.EntryCount` (`TamrielTradeCentre/TamrielTradeCentrePrice.lua:22`).
- ESO-Hub: `LibEsoHubPrices.GetItemPriceData(itemLink)` → `.averageSales`/`.numberOfSales`, fallback `.averageListing`/`.numberOfListings` (`LibEsoHubPrices/LibEsoHubPrices.lua:241`).
- Blend = count-weighted mean of the sale averages; if neither source has sales, the same over listing averages; nil if nothing. Cache per itemLink for the session.

**`Deal.lua` — deal rating (needs #4)**
- Port `MasterMerchant.DealCalculator` tiers (`MasterMerchant/MasterMerchant_DealCalc.lua:40`) and the 0–5 deal levels (`MasterMerchant_Namespace_Init.lua:100`) as local constants; `salesCount` = blended sample count. Cache like `MasterMerchant.GetDealInformation` (`MasterMerchant.lua:3200`).
- Row label: copy MM's `initBuyingAdvice`/`AddBuyingAdvice` hook on `TRADING_HOUSE.searchResultsList.dataTypes[1].setupCallback` (`MasterMerchant.lua:2117-2177`), using `result.itemUniqueId` when AwesomeGuildStore is loaded; show margin % coloured by deal level (setting: show profit gold instead).

**`AGS.lua` — deal filter + sort inside AwesomeGuildStore**
- Port `MasterMerchant/AGS_Integration/` (AGS_Setup, DealFilter, DealFilterFragment, SortOrderDealPercent; ~285 lines), swapping `MasterMerchant.GetDealInformation` for ours and dropping the MM settings refs. Keep AGS's reserved ids `FILTER_ID.MASTER_MERCHANT_DEAL_FILTER/SELECTOR` (`AwesomeGuildStore/data/FilterIds.lua:62`) since MM will be gone.

**`Suggest.lua` — listing price (needs #5)**
- `SecurePostHook(AwesomeGuildStore.class.SellTabWrapper, "SetPendingItem", ...)` (`AwesomeGuildStore/pc/wrappers/SellTabWrapper.lua:683`). If AGS has no `lastSoldPricePerUnit` for the item (it would otherwise fall back to vendor price ×3 because MM is absent), widen `ppuSlider` min/max and call `self:SetUnitPrice(ref)` (divide by voucher count for master writs, as line 708 does).

**#1 average pricing** is already shown in TTC's and ESO-Hub's own tooltips; optionally add a one-line "Blend: X (n sales)" tooltip later — not in phase 1.

## Phase 1 — LibHistoire stub (replaces `AddOns/LibHistoire/`)
AwesomeGuildStore hard-requires `LibHistoire>=1085`; it only uses it to match sold-item mails
(`AwesomeGuildStore/history/GuildHistoryHelper.lua:48`) and `IsGuildHistorySystemDisabled`
(`history/MailBox.lua:131`). Stub (`LibHistoire.addon` with `AddOnVersion: 9999`, `IsLibrary: true`, one Lua file, ~40 lines):
- `IsReady`→true, `OnReady(cb)`→call now, `IsGuildHistorySystemDisabled`→false, `callback` table with the same keys, `RegisterCallback`/`UnregisterCallback` no-ops.
- `CreateGuildHistoryProcessor` returns an object whose `StartIteratingTimeRange`/`StartStreaming`/`Start` return false (AGS then rejects its promise cleanly instead of erroring on nil).
- `CreateGuildHistoryListener` → nil (EsoTradingHub already handles nil).
- Side effect: TTC sees `LibHistoire` and skips its own history requests — only reduces what TTC uploads, not its prices.

## Phase 1 — removals (move, don't delete)
Move to `live/AddOns_backup_2026-11-15/` (must be **outside** `AddOns/`, since ESO loads nested addon folders): `AddOns/MasterMerchant/` (includes LibGuildStore, GS00–17Data, LibExecutionQueue) and the original `AddOns/LibHistoire/`.
Keep: LibPrice (WritCrafter/LibAlchemy need it; works without MM), EsoTradingHub, TTC, LibEsoHubPrices, AGS. MM is only optional for CraftStore, IIfA, LootLog, AutoCategory, LibSets, HarvestMap, WritCrafter — they fall back.
Leave SavedVariables files alone (GS*.lua etc. just stop loading). Note: an addon manager (Minion) may try to reinstall MasterMerchant/LibHistoire — untrack them there.

## Phase 1 status (2026-11-19)
Installed and tested on the main computer: everything passes except **D3** (the Deal Range filter's icon buttons don't draw; the slider does, and no Lua error is logged), and M1 still needs an "Item Sold" mail. D3 is on hold: AwesomeGuildStore is to be replaced too, which would replace this filter.

## AwesomeGuildStore replacement (later, decided 2026-11-19)
Not folded into phase 1. AGS is about 130 Lua files / 24k lines and hooks the game's trading house UI, the kind of UI objects that break on game updates, so replacing it means owning that maintenance. Gains: no LibHistoire stub, ~10 fewer libraries, and our own deal filter/sort plus WritCrafter's cost-per-voucher filter without borrowed AGS filter IDs. First step when it starts: list everything AGS does and mark each feature Keep / Later / Skip with the user (as done for WritCrafter), then size it; if what's kept is small it can live inside AdvancedTrader.

## Phase 2 (later) — own-guild averages via Delphi
Delphi app reads `live/GuildHistory/<...>_<guildId>.dat` (uncompressed big-endian: range table, then events with event ids, timestamps, plain account names; item encoding still to reverse-engineer), stores sales in SQLite with per-guild last-event-id bookmarks, and writes `AddOns/AdvancedTraderData/GuildPrices.lua`; `Price.lua` adds it as a third blend source. A tiny in-game requester (could live in the LibHistoire stub) keeps the trader category gapless. Plan separately once phase 1 is in use.

## Verification
1. `/reloadui` with LibDebugLogger: no Lua errors; no MasterMerchant/LibHistoire lines; AGS, TTC, ESO-Hub, WritCrafter load.
2. `/script d(AdvancedTrader.GetReferencePrice("<link from bag>"))` matches a hand blend of TTC + ESO-Hub tooltip numbers.
3. Guild trader search (AGS): every priced row shows a coloured margin %; AGS deal filter and "deal %" sort appear and work.
4. AGS sell tab: dragging an item never sold before pre-fills the blend price; a previously-sold item keeps AGS's last price.
5. Open a "item sold" mail: no error, AGS just shows no matched sale.
6. Load time: compare login time before/after (MM's 8 MB SV no longer parsed).
Rollback: move the two folders back from `AddOns_backup_2026-11-15/`, delete `AddOns/AdvancedTrader/` and the stub `AddOns/LibHistoire/`.
