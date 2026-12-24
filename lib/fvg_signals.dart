library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'fvg_strategy.dart';
import 'market_data/models.dart';
import 'signal_zones.dart' show istDay;

/// Stored FVG signal history for Sona's own FVG strategy.
///
/// Counting rule (shown in the app, same shape as the app's other signal
/// counter):
///   * CORRECT - price reached the 1:2 target before the stop.
///   * FAILED - price reached the stop before the target.
///   * UNCLEAR - one candle reached both, so the order cannot be proven;
///     recorded but not counted either way.
///   * EXPIRED - neither was reached within 4 hours of the tap; recorded,
///     not counted.
/// Each signal counts once, on the IST day it was decided, and a decided
/// record is never edited afterwards. The app shows only what it counted -
/// there is no claimed win rate anywhere.
class FvgRecord {
  final FvgSignal signal;
  final FvgOutcome outcome;
  final int? decidedAtMs;
  final int evaluatedUpToMs;

  /// True when the user cleared it with "Refresh signals": it is off the
  /// chart and never counts.
  final bool manualClear;

  const FvgRecord({
    required this.signal,
    required this.outcome,
    required this.evaluatedUpToMs,
    this.decidedAtMs,
    this.manualClear = false,
  });

  String get id => idFor(signal);

  static String idFor(FvgSignal s) =>
      'fvg_${s.tappedAtMs}_${s.zone.bottom.toStringAsFixed(2)}_'
      '${s.zone.top.toStringAsFixed(2)}';

  bool get live => outcome == FvgOutcome.live;
  bool get decided => outcome != FvgOutcome.live;
  bool get countsCorrect => outcome == FvgOutcome.correct;
  bool get countsFailed => outcome == FvgOutcome.failed;

  FvgRecord copyWith({
    FvgOutcome? outcome,
    int? decidedAtMs,
    int? evaluatedUpToMs,
    bool? manualClear,
  }) =>
      FvgRecord(
        signal: signal,
        outcome: outcome ?? this.outcome,
        decidedAtMs: decidedAtMs ?? this.decidedAtMs,
        evaluatedUpToMs: evaluatedUpToMs ?? this.evaluatedUpToMs,
        manualClear: manualClear ?? this.manualClear,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'isBuy': signal.isBuy,
        'entry': signal.entry,
        'stop': signal.stopLoss,
        'target': signal.takeProfit,
        'tappedAtMs': signal.tappedAtMs,
        'zoneBottom': signal.zone.bottom,
        'zoneTop': signal.zone.top,
        'zoneFormedAtMs': signal.zone.formedAt.millisecondsSinceEpoch,
        'outcome': outcome.name,
        'decidedAtMs': decidedAtMs,
        'evaluatedUpToMs': evaluatedUpToMs,
        if (manualClear) 'manualClear': true,
      };

  static FvgRecord? fromJson(Map<String, dynamic> j) {
    final entry = (j['entry'] as num?)?.toDouble();
    final stop = (j['stop'] as num?)?.toDouble();
    final target = (j['target'] as num?)?.toDouble();
    final bottom = (j['zoneBottom'] as num?)?.toDouble();
    final top = (j['zoneTop'] as num?)?.toDouble();
    final tapped = (j['tappedAtMs'] as num?)?.toInt();
    final formed = (j['zoneFormedAtMs'] as num?)?.toInt();
    final outcomeName = j['outcome']?.toString();
    final outcome = FvgOutcome.values
        .where((o) => o.name == outcomeName)
        .firstOrNull;
    if (entry == null ||
        stop == null ||
        target == null ||
        bottom == null ||
        top == null ||
        tapped == null ||
        formed == null ||
        outcome == null) {
      return null;
    }
    final isBuy = j['isBuy'] == true;
    return FvgRecord(
      signal: FvgSignal(
        zone: FvgZone(
          direction: isBuy ? FvgDirection.bullish : FvgDirection.bearish,
          bottom: bottom,
          top: top,
          formedAtIndex: 0,
          formedAt: DateTime.fromMillisecondsSinceEpoch(formed, isUtc: true),
        ),
        isBuy: isBuy,
        entry: entry,
        stopLoss: stop,
        takeProfit: target,
        tappedAt: DateTime.fromMillisecondsSinceEpoch(tapped, isUtc: true),
      ),
      outcome: outcome,
      decidedAtMs: (j['decidedAtMs'] as num?)?.toInt(),
      evaluatedUpToMs: (j['evaluatedUpToMs'] as num?)?.toInt() ?? tapped,
      manualClear: j['manualClear'] == true,
    );
  }
}

/// Holds the FVG signal history, scores it, and persists it on the device
/// next to the other signal records.
class FvgSignalManager {
  static const String defaultPrefsKey = 'sona_fvg_signals_v1';

  final String prefsKey;
  FvgSignalManager({this.prefsKey = defaultPrefsKey});

  final List<FvgRecord> records = [];

  /// Signals drawn on the chart right now.
  List<FvgRecord> get liveRecords =>
      records.where((r) => r.live && !r.manualClear).toList(growable: false);

  /// True while a signal is still open: one at a time keeps the chart and
  /// the count honest (no stacking of overlapping setups).
  bool get hasLive => liveRecords.isNotEmpty;

