import 'dart:ui';

import 'package:doodle_forge/recognition/canvas_preprocessor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('strokesToInput produces 64x64 float buffer', () {
    final input = strokesToInput([
      [const Offset(0, 0), const Offset(50, 50)],
    ]);

    expect(input.length, 64 * 64);
    expect(input.any((v) => v == 1.0), isTrue);
  });
}
