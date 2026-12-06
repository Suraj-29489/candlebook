import 'package:flutter_test/flutter_test.dart';
import 'package:candlebook/core/utilities/date_utils.dart';

void main() {
  test('JournalDateUtils formats canonical YYYY-MM-DD keys immune to timezones',
      () {
    final date = DateTime(2026, 12, 5, 23, 55);
    final key = JournalDateUtils.toDateKey(date);
    expect(key, '2026-12-05');
    final parsed = JournalDateUtils.fromDateKey(key);
    expect(JournalDateUtils.isSameDay(parsed, date), isTrue);
  });
}
