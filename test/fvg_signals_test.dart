import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/fvg_signals.dart';
import 'package:sona/fvg_strategy.dart';
import 'package:sona/market_data/models.dart';

/// The FVG counter: what counts as correct, what counts as failed, and what
/// is recorded but never counted.

DateTime t(int h, int m) => DateTime.utc(2026, 12, 22, h, m);

Candle bar(int h, int m, double o, double hh, double l, double c) =>
    Candle(time: t(h, m), open: o, high: hh, low: l, close: c);

/// A sell signal: gap 3,605.20 - 3,608.00, entry at the tapped edge, stop
/// just above the gap, target two stops away.
FvgSignal sellSignal() {
  final zone = FvgZone(
    direction: FvgDirection.bearish,
    bottom: 3605.2,
    top: 3608.0,
    formedAtIndex: 10,
    formedAt: t(4, 0),
  );
  return signalForZone(zone, t(4, 34));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a signal is recorded once and only one is live at a time', () {
    final mgr = FvgSignalManager();
    final s = sellSignal();
    expect(mgr.add(s), isTrue);
    expect(mgr.liveRecords, hasLength(1));
    // The same tap can never be counted twice.
    expect(mgr.add(s), isFalse);
    expect(mgr.alreadyTracked(s), isTrue);
    // A different setup while one is open waits its turn.
    final other = signalForZone(
      FvgZone(
        direction: FvgDirection.bearish,
        bottom: 3640.0,
        top: 3642.0,
        formedAtIndex: 12,
        formedAt: t(5, 0),
      ),
      t(5, 10),
    );
    expect(mgr.add(other), isFalse);
    expect(mgr.liveRecords, hasLength(1));
  });

  test('the target counts correct, the stop counts failed', () {
    final mgr = FvgSignalManager();
    final s = sellSignal();
    mgr.add(s);
    // Price falls to the 1:2 target.
    expect(
      mgr.onOneMinute(
        [bar(4, 40, 3605.0, 3605.4, 3598.9, 3599.2)],
        t(4, 45).millisecondsSinceEpoch,
      ),
      isTrue,
    );
    expect(mgr.records.single.outcome, FvgOutcome.correct);
    expect(mgr.todayStats(t(4, 45).millisecondsSinceEpoch), (1, 0));

    final losing = FvgSignalManager();
    losing.add(sellSignal());
    losing.onOneMinute(
      [bar(4, 40, 3605.0, 3608.5, 3604.8, 3608.2)],
      t(4, 45).millisecondsSinceEpoch,
    );
    expect(losing.records.single.outcome, FvgOutcome.failed);
    expect(losing.todayStats(t(4, 45).millisecondsSinceEpoch), (0, 1));
  });

  test('unclear and expired are recorded but never counted', () {
    final mgr = FvgSignalManager();
    mgr.add(sellSignal());
    // One bar reaches both the stop and the target: the order is unprovable.
    mgr.onOneMinute(
      [bar(4, 40, 3605.0, 3609.0, 3598.5, 3600.0)],
      t(4, 45).millisecondsSinceEpoch,
    );
    expect(mgr.records.single.outcome, FvgOutcome.unclear);
    expect(mgr.todayStats(t(4, 45).millisecondsSinceEpoch), (0, 0));

    final late = FvgSignalManager();
    late.add(sellSignal());
    // Nothing happens for four hours: expired, not a failure.
    late.onOneMinute(
      [bar(8, 40, 3606.0, 3606.4, 3605.6, 3606.0)],
      t(8, 45).millisecondsSinceEpoch,
    );
    expect(late.records.single.outcome, FvgOutcome.expired);
    expect(late.todayStats(t(8, 45).millisecondsSinceEpoch), (0, 0));
  });

  test('the count follows the IST day the signal was decided', () {
    final mgr = FvgSignalManager();
    mgr.add(sellSignal());
    mgr.onOneMinute(
      [bar(4, 40, 3605.0, 3605.4, 3598.9, 3599.2)],
      t(4, 45).millisecondsSinceEpoch,
    );
    // 04:45 UTC is 10:15 IST the same day.
    expect(mgr.todayStats(t(5, 0).millisecondsSinceEpoch), (1, 0));
    // The next IST day starts empty.
    final nextIstDay = t(4, 45).add(const Duration(hours: 24));
    expect(mgr.todayStats(nextIstDay.millisecondsSinceEpoch), (0, 0));
  });

  test('refresh clears a live signal and it never counts', () {
    final mgr = FvgSignalManager();
    mgr.add(sellSignal());
    expect(mgr.clearLive(t(4, 40).millisecondsSinceEpoch), isTrue);
    expect(mgr.liveRecords, isEmpty);
    expect(mgr.todayStats(t(4, 45).millisecondsSinceEpoch), (0, 0));
    expect(mgr.records.single.manualClear, isTrue);
  });

  test('history survives a save and load', () async {
    final prefs = await SharedPreferences.getInstance();
    final mgr = FvgSignalManager();
    mgr.add(sellSignal());
    await mgr.save(prefs);

    final reloaded = FvgSignalManager();
    await reloaded.load(prefs);
    expect(reloaded.records, hasLength(1));
    final r = reloaded.records.single;
    expect(r.signal.entry, closeTo(3605.2, 1e-9));
    expect(r.signal.stopLoss, closeTo(3608.28, 1e-9));
    expect(r.signal.takeProfit, closeTo(3599.04, 1e-9));
    expect(r.live, isTrue);
    expect(reloaded.alreadyTracked(sellSignal()), isTrue);
  });
}
