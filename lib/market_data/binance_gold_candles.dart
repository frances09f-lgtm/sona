import 'dart:convert';

import 'package:http/http.dart' as http;

import 'market_data_provider.dart';
import 'models.dart';
import 'gold_session.dart';
import 'swissquote_provider.dart' show MarketDataException;

/// Free, no-key real gold candles: PAXG/USDT klines from Binance's public
/// market-data mirror (data-api.binance.vision). PAXG is a gold-backed
/// token (1 PAXG = 1 troy oz) that tracks spot gold closely, so its bars
/// are real traded gold prices - used only when the user has not added a
/// Twelve Data key for true XAU/USD history. Never fabricated bars.
class BinanceGoldCandleService implements HistoricalCandleService {
  final http.Client client;
  BinanceGoldCandleService({http.Client? client})
    : client = client ?? http.Client();

  @override
  String get name => 'binance-paxg';

  static String binanceInterval(String interval) => switch (interval) {
    '1min' => '1m',
    '5min' => '5m',
    '15min' => '15m',
    '30min' => '30m',
    '1h' => '1h',
    '4h' => '4h',
    '1day' => '1d',
    '1week' => '1w',
    _ => '15m',
  };

  /// Parse Binance kline rows: [openTimeMs, open, high, low, close, volume, ...]
  static List<Candle> parseKlines(Object? body) {
    if (body is! List) {
      throw MarketDataException('unexpected candle payload from binance-paxg');
    }
    final out = <Candle>[];
    for (final row in body) {
      if (row is! List || row.length < 6) continue;
      final ms = (row[0] as num?)?.toInt();
      final o = double.tryParse(row[1].toString());
      final h = double.tryParse(row[2].toString());
      final l = double.tryParse(row[3].toString());
      final c = double.tryParse(row[4].toString());
      if (ms == null || o == null || h == null || l == null || c == null) {
        continue;
      }
      out.add(
        Candle(
          time: DateTime.fromMillisecondsSinceEpoch(ms),
          open: o,
          high: h,
          low: l,
          close: c,
          volume: double.tryParse(row[5].toString()),
        ),
      );
    }
    if (out.isEmpty) {
      throw MarketDataException('zero usable candles from binance-paxg');
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  @override
  Future<List<Candle>> fetchCandles(
    Instrument instrument, {
    String interval = '15min',
    int limit = 200,
  }) async {
    final uri = Uri.https('data-api.binance.vision', '/api/v3/klines', {
      'symbol': 'PAXGUSDT',
      'interval': binanceInterval(interval),
      'limit': '${limit.clamp(1, 1000)}',
    });
    final res = await client.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw MarketDataException('HTTP ${res.statusCode} from $name');
    }
    // PAXG trades through the weekend while spot gold is closed, which made
    // Sona's chart show candles on days his TradingView chart shows as shut
    // (user reports 15 and 22 Nov 2026). Keep only bars inside gold's real
    // session; the token's own prices are otherwise left exactly as traded.
    final bars = parseKlines(jsonDecode(res.body));
    return clipToGoldSession(bars, (Candle c) => c.time);
  }
}

/// Last-resort real candles built from the live Swissquote tick stream the
/// app already polls every second. Buckets ticks into [interval] bars so
/// the chart is never blank; bars only exist where real ticks arrived.
List<Candle> buildTickCandles(List<(int, double)> ticks, String interval) {
  final barMs = switch (interval) {
    '1min' => 60000,
    '5min' => 300000,
    '15min' => 900000,
    '30min' => 1800000,
    '1h' => 3600000,
    '4h' => 14400000,
    '1day' => 86400000,
    '1week' => 604800000,
    _ => 900000,
  };
  final buckets = <int, List<double>>{};
  for (final (ms, price) in ticks) {
    if (!price.isFinite || price <= 0) continue;
    final start = ms - (ms % barMs);
    (buckets[start] ??= []).add(price);
  }
  final starts = buckets.keys.toList()..sort();
  return [
    for (final start in starts)
      Candle(
        time: DateTime.fromMillisecondsSinceEpoch(start),
        open: buckets[start]!.first,
        high: buckets[start]!.reduce((a, b) => a > b ? a : b),
        low: buckets[start]!.reduce((a, b) => a < b ? a : b),
        close: buckets[start]!.last,
      ),
  ];
}