  /// (correct, failed) decided on the IST day containing [nowMs].
  (int, int) todayStats(int nowMs) {
    final today = istDay(nowMs);
    var correct = 0;
    var failed = 0;
    for (final r in records) {
      final at = r.decidedAtMs;
      if (at == null || istDay(at) != today) continue;
      if (r.manualClear) continue;
      if (r.countsCorrect) correct++;
      if (r.countsFailed) failed++;
    }
    return (correct, failed);
  }

  /// Show the counter while there is something to report: a live signal or
  /// an outcome counted today.
  bool hasAnythingToday(int nowMs) {
    if (liveRecords.isNotEmpty) return true;
    final s = todayStats(nowMs);
    return s.$1 > 0 || s.$2 > 0;
  }

  /// True when this exact setup was already recorded, decided or not, so a
  /// refresh can never count the same tap twice.
  bool alreadyTracked(FvgSignal signal) {
    final id = FvgRecord.idFor(signal);
    return records.any((r) => r.id == id);
  }

  /// Adds [signal] as a live record. Returns false when it is a duplicate or
  /// when another signal is already open.
  bool add(FvgSignal signal) {
    if (alreadyTracked(signal)) return false;
    if (hasLive) return false;
    records.add(FvgRecord(
      signal: signal,
      outcome: FvgOutcome.live,
      // One millisecond before the tap, so the entry bar itself is scored on
      // the next pass: a stop reached inside it is a real failure.
      evaluatedUpToMs: signal.tappedAtMs - 1,
    ));
    return true;
  }

  /// Scores live records against fresh 1m candles. Completed bars only: a
  /// bar whose close time is still in the future is forming.
  bool onOneMinute(List<Candle> oneMinute, int nowMs) {
    if (oneMinute.isEmpty) return false;
    final spanMs = oneMinute.length > 1
        ? (oneMinute[1].time.millisecondsSinceEpoch -
                oneMinute[0].time.millisecondsSinceEpoch)
                .abs()
        : 60 * 1000;
    var changed = false;
    for (var i = 0; i < records.length; i++) {
      final r = records[i];
      if (!r.live) continue;
      final fresh = oneMinute
          .where((c) =>
              c.time.millisecondsSinceEpoch > r.evaluatedUpToMs &&
              c.time.millisecondsSinceEpoch + spanMs <= nowMs)
          .toList();
      if (fresh.isEmpty) continue;
      final outcome = evaluateFvgSignal(
        r.signal,
        fresh,
        current: r.outcome,
      );
      final lastMs = fresh.last.time.millisecondsSinceEpoch;
      if (outcome == r.outcome &&
          lastMs <= r.evaluatedUpToMs) {
        continue;
      }
      records[i] = r.copyWith(
        outcome: outcome,
        evaluatedUpToMs: lastMs,
        decidedAtMs: outcome == FvgOutcome.live ? null : _decidedAt(r, fresh),
      );
      changed = true;
    }
    return changed;
  }

  /// The bar that decided the signal, for the daily counter.
  int? _decidedAt(FvgRecord r, List<Candle> fresh) {
    for (final c in fresh) {
      final ms = c.time.millisecondsSinceEpoch;
      if (ms < r.signal.tappedAtMs) continue;
      final hitTarget = r.signal.isBuy
          ? c.high >= r.signal.takeProfit
          : c.low <= r.signal.takeProfit;
      final hitStop = r.signal.isBuy
          ? c.low <= r.signal.stopLoss
          : c.high >= r.signal.stopLoss;
      if (hitTarget || hitStop) return ms;
      if (ms > r.signal.tappedAtMs + kFvgExpiry.inMilliseconds) return ms;
    }
    return fresh.isEmpty ? null : fresh.last.time.millisecondsSinceEpoch;
  }

  /// Scores live records against the live quote, one price at a time.
  bool onTick(int tsMs, double price) {
    var changed = false;
    for (var i = 0; i < records.length; i++) {
      final r = records[i];
      if (!r.live) continue;
      final outcome =
          evaluateFvgTick(r.signal, tsMs, price, current: r.outcome);
      if (outcome == r.outcome) continue;
      records[i] = r.copyWith(
        outcome: outcome,
        decidedAtMs: outcome == FvgOutcome.live ? null : tsMs,
        evaluatedUpToMs: tsMs,
      );
      changed = true;
    }
    return changed;
  }

  /// "Refresh signals": takes every live FVG signal off the chart. Cleared
  /// records never count.
  bool clearLive(int nowMs) {
    var changed = false;
    for (var i = 0; i < records.length; i++) {
      final r = records[i];
      if (!r.live) continue;
      records[i] = r.copyWith(
        outcome: FvgOutcome.expired,
        decidedAtMs: nowMs,
        manualClear: true,
      );
      changed = true;
    }
    return changed;
  }

  Future<void> load(SharedPreferences prefs) async {
    final raw = prefs.getString(prefsKey);
    if (raw == null) return;
    try {
      final list = (jsonDecode(raw) as List)
          .whereType<Map<String, dynamic>>()
          .map(FvgRecord.fromJson)
          .whereType<FvgRecord>()
          .toList();
      records
        ..clear()
        ..addAll(list);
    } catch (_) {}
  }

  Future<void> save(SharedPreferences prefs) async {
    try {
      await prefs.setString(
          prefsKey, jsonEncode(records.map((r) => r.toJson()).toList()));
    } catch (_) {}
  }
}
