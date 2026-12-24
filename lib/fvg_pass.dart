library;

import 'package:shared_preferences/shared_preferences.dart';

import 'fvg_signals.dart';
import 'fvg_strategy.dart';
import 'market_data/binance_gold_candles.dart';
import 'market_data/market_data_config.dart';
import 'market_data/models.dart';
import 'market_data/swissquote_provider.dart';
import 'market_data/twelve_data_candles.dart';
import 'user_api_keys.dart';

/// One pass of Sona's FVG strategy: fetch the three timeframes, score the
/// signals already on the chart, then look for a new setup.
///
/// His strategy needs three charts, so this fetches its own bars instead of
/// reusing whichever interval the chart happens to show: 1H for direction,
/// 15m for the level, 1m for the entry. Real candles only - Twelve Data when
/// he has saved a key, otherwise the free gold feed the app already uses.
/// No AI call is involved: the conditions are price structure, so a signal
/// is either there or it is not.
class FvgPass {
  /// Minimum gap between passes. The 1m entry is found from completed 1m
  /// bars, and a signal stays findable for [kFvgMaxTapAge] after its tap,
  /// so five minutes never misses one and keeps the free feeds well inside
  /// their limits.
  static const Duration minGap = Duration(minutes: 5);

  static const String lastRunKey = 'tj_fvg_pass_last_ms';

  /// Real candles for [interval] ('1h', '15min', '1min').
  static Future<List<Candle>> defaultCandles(String interval, int limit) async {
    if (MarketDataConfig.apiKey.isNotEmpty) {
      return TwelveDataCandleService(apiKey: MarketDataConfig.apiKey)
          .fetchCandles(Instrument.xauUsd, interval: interval, limit: limit);
    }
    return BinanceGoldCandleService()
        .fetchCandles(Instrument.xauUsd, interval: interval, limit: limit);
  }

  static Future<double?> defaultPrice() async {
    try {
      final q = await SwissquoteQuoteProvider().fetchQuote(Instrument.xauUsd);
      return q.mid ?? q.bid ?? q.ask;
    } catch (_) {
      return null;
    }
  }

  /// Runs the pass. Every fetcher is injectable so tests exercise exactly
  /// the path the app and the background worker run.
  ///
  /// Returns a short human summary for logs and diagnostics.
  static Future<String> run(
    SharedPreferences prefs, {
    Future<List<Candle>> Function(String interval, int limit)? candleFetcher,
    Future<double?> Function()? priceFetcher,
    int? nowMs,
    bool force = false,
  }) async {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final last = prefs.getInt(lastRunKey) ?? 0;
    if (!force && now - last < minGap.inMilliseconds) {
      return 'FVG: waiting for the next check';
    }
    await prefs.setInt(lastRunKey, now);
    // The background worker starts in a fresh isolate where the saved API
    // keys are still empty.
    try {
      await UserApiKeys.load();
    } catch (_) {}

    final fetch = candleFetcher ?? defaultCandles;
    List<Candle> oneHour;
    List<Candle> fifteen;
    List<Candle> oneMinute;
    try {
      oneHour = await fetch('1h', 300);
      fifteen = await fetch('15min', 300);
      oneMinute = await fetch('1min', 500);
    } catch (_) {
      return 'FVG: no candle data';
    }
    // A real minimum, below the engine's own per-timeframe check, so a short
    // feed is reported as short data while a usable feed still gets the
    // engine's own explanation of which condition was missing.
    if (oneHour.length < 6 || fifteen.length < 6 || oneMinute.length < 6) {
      return 'FVG: not enough candle data';
    }

    final mgr = FvgSignalManager();
    await mgr.load(prefs);
    var changed = mgr.onOneMinute(oneMinute, now);

    final price = await (priceFetcher?.call() ?? defaultPrice());
    if (price != null && mgr.onTick(now, price)) changed = true;

    final search = findFvgSetup(
      oneHour: oneHour,
      fifteen: fifteen,
      oneMinute: oneMinute,
      nowMs: now,
    );
    var added = false;
    if (search.found && mgr.add(search.signal!)) {
      added = true;
      changed = true;
    }
    if (changed) await mgr.save(prefs);

    if (added) {
      final s = search.signal!;
      return 'FVG: new ${s.isBuy ? 'BUY' : 'SELL'} signal at '
          '${s.entry.toStringAsFixed(2)}';
    }
    final stats = mgr.todayStats(now);
    if (search.found) {
      return 'FVG: signal already counted today (${stats.$1} correct, '
          '${stats.$2} failed)';
    }
    return 'FVG: no signal - ${_reason(search.reason)} '
        '(${stats.$1} correct, ${stats.$2} failed today)';
  }

  static String _reason(FvgNoSignalReason? reason) => switch (reason) {
        FvgNoSignalReason.notEnoughData => 'not enough data',
        FvgNoSignalReason.noDirection => 'no 1H change of character',
        FvgNoSignalReason.noGap => 'no 15m gap with the 1H direction',
        FvgNoSignalReason.noEntryChoch => 'no 1m change of character',
        FvgNoSignalReason.noTap => 'waiting for the tap',
        FvgNoSignalReason.staleTap => 'the tap is too old to count',
        null => 'no setup',
      };
}
