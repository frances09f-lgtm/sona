import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// A failure inside the local paper account, shaped like the RPC errors the
/// screens already handle. [status] mirrors an HTTP status: 4xx means the
/// request was refused before anything changed (safe to retry), which is how
/// pending orders decide between "wait and retry" and "needs review".
class LocalPaperException implements Exception {
  final String message;
  final int status;
  LocalPaperException(this.message, [this.status = 400]);
  @override
  String toString() => message;
}

/// Sona's paper account and journal, stored on the device.
///
/// Until 7 Dec 2026 the account lived in a Supabase project addressed by the
/// user's PIN. The PIN lock was removed on his request ("Just remove pin
/// option completly"), and the project now answers every request with a
/// Cloudflare 526 (origin down), so a server account cannot be opened at all.
/// The account therefore lives in shared preferences: no PIN, no server, and
/// it keeps working with no connection. Quotes still come from the live feed.
///
/// The RPC names and payloads match the old server calls exactly, so every
/// existing caller (screens, background worker, AI auto-trade, Friday bridge)
/// keeps working unchanged.
class LocalPaperBackend {
  LocalPaperBackend([this.prefs]);

  SharedPreferences? prefs;

  static const stateKey = 'tj_local_paper';
  static const journalKey = 'tj_local_journal';
  static const defaultStarting = 10000.0;

  /// Same 1:500 estimate the manual order sheet uses, so a local account can
  /// never be pushed further than the old server account allowed.
  static const leverage = 500.0;

  Map<String, dynamic> _state() {
    final raw = prefs?.getString(stateKey);
    if (raw != null) {
      try {
        final j = jsonDecode(raw);
        if (j is Map) {
          final starting =
              (j['starting'] as num?)?.toDouble() ?? defaultStarting;
          return <String, dynamic>{
            'starting': starting,
            'balance': (j['balance'] as num?)?.toDouble() ?? starting,
            'positions': <Map<String, dynamic>>[
              for (final p in (j['positions'] as List? ?? const []))
                if (p is Map) Map<String, dynamic>.from(p),
            ],
            'nextId': (j['nextId'] as num?)?.toInt() ?? 1,
          };
        }
      } catch (_) {
        /* A corrupt store falls back to a fresh account, never a crash. */
      }
    }
    return <String, dynamic>{
      'starting': defaultStarting,
      'balance': defaultStarting,
      'positions': <Map<String, dynamic>>[],
      'nextId': 1,
    };
  }

  Future<void> _save(Map<String, dynamic> state) async {
    await prefs?.setString(stateKey, jsonEncode(state));
  }

  List<Map<String, dynamic>> _journal() {
    final raw = prefs?.getString(journalKey);
    if (raw == null) return <Map<String, dynamic>>[];
    try {
      final j = jsonDecode(raw);
      if (j is List) {
        return <Map<String, dynamic>>[
          for (final t in j)
            if (t is Map) Map<String, dynamic>.from(t),
        ];
      }
    } catch (_) {}
    return <Map<String, dynamic>>[];
  }

  Future<void> _saveJournal(List<Map<String, dynamic>> rows) async {
    await prefs?.setString(journalKey, jsonEncode(rows));
  }

  static String _now() => DateTime.now().toUtc().toIso8601String();

  static double _num(dynamic v, String name) {
    final d = (v as num?)?.toDouble();
    if (d == null || !d.isFinite) {
      throw LocalPaperException('Invalid $name.', 400);
    }
    return d;
  }

  /// Dispatches one call by its old server function name.
  Future<dynamic> call(String fn, Map<String, dynamic> args) async {
    switch (fn) {
      case 'paper_state':
        return _stateView(_state());
      case 'paper_open':
        return _open(args);
      case 'paper_close':
        return _close(args);
      case 'paper_set_balance':
        return _setBalance(args);
      case 'paper_balance':
        return _setStarting(args);
      case 'paper_reset':
        return _reset(args);
      case 'j_list':
        return _journal();
      case 'j_save':
        return _journalSave(args);
      case 'j_delete':
        return _journalDelete(args);
    }
    throw LocalPaperException('Unknown account request "$fn".', 400);
  }

  Map<String, dynamic> _stateView(Map<String, dynamic> state) {
    final positions = <Map<String, dynamic>>[
      ...(state['positions'] as List).cast<Map<String, dynamic>>(),
    ];
    // Newest first, as the old paper_state did.
    positions.sort(
      (a, b) => '${b['opened_at'] ?? ''}'.compareTo('${a['opened_at'] ?? ''}'),
    );
    return <String, dynamic>{
      'starting': state['starting'],
      'balance': state['balance'],
      'positions': positions,
    };
  }

