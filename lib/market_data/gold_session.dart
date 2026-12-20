/// Gold (XAU/USD) trading session, in UTC.
///
/// TradingView's OANDA gold chart only has bars while the market is open:
/// it opens Sunday 22:00 UTC (Monday 03:30 IST), closes Friday 21:00 UTC
/// (Saturday 02:30 IST), and has a one-hour daily break 21:00-22:00 UTC
/// (the 02:30-03:30 IST break Sona already shows). A token feed such as
/// PAXG trades through the weekend, so its bars made Sona's chart show
/// candles on days TradingView shows as closed (user reports 15 and 22 Nov
/// 2026: "Chart is not working", "Fix it").
///
/// These helpers only classify and filter REAL bars; they never create one.
library;

/// True when [utc] falls inside gold's trading session.
bool isGoldSessionOpen(DateTime utc) {
  final u = utc.toUtc();
  final weekday = u.weekday; // 1 = Monday ... 7 = Sunday
  // Saturday: closed all day (after Friday 21:00 UTC).
  if (weekday == DateTime.saturday) return false;
  // Sunday: open from 22:00 UTC.
  if (weekday == DateTime.sunday) return u.hour >= 22;
  // Friday: closes at 21:00 UTC.
  if (weekday == DateTime.friday) return u.hour < 21;
  // Monday-Thursday: open except the 21:00-22:00 UTC daily break.
  return u.hour != 21;
}

/// Drops bars whose open falls outside the gold session. The input order is
/// preserved and no bar is modified; gaps stay gaps.
List<T> clipToGoldSession<T>(
  List<T> bars,
  DateTime Function(T) startOf,
) =>
    [for (final b in bars) if (isGoldSessionOpen(startOf(b))) b];
