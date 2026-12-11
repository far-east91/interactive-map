import 'package:adun_map/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('point in polygon', () {
    final sq = [
      [0.0, 0.0],
      [1.0, 0.0],
      [1.0, 1.0],
      [0.0, 1.0],
    ];
    expect(inPoly(.5, .5, sq), isTrue);
    expect(inPoly(1.5, .5, sq), isFalse);
  });

  test('date formats', () {
    expect(fmtDate('2026-12-02'), '2 Dec 2026');
    expect(fmtDay('2026-12-11'), 'Fri 11');
  });
}
