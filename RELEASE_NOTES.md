# Sona 1.2.15

XM360-style redesign (approved by Frances, 17 Dec 2026).

## New look
- Bottom tabs are now Home / Markets / Trade / Portfolio / More.
- Home: gradient paper-account card with Manage / Add Funds, circular
  shortcuts (FVG Signal, AI, Strategies, Alerts), FVG promo, Portfolio card.
- Markets: balance pill, Gold / My Watchlist / Sessions pills, live
  GOLD / bid / ask / spread rows and the sessions strip.
- Trade: balance pill, gold coin header, pink-red SELL / green BUY
  gradient buttons with the spread pill between them.
- Portfolio is now "Trades": Open Positions / Pending Orders / History
  pills (pending orders can be cancelled there), XM empty state.
- More: purple FVG promo, Popular / Rewards / Tools / Education pills,
  tile grid with black icon squares, and the full AI tab inside More
  (chart advice, auto-trade, Think now, API settings, AI log).
- Stats, Add trade, Strategies, Learn and Settings remain reachable
  from Home shortcuts and More tiles.
- FVG strategy engine (bigger gaps, retest + close confirmation, SL
  beyond the zone, TP at next level) added as library + tests.

## Unchanged
- Paper trading only. No trading logic, data providers, order flow,
  auto-trade, API keys or journal behaviour changed.

# Sona 1.2.13

This build carries both lines of work: the Instinct branch
(feature/technical-summary-gauge) and the 1.2.12 stop loss / take profit fix
from main. Install it over 1.2.11 (Instinct test build) or 1.2.12.

## New (from the Instinct branch)
- Technical summary gauge on the AI tab: a buy/sell rating from moving
  averages and oscillators, shown as a gauge with the vote counts, forming vs
  completed candle labels, and the data provider's error text when quotes are
  missing.
- Flat-market fix: tiny EMA float drift no longer votes "sell".

## Fixed (from 1.2.12)
- Stop loss and take profit on trades Sona places itself (AI auto-trade and a
  sure Advice trade) are sized from the 15-minute ATR: stop 1.2x ATR(14),
  never more than 0.5% of price (and never less than 0.02% when the ATR reads
  near zero), take profit 1.5x the stop. Gold at 4,038 with an $8 ATR: SL
  $9.60 away, TP $14.40 away (was $24 / $36).
- Settings > Stop loss & take profit lets you change the mode, ATR multiple,
  fallback %, max stop % and reward:risk.

## Unchanged
- Paper trading only. Manual orders keep the TP/SL you type. Open positions
  keep their existing TP/SL.

## Includes all of 1.2.12

# Sona 1.2.12

## Fixed
- Stop loss and take profit on trades Sona places itself (AI auto-trade and a
  sure Advice trade) were far too wide. The old rule forced every stop to at
  least 0.3% of price and used 0.6% by default: on gold at 4,038 that is a
  $12-24 stop and an $18-36+ target, 2-4x a 15-minute ATR. Now the stop is
  1.2x the 15-minute ATR(14), never more than 0.5% of price, and the target is
  1.5x the stop. Gold at 4,038 with a $8 ATR: SL $9.60 away, TP $14.40 away.
- A tighter stop the AI places just past a chart level is kept (when it is at
  least half an ATR away); a wider AI stop never widens the trade. The AI's
  own target is replaced by your reward:risk.
- Buy: SL below entry, TP above. Sell: SL above, TP below. Prices are rounded
  to the 0.01 gold tick.

## New
- Settings > Stop loss & take profit: choose ATR-based or % of price, the ATR
  multiple, the fallback %, the maximum stop % and the reward:risk, with a live
  gold example. The AI card shows the rule in use.

## Unchanged
- Paper trading only. Manual orders keep the TP/SL you type. Open positions
  keep their existing TP/SL (edit or close them yourself if you want the new
  distances).

## Includes all of 1.2.10

# Sona 1.2.10

## Fixed
- Risk-based order sizing now floors to the supported 1 oz (0.01-lot) step, so the displayed order size stays within the selected stop-risk budget. Budgets below the 1 oz minimum are rejected.

## Includes all of 1.2.9

## New
- Backtest results now show two more numbers: profit factor (gross winning
  points / gross losing points, shown as a dash when there are no losses
  instead of an invented "Infinity") and max drawdown (the deepest
  peak-to-trough drop of the running points total). Both come from the same
  simulated trades already shown; the backtest is still display-only and
  never touches the paper account.

## Includes all of 1.2.8
- Trade from Friday with confirmation; honest update-check failures; daily
  and weekly chart fixes.

# Sona 1.2.8

## New
- Trade from Friday: say or type "buy gold 0.1 lot", "sell 0.05 lot SL 4150
  TP 4080" or "close my trade" in Friday (v1.0.161+). Friday shows a
  confirmation; after you confirm, Sona opens briefly, places or closes the
  PAPER trade itself with your PIN session and all its usual checks (live
  price, market hours, daily limits, margin, TP/SL sides), then hands the
  screen back to Friday with the fill or the exact reason it refused.
- Only Friday can send orders to Sona (checked by app identity), one at a
  time, and each order runs once: an order older than 60 seconds is refused.
  Friday never gets your PIN. Paper trading only - no broker, no real money.

# Sona 1.2.7

## Fixed
- "Check for updates" no longer claims Sona is up to date when the check
  itself failed, for example without internet or on a rate limit. It now
  says the check could not be completed and to try again.

# Sona 1.2.6

## Fixed
- Day, week, 3-month and 1-year charts showed "zero usable candles" instead of
  a chart. Twelve Data sends daily and weekly bars as plain dates, and the app
  dropped them. All 14 timeframe and range views now verified against the real
  feed.

# Sona 1.2.5

## Fixed
- Chart time axis: labels no longer repeat the same bare date ("10/6 10/6 10/6")
  across multi-day views. The axis now shows clock times within a day and the
  date only where the day rolls over, on both the trade chart and the
  fullscreen chart editor.

- Test harness now runs Bar Replay through the same candle-slicing path the
  phone uses, so replay regressions cannot hide behind test-only data feeds.
  Verified replay start snap, stepping, and the last-price line tracking the
  replay price.
