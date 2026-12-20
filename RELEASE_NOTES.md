# Sona 1.2.50 (test build)

## Trade tab: TradingView data, Sona look (his choice 20 Dec)
- The OANDA box no longer shows TradingView's top toolbar, left drawing
  rail, legend or date-range bar. The chart is the candles on Sona's own
  surface, with the required "by TradingView" credit kept.
- A compact Indicators control sits inside the box, top-right, in Sona's
  style (EMA 9, RSI 14, MACD, Bollinger, Volume) and the fullscreen button
  stays next to it. OANDA remains the default mode.
- Sona's own chart and the signal boxes are untouched.

## Everything in 1.2.49

# Sona 1.2.49 (test build)

## No PIN, no lock, anywhere
- The app opens straight to the dashboard. There is no PIN field, no lock
  screen and no unlock attempt: the paper account is device-local, so the
  lock state was removed at the source, not hidden.
- A PIN left behind by an older build is deleted at startup instead of
  being used. Before this build it sent the app into an unlock call against
  the dead server and made the Friday bridge report Sona as locked.
- The background worker and the auto-trade cycle no longer stop when no PIN
  is stored (that gate is what kept TP/SL checks, alerts and signal boxes
  from running). The worker now reads positions from the on-device account.

## Everything in 1.2.48

# Sona 1.2.48 (test build)

## Seamless chart (approved 20 Dec)
- Sona's own chart is drawn on the app's surface colour instead of a black
  block, so it runs into the GOLD header and the timeframe row with no seam.
  This replaces the earlier "pure black chart" look.
- The OANDA chart box uses the same surface colour and a quieter grid, and
  the header, chart and timeframe row sit on the app's normal spacing. Its
  indicator options, legend, drawing toolbar and in-box fullscreen button
  are unchanged.

## Everything in 1.2.47

# Sona 1.2.47 (test build)

Carries the six open November asks on top of the current XM360 home
(FVG Signal, AI, Strategies, Alerts) and keeps the paper account, journal,
drawings, alerts and settings already on the phone.

## 1. Automatic gold BUY/SELL boxes (independent of AutoTrade/Advice)
Signal boxes no longer ride on the auto-trade cycle or the Advice button.
A free direction slot with a fresh support/resistance candidate is
qualified on its own, in the foreground chart refresh and in the
background worker, whether AutoTrade is on, paused, in cooldown, out of
daily trades or holding a position. One qualification call per 15 minutes
across every path, none while both slots are filled or no setup exists.

## 2. BTC
BTC/USDT is gone from this build; there is no market selector, no BTC
chart and no BTC signal manager. Stored records are not deleted.

## 3. Chart matches the TradingView reference
- No invented candles: a bar is only ever drawn from real provider data or
  real ticks. The "forming bar anchored at the last close" that produced
  the one huge stretched candle is gone; when no ticks exist the chart ends
  at the provider's last real bar.
- No mixing instruments: a keyless gold-token feed (PAXG) is no longer
  combined with the spot quote, which is what put a $20-30 gap and a giant
  wick between the candles and the price line.
- Gold session filter: bars outside gold's real session (Friday 21:00 UTC
  close, weekend shut, Sunday 22:00 UTC open, 21:00-22:00 UTC daily break)
  are dropped, so the chart shows the same closed days as TradingView.

## 4. Signal indicators working and resettable
Indicators can be turned on from the Trade page and the fullscreen chart
(both draw the chart without a toolbar), and the indicator menu has
**Refresh signals**: it removes the current boxes and asks once for new
ones at the current market. Chart diagnostics keep the last check and its
outcome.

## 5. TradingView chart box
The OANDA:XAUUSD box keeps TradingView's own controls: indicator options,
legend, timeframes, drawing toolbar, dark theme, pinch/drag zoom. The
fullscreen button now sits inside the box, top-right, and opens the same
chart filling the screen.

## 6. Filled records in Pending orders
A filled, cancelled or expired order leaves Pending orders at once and is
dropped from the store on load. Open positions and trade history are
separate and untouched.

## Unchanged
Paper account on the phone, PIN-free start, $10,000 demo balance, editable
balance, lot memory, slide-up order sheet, TP/SL notifications, alerts,
practice replay, strategies and backtests, AI auto-trade and Advice.
