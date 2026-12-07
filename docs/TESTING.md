# AdvancedTrader in-game tests

Log in fresh after the first deploy (new addon folder), `/reloadui` after later deploys. Note anything
unexpected along with the exact chat output. A Lua error popup at any point is a failure; copy its
first few lines.

## Phase 1 (2026-11-15)

Before testing: Master Merchant and the real LibHistoire are moved to
`live\AddOns_backup_2026-11-15\`, and the stub is in `AddOns\LibHistoire`.

Passed 2026-11-19 on the main computer: L1, L2, P1, P2, D1, D2, D4, S1, S2, S3.

| # | Do | Expect |
|---|---|---|
| D3 | AwesomeGuildStore filters: Deal Range | Six icon buttons; picking "Good" and up hides worse and unpriced rows. **Failed 2026-11-19:** the slider shows but the buttons don't, with no Lua error logged. On hold until the AwesomeGuildStore replacement is planned, since that would replace this filter anyway |
| M1 | Open an "Item Sold" mail | No error; AwesomeGuildStore just doesn't show the matched sale. Needs a sale to happen first |