  Future<Map<String, dynamic>> _open(Map<String, dynamic> args) async {
    final state = _state();
    final dir = '${args['d'] ?? ''}';
    if (!['buy', 'sell'].contains(dir)) {
      throw LocalPaperException('Enter a valid side.', 400);
    }
    final price = _num(args['price'], 'price');
    final qty = _num(args['q'], 'size');
    if (price <= 0 || qty <= 0) {
      throw LocalPaperException('Enter a valid side and positive size.', 400);
    }
    final positions = (state['positions'] as List).cast<Map<String, dynamic>>();
    // Margin is re-checked here so the account cannot be pushed past 1:500
    // even if a caller skips the order sheet's own guard.
    var used = 0.0;
    for (final p in positions.where((p) => p['status'] == 'open')) {
      used += _num(p['entry'], 'entry') * _num(p['qty'], 'size') / leverage;
    }
    final free = _num(state['balance'], 'balance') - used;
    final required = price * qty / leverage;
    if (required > free + 1e-9) {
      throw LocalPaperException(
        'Estimated paper margin insufficient: needs \$${required.toStringAsFixed(2)}, '
        'available \$${free.toStringAsFixed(2)} at assumed 1:500. Reduce oz. '
        'This is a client estimate, not broker accounting.',
        400,
      );
    }
    final id = (state['nextId'] as num).toInt();
    final position = <String, dynamic>{
      'id': id,
      'direction': dir,
      'qty': qty,
      'entry': price,
      'tp': (args['target'] as num?)?.toDouble(),
      'sl': (args['stop'] as num?)?.toDouble(),
      'status': 'open',
      'opened_at': _now(),
    };
    positions.add(position);
    state['positions'] = positions;
    state['nextId'] = id + 1;
    await _save(state);
    return position;
  }

  Future<Map<String, dynamic>> _close(Map<String, dynamic> args) async {
    final state = _state();
    final tid = '${args['tid'] ?? ''}';
    final price = _num(args['price'], 'price');
    if (price <= 0) throw LocalPaperException('Invalid price.', 400);
    final positions = (state['positions'] as List).cast<Map<String, dynamic>>();
    final index = positions.indexWhere((p) => '${p['id']}' == tid);
    if (index < 0) throw LocalPaperException('Unknown position.', 404);
    final p = positions[index];
    if (p['status'] != 'open') {
      // Already closed: report the stored result instead of double-counting.
      return <String, dynamic>{'pnl': p['pnl']};
    }
    final entry = _num(p['entry'], 'entry');
    final qty = _num(p['qty'], 'size');
    final dir = p['direction'] == 'buy' ? 1.0 : -1.0;
    final pnl = (price - entry) * dir * qty;
    positions[index] = <String, dynamic>{
      ...p,
      'status': 'closed',
      'exit': price,
      'pnl': pnl,
      'closed_at': _now(),
      'reason': '${args['why'] ?? 'Manual close'}',
    };
    state['positions'] = positions;
    state['balance'] = _num(state['balance'], 'balance') + pnl;
    await _save(state);
    return <String, dynamic>{'pnl': pnl};
  }

  Future<Map<String, dynamic>> _setBalance(Map<String, dynamic> args) async {
    final state = _state();
    final amount = _num(args['amount'], 'amount');
    if (amount < 0) throw LocalPaperException('Balance cannot be negative.', 400);
    state['balance'] = amount;
    await _save(state);
    return _stateView(state);
  }

  Future<Map<String, dynamic>> _setStarting(Map<String, dynamic> args) async {
    final state = _state();
    final amount = _num(args['amount'], 'amount');
    if (amount < 0) {
      throw LocalPaperException('Starting balance cannot be negative.', 400);
    }
    state['starting'] = amount;
    await _save(state);
    return _stateView(state);
  }

  Future<Map<String, dynamic>> _reset(Map<String, dynamic> args) async {
    final state = _state();
    final amount = _num(args['amount'], 'amount');
    if (amount < 0) {
      throw LocalPaperException('Starting balance cannot be negative.', 400);
    }
    state['starting'] = amount;
    state['balance'] = amount;
    state['positions'] = <Map<String, dynamic>>[];
    await _save(state);
    return _stateView(state);
  }

  Future<dynamic> _journalSave(Map<String, dynamic> args) async {
    final raw = args['t'];
    if (raw is! Map) throw LocalPaperException('Invalid record.', 400);
    final row = Map<String, dynamic>.from(raw);
    final id = '${row['id'] ?? ''}';
    if (id.isEmpty) throw LocalPaperException('Record has no id.', 400);
    final rows = _journal();
    final index = rows.indexWhere((r) => '${r['id']}' == id);
    if (index >= 0) {
      rows[index] = row;
    } else {
      rows.insert(0, row);
    }
    await _saveJournal(rows);
    return row;
  }

  Future<dynamic> _journalDelete(Map<String, dynamic> args) async {
    final tid = '${args['tid'] ?? ''}';
    final rows = _journal();
    rows.removeWhere((r) => '${r['id']}' == tid);
    await _saveJournal(rows);
    return <String, dynamic>{'ok': true};
  }
}
