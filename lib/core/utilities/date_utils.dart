/// Canonical IST (Asia/Kolkata, UTC+05:30) calendar-date and timestamp helpers
/// immune to UTC midnight shifts and host device timezone variations.
class JournalDateUtils {
  JournalDateUtils._();

  static const Duration istOffset = Duration(hours: 5, minutes: 30);
  static const String istTimeZoneId = 'Asia/Kolkata';

  /// Returns current wall-clock date/time in IST (UTC+05:30).
  static DateTime nowIst() {
    final shifted = DateTime.now().toUtc().add(istOffset);
    return DateTime(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
      shifted.millisecond,
      shifted.microsecond,
    );
  }

  /// Returns today's midnight calendar date in IST (`YYYY-MM-DD 00:00:00`).
  static DateTime todayIst() {
    final ist = nowIst();
    return DateTime(ist.year, ist.month, ist.day);
  }

  /// Converts an instant [DateTime] into IST wall-clock fields.
  static DateTime toIst(DateTime instant) {
    final shifted = instant.toUtc().add(istOffset);
    return DateTime(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
      shifted.millisecond,
      shifted.microsecond,
    );
  }

  /// Formats a calendar date as `YYYY-MM-DD`.
  /// If [date] is UTC, converts to IST first so late-night entries never shift
  /// back to the previous UTC calendar date.
  static String toDateKey(DateTime date) {
    final effective = date.isUtc ? toIst(date) : date;
    final y = effective.year.toString().padLeft(4, '0');
    final m = effective.month.toString().padLeft(2, '0');
    final d = effective.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Converts any timestamp instant (UTC or local) strictly into its IST `YYYY-MM-DD` key.
  static String toIstDateKey(DateTime instant) => toDateKey(toIst(instant));

  /// Formats an instant as an ISO-8601 string with explicit `+05:30` IST offset.
  static String toIstIsoString(DateTime instant) {
    final ist = toIst(instant);
    final y = ist.year.toString().padLeft(4, '0');
    final m = ist.month.toString().padLeft(2, '0');
    final d = ist.day.toString().padLeft(2, '0');
    final hh = ist.hour.toString().padLeft(2, '0');
    final mm = ist.minute.toString().padLeft(2, '0');
    final ss = ist.second.toString().padLeft(2, '0');
    final ms = ist.millisecond.toString().padLeft(3, '0');
    return '$y-$m-${d}T$hh:$mm:$ss.$ms+05:30';
  }

  /// Parses a `YYYY-MM-DD` date key into a calendar [DateTime].
  static DateTime fromDateKey(String key) {
    final clean = key.trim();
    final parts = clean.split('-');
    if (parts.length != 3) {
      return todayIst();
    }
    final fallback = todayIst();
    final year = int.tryParse(parts[0]) ?? fallback.year;
    final month = int.tryParse(parts[1]) ?? fallback.month;
    final day = int.tryParse(parts[2]) ?? fallback.day;
    return DateTime(year, month, day);
  }

  /// Normalizes any [DateTime] to calendar midnight (year, month, day).
  static DateTime dateOnly(DateTime date) {
    final effective = date.isUtc ? toIst(date) : date;
    return DateTime(effective.year, effective.month, effective.day);
  }

  /// Formats as `YYYY-MM` for month grouping.
  static String toMonthKey(DateTime date) {
    final effective = date.isUtc ? toIst(date) : date;
    final y = effective.year.toString().padLeft(4, '0');
    final m = effective.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Formats a timestamp explicitly in IST, e.g. `Dec 8, 2026 • 00:30 IST`.
  static String formatIstDateTime(DateTime instant) {
    final ist = toIst(instant);
    final hh = ist.hour.toString().padLeft(2, '0');
    final mm = ist.minute.toString().padLeft(2, '0');
    return '${formatShortDate(ist)} • $hh:$mm IST';
  }

  static String formatReadableDate(DateTime date) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  static String formatShortDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  static String formatMonthYear(DateTime date) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[date.month - 1]} ${date.year}';
  }

  static String monthName(int month) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return months[(month - 1).clamp(0, 11)];
  }
}
