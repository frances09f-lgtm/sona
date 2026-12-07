import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/main.dart';

void main() {
  test('application title is Sona', () {
    final app = const SonaApp().build(_UnusedContext()) as MaterialApp;
    expect(app.title, 'Sona');
  });

}

class _UnusedContext extends Fake implements BuildContext {}
