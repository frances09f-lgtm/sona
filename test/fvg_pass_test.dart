import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/fvg_pass.dart';
import 'package:sona/fvg_signals.dart';
import 'package:sona/market_data/models.dart';

/// One FVG pass: fetch the three timeframes, score what is on the chart,
/// look for a new setup. Real candle data is injected, so no network.

DateTime t(int h, int m) => DateTime.utc(2026, 12, 22, h, m);

Candle bar(DateTime at, double o, double h, double l, double c) =>
    Candle(time: at, open: o, high: h, low: l, close: c);

List<Candle> oneHour({bool up = true}) {
  const highs = [
    3600.0, 3601.0, 3610.0, 3602.0, 3601.0, 3603.0, 3604.0, 3605.0, 3612.0,
  ];
  const closes = [
    3599.0, 3600.0, 3609.0, 3601.0, 3600.0, 3603.0, 3604.0, 3611.0, 3611.5,
  ];
  final bars = [
    for (var i = 0; i < highs.length; i++)
      bar(t(i, 0), closes[i] - 1, highs[i], closes[i] - 2, closes[i]),
  ];
  if (up) return bars;
  return [
    ...bars.sublist(0, 7),
    bar(t(7, 0), 3603.0, 3604.0, 3589.0, 3590.0),
    bar(t(8, 0), 3590.0, 3592.0, 3588.0, 3591.0),
  ];
}

List<Candle> fifteen() {
  const rows = <List<double>>[
    [3602.0, 3605.0, 3600.0, 3602.0],
    [3604.0, 3606.0, 3601.0, 3604.0],
    [3606.0, 3608.0, 3603.0, 3606.0],
    [3607.0, 3609.0, 3604.0, 3607.0],
    [3608.0, 3610.0, 3605.0, 3608.0],
    [3610.5, 3614.5, 3610.2, 3614.2],
    [3616.0, 3617.0, 3614.0, 3616.0],
    [3616.5, 3618.0, 3614.6, 3617.0],
    [3617.0, 3619.0, 3614.8, 3618.0],
  ];
  return [
    for (var i = 0; i < rows.length; i++)
      bar(
        t(6, 0).add(Duration(minutes: 15 * i)),
        rows[i][0],
        rows[i][1],
        rows[i][2],
        rows[i][3],
      ),
  ];
}

List<Candle> oneMinute() {
  const rows = <List<double>>[
    [3615.0, 3616.0, 3614.6, 3615.0],
    [3615.5, 3616.4, 3614.8, 3615.5],
    [3616.0, 3617.5, 3615.0, 3616.0],
    [3615.4, 3616.5, 3614.9, 3615.4],
    [3615.8, 3616.2, 3614.8, 3615.8],
    [3616.0, 3618.0, 3615.6, 3617.9],
    [3616.0, 3617.6, 3615.0, 3616.0],
    [3616.2, 3616.2, 3613.6, 3615.0],
    [3614.6, 3615.2, 3614.6, 3614.8],
  ];
  return [
    for (var i = 0; i < rows.length; i++)
      bar(t(8, i), rows[i][0], rows[i][1], rows[i][2], rows[i][3]),
  ];
}

Future<List<Candle>> Function(String, int) fetcher({
  bool up = true,
  List<Candle>? minuteBars,
}) {
  return (String interval, int limit) async => switch (interval) {
        '1h' => oneHour(up: up),
        '15min' => fifteen(),
        '1m' || '1min' => minuteBars ?? oneMinute(),
        _ => <Candle>[],
      };
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('all three timeframes agree: one signal, saved for the chart', () async {
    final prefs = await SharedPreferences.getInstance();
    final summary = await FvgPass.run(
      prefs,
      candleFetcher: fetcher(),
      priceFetcher: () async => 3616.0,
      nowMs: t(8, 12).millisecondsSinceEpoch,
    );
    expect(summary, contains('new BUY signal'));

    final mgr = FvgSignalManager();
    await mgr.load(prefs);
    expect(mgr.records, hasLength(1));
    final s = mgr.records.single.signal;
    expect(s.isBuy, isTrue);
    expect(s.entry, closeTo(3614.0, 1e-9));
    expect(s.rewardMultiple, closeTo(2.0, 1e-9));
    expect(
      s.tappedAt.millisecondsSinceEpoch,
      t(8, 7).millisecondsSinceEpoch,
      reason: 'the signal is stamped at the tap candle',
    );
  });

  test('a second pass never counts the same signal twice', () async {
    final prefs = await SharedPreferences.getInstance();
    await FvgPass.run(
      prefs,
      candleFetcher: fetcher(),
      priceFetcher: () async => 3616.0,
      nowMs: t(8, 12).millisecondsSinceEpoch,
    );
    final again = await FvgPass.run(
      prefs,
      candleFetcher: fetcher(),
      priceFetcher: () async => 3616.0,
      nowMs: t(8, 14).millisecondsSinceEpoch,
      force: true,
    );
    expect(again, contains('already counted'));
    final mgr = FvgSignalManager();
    await mgr.load(prefs);
    expect(mgr.records, hasLength(1));
  });

  test('a 1H direction against the gap gives no signal', () async {
    final prefs = await SharedPreferences.getInstance();
    final summary = await FvgPass.run(
      prefs,
      candleFetcher: fetcher(up: false),
      priceFetcher: () async => 3616.0,
      nowMs: t(8, 12).millisecondsSinceEpoch,
    );
    expect(summary, contains('no signal'));
    expect(summary, contains('15m gap'));
    final mgr = FvgSignalManager();
    await mgr.load(prefs);
    expect(mgr.records, isEmpty);
  });

  test('passes are throttled, so a chart refresh cannot hammer the feed',
      () async {
    final prefs = await SharedPreferences.getInstance();
    await FvgPass.run(
      prefs,
      candleFetcher: fetcher(),
      priceFetcher: () async => 3616.0,
      nowMs: t(8, 12).millisecondsSinceEpoch,
    );
    final second = await FvgPass.run(
      prefs,
      candleFetcher: fetcher(),
      priceFetcher: () async => 3616.0,
      nowMs: t(8, 13).millisecondsSinceEpoch,
    );
    expect(second, contains('waiting'));
  });

  test('no candle data is reported, not faked', () async {
    final prefs = await SharedPreferences.getInstance();
    final summary = await FvgPass.run(
      prefs,
      candleFetcher: (String interval, int limit) async => <Candle>[],
      priceFetcher: () async => 3616.0,
      nowMs: t(8, 12).millisecondsSinceEpoch,
    );
    expect(summary, contains('not enough candle data'));
  });
}
