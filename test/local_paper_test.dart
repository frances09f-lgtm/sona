import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/local_paper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<LocalPaperBackend> backend([Map<String, Object> seed = const {}]) async {
    SharedPreferences.setMockInitialValues(Map<String, Object>.from(seed));
    final prefs = await SharedPreferences.getInstance();
    return LocalPaperBackend(prefs);
  }

  test('a new device account opens with the default balance and no PIN', () async {
    final b = await backend();
    final s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect(s['starting'], 10000.0);
    expect(s['balance'], 10000.0);
    expect(s['positions'], isEmpty);
  });

  test('opening keeps the account balance and records tp/sl', () async {
    final b = await backend();
    final pos = await b.call('paper_open', {
      'p': 'device',
      'd': 'buy',
      'price': 4100.0,
      'q': 0.5,
      'target': 4110.0,
      'stop': 4090.0,
    }) as Map;
    expect(pos['direction'], 'buy');
    expect(pos['qty'], 0.5);
    expect(pos['entry'], 4100.0);
    expect(pos['tp'], 4110.0);
    expect(pos['sl'], 4090.0);
    expect(pos['status'], 'open');
    expect(pos['opened_at'], isNotNull);

    final s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect((s['positions'] as List), hasLength(1));
    expect(s['balance'], 10000.0, reason: 'cash only moves when a trade closes');
  });

  test('an order beyond 1:500 margin is refused before anything changes', () async {
    final b = await backend();
    await expectLater(
      b.call('paper_open', {
        'p': 'device',
        'd': 'buy',
        'price': 4100.0,
        'q': 100.0, // needs $820 of margin at 1:500, way past $10k? no: 4100*100/500 = 820
      }),
      completes,
    );
    await expectLater(
      b.call('paper_open', {
        'p': 'device',
        'd': 'buy',
        'price': 4100.0,
        'q': 5000.0, // needs $41,000 of margin
      }),
      throwsA(isA<LocalPaperException>()),
    );
    final s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect((s['positions'] as List), hasLength(1));
  });

  test('closing books the pnl into the balance and never twice', () async {
    final b = await backend();
    final pos = await b.call('paper_open', {
      'p': 'device',
      'd': 'buy',
      'price': 4100.0,
      'q': 2.0,
      'target': null,
      'stop': null,
    }) as Map;
    final r = await b.call('paper_close', {
      'p': 'device',
      'tid': pos['id'],
      'price': 4105.0,
      'why': 'Manual close',
    }) as Map;
    expect(r['pnl'], 10.0);

    var s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect(s['balance'], 10010.0);
    expect(((s['positions'] as List).first)['status'], 'closed');

    final again = await b.call('paper_close', {
      'p': 'device',
      'tid': pos['id'],
      'price': 4105.0,
      'why': 'Manual close',
    }) as Map;
    expect(again['pnl'], 10.0);
    s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect(s['balance'], 10010.0, reason: 'a repeat close must not double-count');
  });

  test('a sell closed lower makes money', () async {
    final b = await backend();
    final pos = await b.call('paper_open', {
      'p': 'device',
      'd': 'sell',
      'price': 4100.0,
      'q': 1.0,
    }) as Map;
    final r = await b.call('paper_close', {
      'p': 'device',
      'tid': pos['id'],
      'price': 4090.0,
      'why': 'TP hit',
    }) as Map;
    expect(r['pnl'], 10.0);
  });

  test('journal records save, list newest first and delete', () async {
    final b = await backend();
    await b.call('j_save', {
      'p': 'device',
      't': {'id': 'a', 'note': 'first', 'entry': 4100.0, 'pnl': 3.0},
    });
    await b.call('j_save', {
      'p': 'device',
      't': {'id': 'b', 'note': 'second', 'entry': 4110.0, 'pnl': -1.0},
    });
    var rows = await b.call('j_list', {'p': 'device'}) as List;
    expect(rows.map((r) => r['id']), ['b', 'a']);

    await b.call('j_save', {
      'p': 'device',
      't': {'id': 'a', 'note': 'first edited', 'entry': 4100.0, 'pnl': 4.0},
    });
    rows = await b.call('j_list', {'p': 'device'}) as List;
    expect(rows, hasLength(2));
    expect(rows.firstWhere((r) => r['id'] == 'a')['note'], 'first edited');

    await b.call('j_delete', {'p': 'device', 'tid': 'a'});
    rows = await b.call('j_list', {'p': 'device'}) as List;
    expect(rows.map((r) => r['id']), ['b']);
  });

  test('balance, starting balance and reset behave like the old RPCs', () async {
    final b = await backend();
    await b.call('paper_set_balance', {'p': 'device', 'amount': 250.0});
    var s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect(s['balance'], 250.0);
    expect(s['starting'], 10000.0);

    await b.call('paper_balance', {'p': 'device', 'amount': 500.0});
    s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect(s['starting'], 500.0);
    expect(s['balance'], 250.0);

    await b.call('paper_open', {
      'p': 'device',
      'd': 'buy',
      'price': 4100.0,
      'q': 0.1,
    });
    await b.call('paper_reset', {'p': 'device', 'amount': 1000.0});
    s = await b.call('paper_state', {'p': 'device'}) as Map;
    expect(s['starting'], 1000.0);
    expect(s['balance'], 1000.0);
    expect(s['positions'], isEmpty);
  });

  test('the account survives an app restart', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final first = LocalPaperBackend(prefs);
    await first.call('paper_open', {
      'p': 'device',
      'd': 'buy',
      'price': 4100.0,
      'q': 1.0,
    });
    final second = LocalPaperBackend(prefs);
    final s = await second.call('paper_state', {'p': 'device'}) as Map;
    expect((s['positions'] as List), hasLength(1));
  });
}
