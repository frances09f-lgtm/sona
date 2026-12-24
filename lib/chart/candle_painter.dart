part of 'candle_chart.dart';

/// One strategy level in candle-INDEX space (chart draws candles equally
/// spaced, so the painter works in indices, not timestamps).
class StrategyLevelSegment {
  final double price;
  final bool isHigh;
  final int startIdx;
  final int endIdx;
  final bool broken;
  const StrategyLevelSegment({
    required this.price,
    required this.isHigh,
    required this.startIdx,
    required this.endIdx,
    this.broken = false,
  });
}

class SignalZone {
  final bool isBuy;
  final double low;
  final double high;

  /// FVG signals carry the trade the strategy took: entry, stop and the
  /// 1:2 target. Null for the plain support/resistance boxes, which have
  /// no trade attached.
  final double? entry;
  final double? stop;
  final double? target;

  /// Small prefix on the box label, e.g. 'FVG'. Null keeps the existing
  /// BUY/SELL wording.
  final String? tag;

  const SignalZone({
    required this.isBuy,
    required this.low,
    required this.high,
    this.entry,
    this.stop,
    this.target,
    this.tag,
  });

  bool get hasTrade => entry != null && stop != null && target != null;
}

class CandlePainter extends CustomPainter {
  final List<Candle> candles;
  final double? livePrice;

  /// Editor overlay occupies the top-left; level labels stay clear of it.
  final bool reserveTopLeft;
  final double? bid;
  final double? ask;
  final List<StrategyLevelSegment> strategySegments;
  final int? selected;
  final Offset? crosshair;
  final List<double>? sma;
  final int smaPeriod;
  final List<double>? sma200;
  final List<double>? ema;
  final int emaPeriod;
  final List<double>? rsi;
  final int rsiPeriod;
  final List<double>? macdLine;
  final List<double>? macdSignal;
  final List<double>? macdHist;
  final List<DrawnLine> hLines;
  final List<TrendLine> trendLines;
  final TrendLine? pendingTrend;
  final List<TrendLine> rects;
  final TrendLine? pendingRect;
  final List<Channel> channels;
  final Channel? pendingChannel;
  final List<TrendLine> rulers;
  final TrendLine? pendingRuler;
  final List<TrendLine> fibs;
  final TrendLine? pendingFib;
  final Map<int, List<double>> extraEmas;
  final (List<double>, List<double>, List<double>)? bands;
  final ChartStyle chartStyle;
  final List<ChartPosition> positions;
  final int macdSlow, macdSignalPeriod;
  final int firstVisible;
  final int visibleCount;
  final bool sessionShading;
  final (double, double)? prevDayHL;
  final (double, double)? prevWeekHL;
  final List<SignalZone> signalZones;
  final (int, int)? signalStats;

  /// FVG strategy counter: (correct, failed) decided today. Null hides it.
  final (int, int)? fvgStats;
  final double priceScale;

  /// Wall clock for the candle-close countdown; null hides the countdown.
  final DateTime? now;
  final bool showCountdown;

  CandlePainter({
    required this.candles,
    this.chartStyle = ChartStyle.candles,
    this.sessionShading = false,
    this.prevDayHL,
    this.prevWeekHL,
    this.signalZones = const [],
    this.signalStats,
    this.fvgStats,
    this.now,
    this.showCountdown = false,
    this.priceScale = 1.0,
    this.positions = const [],
    this.macdSlow = 26,
    this.macdSignalPeriod = 9,
    this.firstVisible = 0,
    this.visibleCount = 0,
    this.livePrice,
    this.reserveTopLeft = false,
    this.bid,
    this.ask,
    this.strategySegments = const [],
    this.selected,
    this.crosshair,
    this.hLines = const [],
    this.trendLines = const [],
    this.pendingTrend,
    this.rects = const [],
    this.pendingRect,
    this.channels = const [],
    this.pendingChannel,
    this.rulers = const [],
    this.pendingRuler,
    this.fibs = const [],
    this.pendingFib,
    this.extraEmas = const {},
    this.bands,
    this.sma,
    this.smaPeriod = 20,
    this.sma200,
    this.ema,
    this.emaPeriod = 50,
    this.rsi,
    this.rsiPeriod = 14,
    this.macdLine,
    this.macdSignal,
    this.macdHist,
  });

  /// 4127.45 -> "4,127.45" (TradingView-style thousands grouping).
  static String fmtAxisPrice(double v) {
    final s = v.toStringAsFixed(2);
    final dot = s.indexOf('.');
    final intPart = dot < 0 ? s : s.substring(0, dot);
    final rest = dot < 0 ? '' : s.substring(dot);
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
      buf.write(intPart[i]);
    }
    return '$buf$rest';
  }

  static const bull = Color(0xFF2ECC71);
  static const bear = Color(0xFFE0114F);
  static const grid = Color(0xFF161C26);
  static const axis = Color(0xFF93A3BD);
  static const gold = Color(0xFF2ECC71);

  @override
  void paint(Canvas canvas, Size size) {
    const rightPad = 52.0;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(
      size.height,
      rsi != null && rsi!.isNotEmpty,
      macdLine != null && macdLine!.isNotEmpty,
    );
    final rsiH = rsi != null && rsi!.isNotEmpty ? paneH : 0.0;
    final macdH = macdLine != null && macdLine!.isNotEmpty ? paneH : 0.0;
    final plotW = size.width - rightPad;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (candles.isEmpty || plotW <= 0 || plotH <= 0) return;
    // Seamless: the chart sits on the app's own surface colour instead of
    // a separate black block.
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0xFF0D1526));

    final n0 = candles.length;
    final vc0 = visibleCount <= 0 || visibleCount > n0 ? n0 : visibleCount;
    var fv0 = firstVisible;
    if (fv0 < 0) fv0 = 0;
    if (fv0 + vc0 > n0) fv0 = n0 - vc0 < 0 ? 0 : n0 - vc0;
    double hi = -double.infinity, lo = double.infinity;
    for (int i = fv0; i < fv0 + vc0 && i < n0; i++) {
      final c = candles[i];
      hi = math.max(hi, c.high);
      lo = math.min(lo, c.low);
    }
    if (livePrice != null) {
      hi = math.max(hi, livePrice!);
      lo = math.min(lo, livePrice!);
    }
    for (final hl in [prevDayHL, prevWeekHL]) {
      if (hl == null) continue;
      hi = math.max(hi, hl.$1);
      lo = math.min(lo, hl.$2);
    }
    for (final z in signalZones) {
      hi = math.max(hi, z.high);
      lo = math.min(lo, z.low);
      // The trade levels have to be on screen too, or the target line would
      // be drawn outside the plot.
      if (z.entry != null) {
        hi = math.max(hi, z.entry!);
        lo = math.min(lo, z.entry!);
      }
      if (z.stop != null) {
        hi = math.max(hi, z.stop!);
        lo = math.min(lo, z.stop!);
      }
      if (z.target != null) {
        hi = math.max(hi, z.target!);
        lo = math.min(lo, z.target!);
      }
    }
    final pad = math.max((hi - lo) * 0.05, 0.01);
    hi += pad;
    lo -= pad;
    if (priceScale != 1.0) {
      final mid = (hi + lo) / 2, half = (hi - lo) / 2 * priceScale;
      hi = mid + half;
      lo = mid - half;
    }
    double y(double v) => plotH * (1 - (v - lo) / (hi - lo));

    // grid + price labels (TradingView-style): faint dotted grid on round
    // price steps, dense comma-formatted labels, minor axis ticks.
    final labelStyle = TextStyle(
      color: axis,
      fontSize: 10,
      fontFamily: 'Roboto',
      height: 1,
    );
    double niceStep(double range) {
      final target = range / 6;
      if (target <= 0 || !target.isFinite) return 1;
      final mag = math
          .pow(10, (math.log(target) / math.ln10).floor())
          .toDouble();
      final t = target / mag;
      final s = t < 1.5
          ? 1.0
          : t < 3.5
          ? 2.0
          : t < 7.5
          ? 5.0
          : 10.0;
      return s * mag;
    }

    final stepG = niceStep(hi - lo);
    final tickPaint = Paint()
      ..color = axis.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    final lpY = livePrice == null ? null : y(livePrice!);
    for (double v = (lo / stepG).ceil() * stepG; v <= hi; v += stepG) {
      final yy = y(v);
      if (yy < 0 || yy > plotH) continue;
      // The last-price pill + candle-close countdown occupy this band on the
      // axis; a grid label behind them reads as a collision.
      if (lpY != null && (yy - lpY).abs() < 34) continue;
      for (int m = 1; m < 5; m++) {
        final my = y(v + stepG * m / 5);
        if (my >= 0 && my <= plotH) {
          canvas.drawLine(
            Offset(plotW + 1, my),
            Offset(plotW + 4, my),
            tickPaint,
          );
        }
      }
      final tp = TextPainter(
        text: TextSpan(text: fmtAxisPrice(v), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          plotW + 6,
          (yy - tp.height / 2).clamp(0.0, size.height - tp.height),
        ),
      );
    }

    // Axis pills are collected through the paint and rendered at the end
    // with vertical de-collision (TradingView stacks overlapping tags).
    final axisPills = <(double, Color, Color, bool, bool)>[];
    void priceTag(double price, Color bg, Color fg, {bool outline = false}) {
      axisPills.add((price, bg, fg, false, outline));
    }

    // Candle OHLC is immutable provider history. The separate quote marker
    // must never rewrite old candles after a market/data gap.
    final eff = chartStyle == ChartStyle.heikinAshi
        ? _heikinAshi(candles)
        : candles;
    final n = eff.length;
    final step = plotW / vc0;
    final bodyW = math.max(step * 0.55, 1.5);
    final iEnd = fv0 + vc0 < n ? fv0 + vc0 : n;
    final closePath = Path();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, plotW, plotH));
    if (sessionShading) {
      // Translucent vertical bands per market session (UTC reference
      // windows, matching the sessions strip). Overlaps blend.
      const bandColors = {
        ChartSession.asia: Color(0x0D2EC4B6),
        ChartSession.london: Color(0x0F5B8DEF),
        ChartSession.newYork: Color(0x0DF5A142),
      };
      for (final entry in bandColors.entries) {
        final paint = Paint()..color = entry.value;
        int? bandStart;
        for (int i = fv0; i <= iEnd; i++) {
          final active =
              i < iEnd && sessionsAt(candles[i].time).contains(entry.key);
          if (active && bandStart == null) {
            bandStart = i;
          } else if (!active && bandStart != null) {
            canvas.drawRect(
              Rect.fromLTRB(
                step * (bandStart - fv0),
                0,
                step * (i - fv0),
                plotH,
              ),
              paint,
            );
            bandStart = null;
          }
        }
      }
    }
    // Signal zones: full-width translucent buy (support) / sell (resistance)
    // boxes with a left-edge label, drawn under the candles.
    for (final z in signalZones) {
      final zc = z.isBuy ? bull : bear;
      final zTop = y(z.high), zBot = y(z.low);
      canvas.drawRect(
        Rect.fromLTRB(0, zTop, plotW, zBot),
        Paint()..color = zc.withValues(alpha: 0.10),
      );
      final edge = Paint()
        ..color = zc.withValues(alpha: 0.55)
        ..strokeWidth = 1;
      canvas.drawLine(Offset(0, zTop), Offset(plotW, zTop), edge);
      canvas.drawLine(Offset(0, zBot), Offset(plotW, zBot), edge);
      final zLabel = TextPainter(
        text: TextSpan(
          text:
              '${z.tag == null ? '' : '${z.tag} '}${z.isBuy ? 'BUY' : 'SELL'} '
              '${fmtAxisPrice(z.low)} - ${fmtAxisPrice(z.high)}',
          style: TextStyle(
            color: zc,
            fontSize: 10,
            fontFamily: 'Roboto',
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final zMidY = (zTop + zBot) / 2 - zLabel.height / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(4, zMidY - 2, zLabel.width + 8, zLabel.height + 4),
          const Radius.circular(3),
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.75),
      );
      zLabel.paint(canvas, Offset(8, zMidY));
      if (!z.hasTrade) continue;
      // The trade the signal took: entry, stop and the 1:2 target, each a
      // dashed full-width line with a small price label at the left edge.
      void tradeLine(double v, Color c, String name) {
        final yy = y(v);
        if (yy < -1 || yy > plotH + 1) return;
        final paint = Paint()
          ..color = c.withValues(alpha: 0.85)
          ..strokeWidth = 1.1;
        const dashW = 6.0, gapW = 4.0;
        var x = 0.0;
        while (x < plotW) {
          final end = math.min(x + dashW, plotW);
          canvas.drawLine(Offset(x, yy), Offset(end, yy), paint);
          x += dashW + gapW;
        }
        final lp = TextPainter(
          text: TextSpan(
            text: '$name ${fmtAxisPrice(v)}',
            style: TextStyle(
              color: c,
              fontSize: 9,
              fontFamily: 'Roboto',
              fontWeight: FontWeight.w700,
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        // Never hide a level behind the zone label: when the line sits next
        // to it, the label moves to the right of it instead of disappearing.
        final collides = (yy - zMidY).abs() < 14;
        final lx = collides ? zLabel.width + 22.0 : 4.0;
        final ly = yy - lp.height - 1;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(lx, ly - 1, lp.width + 6, lp.height + 2),
            const Radius.circular(2),
          ),
          Paint()..color = Colors.black.withValues(alpha: 0.72),
        );
        lp.paint(canvas, Offset(lx + 3, ly));
      }

      tradeLine(z.entry!, const Color(0xFFE8EDF6), 'E');
      tradeLine(z.stop!, bear, 'SL');
      tradeLine(z.target!, bull, 'TP');
    }

    for (int i = fv0; i < iEnd; i++) {
      final c = eff[i];
      final up = c.close >= c.open;
      final paint = Paint()..color = up ? bull : bear;
      final cx = step * (i - fv0 + 0.5);
      if (chartStyle == ChartStyle.line) {
        if (i == fv0) {
          closePath.moveTo(cx, y(c.close));
        } else {
          closePath.lineTo(cx, y(c.close));
        }
        continue;
      }
      canvas.drawLine(
        Offset(cx, y(c.high)),
        Offset(cx, y(c.low)),
        paint..strokeWidth = 1,
      );
      if (chartStyle == ChartStyle.bars) {
        canvas.drawLine(
          Offset(cx - bodyW / 2, y(c.open)),
          Offset(cx, y(c.open)),
          paint,
        );
        canvas.drawLine(
          Offset(cx, y(c.close)),
          Offset(cx + bodyW / 2, y(c.close)),
          paint,
        );
        continue;
      }
      final top = y(math.max(c.open, c.close));
      final bot = y(math.min(c.open, c.close));
      canvas.drawRect(
        Rect.fromLTRB(
          cx - bodyW / 2,
          top,
          cx + bodyW / 2,
          math.max(bot, top + 1),
        ),
        paint,
      );
    }

    if (chartStyle == ChartStyle.line)
      canvas.drawPath(
        closePath,
        Paint()
          ..color = gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    canvas.restore();
    if (signalStats != null) {
      final ss = signalStats!;
      const chipStyle = TextStyle(
        color: axis,
        fontSize: 10,
        fontFamily: 'Roboto',
        height: 1,
      );
      final ok = TextPainter(
        text: TextSpan(
          children: [
            const TextSpan(text: 'Today: ', style: chipStyle),
            TextSpan(
              text: '${ss.$1} correct',
              style: chipStyle.copyWith(
                color: bull,
                fontWeight: FontWeight.w700,
              ),
            ),
            const TextSpan(text: '  ·  ', style: chipStyle),
            TextSpan(
              text: '${ss.$2} wrong',
              style: chipStyle.copyWith(
                color: bear,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(8, 6, ok.width + 12, ok.height + 6),
          const Radius.circular(4),
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.75),
      );
      ok.paint(canvas, const Offset(14, 9));
    }
    // FVG strategy counter: its own chip, so its numbers are never mixed
    // with the support/resistance boxes' count.
    if (fvgStats != null) {
      final fs = fvgStats!;
      final baseY = signalStats != null ? 6.0 + 22.0 : 6.0;
      const chipStyle = TextStyle(
        color: axis,
        fontSize: 10,
        fontFamily: 'Roboto',
        height: 1,
      );
      final fvg = TextPainter(
        text: TextSpan(
          children: [
            const TextSpan(text: 'FVG: ', style: chipStyle),
            TextSpan(
              text: '${fs.$1} correct',
              style: chipStyle.copyWith(
                color: bull,
                fontWeight: FontWeight.w700,
              ),
            ),
            const TextSpan(text: '  ·  ', style: chipStyle),
            TextSpan(
              text: '${fs.$2} failed',
              style: chipStyle.copyWith(
                color: bear,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(8, baseY, fvg.width + 12, fvg.height + 6),
          const Radius.circular(4),
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.75),
      );
      fvg.paint(canvas, Offset(14, baseY + 3));
    }
    // Previous day/week high-low reference lines (NY-close sessions,
    // TradingView/OANDA style). Dashed, subtle, labeled at the left edge.
    for (final spec in [
      (prevDayHL?.$1, 'PDH', const Color(0xFF9AA7BD)),
      (prevDayHL?.$2, 'PDL', const Color(0xFF9AA7BD)),
      (prevWeekHL?.$1, 'PWH', const Color(0xFF4EA1FF)),
      (prevWeekHL?.$2, 'PWL', const Color(0xFF4EA1FF)),
    ]) {
      final price = spec.$1;
      if (price == null) continue;
      final yy = y(price);
      if (yy < 0 || yy > plotH) continue;
      final label = !reserveTopLeft || yy > 110;
      final lp = Paint()
        ..color = spec.$3.withValues(alpha: 0.75)
        ..strokeWidth = 1;
      for (double x = 0; x < plotW; x += 10) {
        canvas.drawLine(Offset(x, yy), Offset(math.min(x + 5, plotW), yy), lp);
      }
      if (label) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${spec.$2} ${price.toStringAsFixed(2)}',
            style: TextStyle(
              color: spec.$3,
              fontSize: 9,
              fontFamily: 'Roboto',
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final ty = (yy - tp.height - 2).clamp(0.0, plotH - tp.height);
        tp.paint(canvas, Offset(4, ty));
      }
      priceTag(price, spec.$3, Colors.black);
    }
    // XM360-style open trades on chart: solid line across the plot,
    // segmented pill on the line [size][PnL USD][x], price tag on the
    // right axis in the same color. Entry red (sell) / green (buy) with
    // live PnL, SL amber / TP teal with PnL at that level. Off-screen
    // levels get explicit edge labels; they never expand the range.
    final used = <double>[];
    for (var i = 0; i < positions.length; i++) {
      final p = positions[i];
      for (final kind in PositionLevelKind.values) {
        final price = switch (kind) {
          PositionLevelKind.entry => p.entry,
          PositionLevelKind.stop => p.stop,
          PositionLevelKind.target => p.target,
        };
        if (price == null || !price.isFinite || price <= 0) continue;
        final color = positionLevelColor(p, kind);
        final yy = y(price);
        if (yy >= 0 && yy <= plotH) {
          canvas.drawLine(
            Offset(0, yy),
            Offset(plotW, yy),
            Paint()
              ..color = color
              ..strokeWidth = 1,
          );
          if (kind == PositionLevelKind.entry) {
            priceTag(price, color, Colors.white);
          } else {
            priceTag(price, const Color(0xFF0D1526), color, outline: true);
          }
          continue;
        }
        final labelY = overlayLabelY(yy, plotH, used);
        if (labelY == null) continue;
        used.add(labelY);
        final name = switch (kind) {
          PositionLevelKind.entry => p.buy ? 'BUY entry' : 'SELL entry',
          PositionLevelKind.stop => 'SL',
          PositionLevelKind.target => 'TP',
        };
        final label = TextPainter(
          text: TextSpan(
            text:
                '${yy < 0 ? 'Above: ' : 'Below: '}$name ${price.toStringAsFixed(2)}',
            style: TextStyle(
              color: color,
              fontFamily: 'Roboto',
              fontSize: 9,
              backgroundColor: const Color(0xFF0E1116),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: plotW);
        label.paint(canvas, Offset(3, labelY));
      }
    }
    // Segmented pills, drawn over candles/lines like XM360.
    for (final pill in positionPills(positions, plotW, plotH, y)) {
      final p = positions[pill.index];
      final color = positionLevelColor(p, pill.kind);
      final r = pill.rect;
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(5));
      canvas.drawRRect(rr, Paint()..color = const Color(0xFF131722));
      if (pill.kind == PositionLevelKind.entry) {
        // Filled size segment (white text), XM360 entry style.
        canvas.save();
        canvas.clipRRect(rr);
        canvas.drawRect(
          Rect.fromLTWH(r.left, r.top, 52, r.height),
          Paint()..color = color,
        );
        canvas.restore();
      }
      canvas.drawRRect(
        rr,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      final divider = Paint()
        ..color = color.withValues(alpha: 0.55)
        ..strokeWidth = 1;
      canvas.drawLine(
        Offset(r.left + 52, r.top),
        Offset(r.left + 52, r.bottom),
        divider,
      );
      canvas.drawLine(
        Offset(r.right - 30, r.top),
        Offset(r.right - 30, r.bottom),
        divider,
      );
      void segText(String text, double cx, Color fg) {
        final tp = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontFamily: 'Roboto',
              fontWeight: FontWeight.w600,
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset(cx - tp.width / 2, r.center.dy - tp.height / 2),
        );
      }

      segText(
        positionSizeText(p, pill.kind),
        r.left + 26,
        pill.kind == PositionLevelKind.entry ? Colors.white : color,
      );
      final pnl = pill.kind == PositionLevelKind.entry
          ? p.pnl
          : pnlAtChartLevel(p, pill.price);
      segText(positionPnlText(pnl), r.left + 52 + 53, color);
      segText('\u00D7', r.right - 15, color);
    }

    // indicator overlays (aligned: value[i] pairs with candle[period-1+i])
    final stepI = plotW / vc0;
    void drawLine(List<double> series, int period, Color color) {
      if (series.isEmpty) return;
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (int i = 0; i < series.length; i++) {
        final idx = period - 1 + i;
        if (idx >= n) break;
        final x = stepI * (idx - fv0 + 0.5);
        final yy = y(series[i]);
        if (i == 0) {
          path.moveTo(x, yy);
        } else {
          path.lineTo(x, yy);
        }
      }
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, plotW, plotH));
      canvas.drawPath(path, paint);
      canvas.restore();
    }

    if (sma != null) drawLine(sma!, smaPeriod, const Color(0xFF4EA1FF));
    if (sma200 != null) drawLine(sma200!, 200, const Color(0xFF6FD3E0));
    if (ema != null) drawLine(ema!, emaPeriod, const Color(0xFFFF9F43));

    const emaColors = {
      9: Color(0xFF4EA1FF),
      21: Color(0xFF2ECC71),
      200: Color(0xFF70D6FF),
    };
    for (final entry in extraEmas.entries)
      drawLine(entry.value, entry.key, emaColors[entry.key] ?? gold);
    if (bands != null) {
      drawLine(bands!.$1, 20, const Color(0xFF95D5B2));
      drawLine(bands!.$2, 20, const Color(0xFF52B788));
      drawLine(bands!.$3, 20, const Color(0xFF52B788));
    }

    // Strategy level markers intentionally not painted (user request,
    // v1.2.3: "keep only the white line" - computed strategy levels are not
    // his own drawings; open-trade entry/SL/TP and hand-drawn lines stay).

    // MT5 free crosshair: vertical+horizontal lines at the finger, price
    // tag on the right axis, bar date/time tag on the bottom axis.
    final ch = crosshair;
    if (ch != null) {
      final dash = Paint()
        ..color = Colors.white.withOpacity(0.85)
        ..strokeWidth = 0.7;
      canvas.drawLine(Offset(ch.dx, 0), Offset(ch.dx, plotH), dash);
      canvas.drawLine(Offset(0, ch.dy), Offset(plotW, ch.dy), dash);
      final chPrice = lo + (plotH - ch.dy) / plotH * (hi - lo);
      if (ch.dy >= 0 && ch.dy <= plotH) {
        final tp = TextPainter(
          text: TextSpan(
            text: chPrice.toStringAsFixed(2),
            style: const TextStyle(
              color: Colors.black,
              fontSize: 9,
              fontFamily: 'Roboto',
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final ty = (ch.dy - tp.height / 2).clamp(0.0, size.height - tp.height);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(plotW + 2, ty - 2, tp.width + 8, tp.height + 4),
            const Radius.circular(3),
          ),
          Paint()..color = const Color(0xFFB0BEC5),
        );
        tp.paint(canvas, Offset(plotW + 6, ty));
      }
      final bi = fv0 + (ch.dx / step).floor();
      if (bi >= fv0 && bi < iEnd) {
        final t = eff[bi].time.toLocal();
        String two(int v) => v.toString().padLeft(2, '0');
        final label =
            '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(
              color: Colors.black,
              fontSize: 9,
              fontFamily: 'Roboto',
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final tx = (ch.dx - tp.width / 2).clamp(0.0, plotW - tp.width - 8);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(tx - 4, plotH + 2, tp.width + 8, tp.height + 4),
            const Radius.circular(3),
          ),
          Paint()..color = const Color(0xFFB0BEC5),
        );
        tp.paint(canvas, Offset(tx, plotH + 4));
      }
    }

    // crosshair
    if (selected != null && selected! < n) {
      final c = candles[selected!];
      final cx = step * (selected! - fv0 + 0.5);
      final cy = y(c.close);
      final dash = Paint()
        ..color = axis.withOpacity(0.6)
        ..strokeWidth = 0.5;
      canvas.drawLine(Offset(cx, 0), Offset(cx, plotH), dash);
      canvas.drawLine(Offset(0, cy), Offset(plotW, cy), dash);
    }

    // last price line + tag (TradingView-style white dotted line + pill,
    // candle-close countdown beneath the pill)
    final lp = livePrice ?? candles.last.close;
    final lpy = y(lp);
    final dashPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, lpy), Offset(plotW, lpy), dashPaint);
    final tagTp = TextPainter(
      text: TextSpan(
        text: fmtAxisPrice(lp),
        style: const TextStyle(
          color: Colors.black,
          fontSize: 10,
          fontFamily: 'Roboto',
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    axisPills.add((lp, Colors.white, Colors.black, true, false));
    // MetaTrader-style bid/ask lines: bid is the chart's price basis (drawn
    // above); ask gets its own line + right-axis tag when the BBO feed has it.
    final askP = ask;
    if (askP != null && askP.isFinite && askP > lo && askP < hi) {
      const askColor = Color(0xFFFF8A80);
      priceTag(askP, askColor, Colors.black);
    }

    // Render axis pills top-to-bottom, bumping overlaps down (last-price
    // pill keeps priority placement via stable order on ties).
    double lpBottom = -1, lpCenterX = 0;
    if (axisPills.isNotEmpty) {
      axisPills.sort((a, b) {
        final c = y(a.$1).compareTo(y(b.$1));
        return c != 0 ? c : (b.$4 ? 1 : 0) - (a.$4 ? 1 : 0);
      });
      var bottom = -1e9;
      for (final pill in axisPills) {
        final tp = TextPainter(
          text: TextSpan(
            text: fmtAxisPrice(pill.$1),
            style: TextStyle(
              color: pill.$3,
              fontSize: 10,
              fontFamily: 'Roboto',
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        var ty = y(pill.$1) - tp.height / 2 - 2;
        if (ty < bottom + 2) ty = bottom + 2;
        if (ty + tp.height + 4 > plotH) {
          ty = math.max(0.0, plotH - tp.height - 4);
        }
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(plotW + 2, ty, tp.width + 8, tp.height + 4),
          const Radius.circular(3),
        );
        canvas.drawRRect(r, Paint()..color = pill.$2);
        if (pill.$5) {
          canvas.drawRRect(
            r,
            Paint()
              ..color = pill.$3
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1,
          );
        }
        tp.paint(canvas, Offset(plotW + 6, ty + 2));
        bottom = ty + tp.height + 4;
        if (pill.$4) {
          lpBottom = bottom;
          lpCenterX = plotW + 2 + (tp.width + 8) / 2;
        }
      }
    }
    if (showCountdown && lpBottom >= 0 && eff.length >= 2 && now != null) {
      final barMs =
          eff.last.time.millisecondsSinceEpoch -
          eff[eff.length - 2].time.millisecondsSinceEpoch;
      final remMs =
          eff.last.time.millisecondsSinceEpoch +
          barMs -
          now!.millisecondsSinceEpoch;
      if (barMs > 0 && remMs > 0) {
        final s = remMs ~/ 1000;
        final cdText = s >= 3600
            ? '${s ~/ 3600}:${((s % 3600) ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}'
            : '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
        final cd = TextPainter(
          text: TextSpan(
            text: cdText,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontFamily: 'Roboto',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        // Skip the countdown when the axis strip is too narrow to hold it
        // (inverted clamp range would throw).
        if (plotW + 2 <= size.width - cd.width && size.height >= cd.height) {
          final cx = (lpCenterX - cd.width / 2).clamp(
            plotW + 2,
            size.width - cd.width,
          );
          final cy = (lpBottom + 4).clamp(0.0, size.height - cd.height);
          cd.paint(canvas, Offset(cx, cy));
        }
      }
    }

    // user-drawn horizontal lines
    final hlPaint = Paint()
      ..color = const Color(0xFF2ECC71)
      ..strokeWidth = 1;
    for (final l in hLines) {
      if (l.price < lo || l.price > hi) continue;
      final yy = y(l.price);
      canvas.drawLine(Offset(0, yy), Offset(plotW, yy), hlPaint);
      priceTag(l.price, const Color(0xFF2ECC71), Colors.black);
    }

    // trend lines (anchored by candle time, extended to the plot edges)
    if (n >= 2 && (trendLines.isNotEmpty || pendingTrend != null)) {
      final tlPaint = Paint()
        ..color = const Color(0xFF6FD3E0)
        ..strokeWidth = 1.2;
      double idxAt(DateTime t) {
        final t0 = candles.first.time.millisecondsSinceEpoch;
        final tN = candles.last.time.millisecondsSinceEpoch;
        if (tN == t0) return 0;
        return (t.millisecondsSinceEpoch - t0) / (tN - t0) * (n - 1);
      }

      final stepT = plotW / vc0;
      void drawTrend(TrendLine l, bool dashed) {
        final x1 = stepT * (idxAt(l.t1) - fv0 + 0.5);
        final x2 = stepT * (idxAt(l.t2) - fv0 + 0.5);
        if ((x2 - x1).abs() < 1e-6) return;
        final y1 = y(l.p1), y2 = y(l.p2);
        final m = (y2 - y1) / (x2 - x1);
        final ya = y1 - m * x1; // y at x=0
        final yb = y1 + m * (plotW - x1); // y at x=plotW
        if (dashed) {
          double dx = 0;
          const dw = 6.0, gw = 4.0;
          final total = plotW;
          while (dx < total) {
            final xStart = dx;
            final xEnd = math.min(dx + dw, total);
            canvas.drawLine(
              Offset(xStart, ya + m * xStart),
              Offset(xEnd, ya + m * xEnd),
              tlPaint,
            );
            dx += dw + gw;
          }
        } else {
          canvas.drawLine(Offset(0, ya), Offset(plotW, yb), tlPaint);
        }
      }

      for (final l in trendLines) {
        drawTrend(l, false);
      }
      if (pendingTrend != null) {
        final p = pendingTrend!;
        final x = stepT * (idxAt(p.t1) - fv0 + 0.5);
        final py = y(p.p1);
        canvas.drawCircle(Offset(x, py), 3, tlPaint);
      }
    }

    // rectangle zones (teal, translucent fill)
    if (n >= 2 && (rects.isNotEmpty || pendingRect != null)) {
      final rBorder = Paint()
        ..color = const Color(0xFF6FD3E0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      final rFill = Paint()..color = const Color(0x1A6FD3E0);
      final t0 = candles.first.time.millisecondsSinceEpoch;
      final tN = candles.last.time.millisecondsSinceEpoch;
      double rIdx(DateTime t) =>
          tN == t0 ? 0 : (t.millisecondsSinceEpoch - t0) / (tN - t0) * (n - 1);
      final stepR = plotW / vc0;
      void drawZone(TrendLine r) {
        final x1 = stepR * (rIdx(r.t1) - fv0 + 0.5);
        final x2 = stepR * (rIdx(r.t2) - fv0 + 0.5);
        final rect = Rect.fromLTRB(
          math.min(x1, x2),
          y(math.max(r.p1, r.p2)),
          math.max(x1, x2),
          y(math.min(r.p1, r.p2)),
        );
        canvas.drawRect(rect, rFill);
        canvas.drawRect(rect, rBorder);
      }

      for (final r in rects) {
        drawZone(r);
      }
      if (pendingRect != null) drawZone(pendingRect!);
    }

    // parallel channels (violet): main line extended, parallel offset dp,
    // translucent fill between the anchors
    if (n >= 2 && (channels.isNotEmpty || pendingChannel != null)) {
      final chPaint = Paint()
        ..color = const Color(0xFF9B8CFF)
        ..strokeWidth = 1.2;
      final chFill = Paint()..color = const Color(0x149B8CFF);
      final t0 = candles.first.time.millisecondsSinceEpoch;
      final tN = candles.last.time.millisecondsSinceEpoch;
      double cIdx(DateTime t) =>
          tN == t0 ? 0 : (t.millisecondsSinceEpoch - t0) / (tN - t0) * (n - 1);
      final stepC = plotW / vc0;
      void drawChannel(Channel ch, bool pending) {
        final x1 = stepC * (cIdx(ch.t1) - fv0 + 0.5);
        final x2 = stepC * (cIdx(ch.t2) - fv0 + 0.5);
        if ((x2 - x1).abs() < 1e-6) {
          canvas.drawCircle(Offset(x1, y(ch.p1)), 3, chPaint);
          return;
        }
        final y1 = y(ch.p1), y2 = y(ch.p2);
        final m = (y2 - y1) / (x2 - x1);
        final off = y(ch.p2 + ch.dp) - y(ch.p2);
        canvas.drawLine(
          Offset(0, y1 - m * x1),
          Offset(plotW, y1 + m * (plotW - x1)),
          chPaint,
        );
        if (!pending || ch.dp != 0) {
          canvas.drawLine(
            Offset(0, y1 - m * x1 + off),
            Offset(plotW, y1 + m * (plotW - x1) + off),
            chPaint,
          );
          if (ch.dp != 0) {
            final path = Path()
              ..moveTo(x1, y1)
              ..lineTo(x2, y2)
              ..lineTo(x2, y2 + off)
              ..lineTo(x1, y1 + off)
              ..close();
            canvas.drawPath(path, chFill);
          }
        }
      }

      for (final ch in channels) {
        drawChannel(ch, false);
      }
      if (pendingChannel != null) drawChannel(pendingChannel!, true);
    }

    // rulers (gold dashed + delta label)
    if (n >= 2 && (rulers.isNotEmpty || pendingRuler != null)) {
      final rPaint = Paint()
        ..color = const Color(0xFF2ECC71)
        ..strokeWidth = 1.2;
      final t0 = candles.first.time.millisecondsSinceEpoch;
      final tN = candles.last.time.millisecondsSinceEpoch;
      double uIdx(DateTime t) =>
          tN == t0 ? 0 : (t.millisecondsSinceEpoch - t0) / (tN - t0) * (n - 1);
      final stepU = plotW / vc0;
      void drawRuler(TrendLine r, bool pending) {
        final x1 = stepU * (uIdx(r.t1) - fv0 + 0.5);
        final x2 = stepU * (uIdx(r.t2) - fv0 + 0.5);
        final y1 = y(r.p1), y2 = y(r.p2);
        // dashed segment
        final dx = x2 - x1, dy = y2 - y1;
        final len = math.sqrt(dx * dx + dy * dy);
        if (len < 2) {
          canvas.drawCircle(Offset(x1, y1), 3, rPaint);
          return;
        }
        final ux = dx / len, uy = dy / len;
        var d = 0.0;
        while (d < len) {
          final e = math.min(d + 6, len);
          canvas.drawLine(
            Offset(x1 + ux * d, y1 + uy * d),
            Offset(x1 + ux * e, y1 + uy * e),
            rPaint,
          );
          d = e + 4;
        }
        if (pending) return;
        final dp = r.p2 - r.p1;
        final pct = r.p1 != 0 ? dp / r.p1 * 100 : 0.0;
        final bars = (uIdx(r.t2) - uIdx(r.t1)).round().abs();
        final span = r.t2.difference(r.t1).abs();
        final spanTxt = span.inDays >= 1
            ? '${span.inDays}d ${span.inHours % 24}h'
            : '${span.inHours}h ${span.inMinutes % 60}m';
        final label =
            '${dp >= 0 ? '+' : ''}${dp.toStringAsFixed(2)} (${pct.toStringAsFixed(2)}%)  $bars bars  $spanTxt';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(
              color: Color(0xFF0D1526),
              fontSize: 10,
              fontFamily: 'Roboto',
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
        final bx = (mx - tp.width / 2 - 6).clamp(0.0, plotW - tp.width - 12);
        final by = (my - tp.height - 10).clamp(0.0, plotH - tp.height - 8);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(bx, by, tp.width + 12, tp.height + 8),
            const Radius.circular(4),
          ),
          Paint()..color = const Color(0xE6F5C242),
        );
        tp.paint(canvas, Offset(bx + 6, by + 4));
      }

      for (final r in rulers) {
        drawRuler(r, false);
      }
      if (pendingRuler != null) drawRuler(pendingRuler!, true);
    }

    // fibonacci retracements: horizontal levels between the two anchors,
    // extended right from the leftmost anchor
    if (n >= 2 && (fibs.isNotEmpty || pendingFib != null)) {
      const fibFs = [0.0, 0.236, 0.382, 0.5, 0.618, 0.786, 1.0];
      final fibPaint = Paint()
        ..color = const Color(0xCCFFD166)
        ..strokeWidth = 1;
      double idxAtF(DateTime t) {
        final t0 = candles.first.time.millisecondsSinceEpoch;
        final tN = candles.last.time.millisecondsSinceEpoch;
        if (tN == t0) return 0;
        return (t.millisecondsSinceEpoch - t0) / (tN - t0) * (n - 1);
      }

      final stepF = plotW / vc0;
      for (final f in fibs) {
        final xStart =
            stepF * (math.min(idxAtF(f.t1), idxAtF(f.t2)) - fv0 + 0.5);
        for (final frac in fibFs) {
          final price = f.p2 + (f.p1 - f.p2) * frac;
          if (price < lo || price > hi) continue;
          final yy = y(price);
          canvas.drawLine(Offset(xStart, yy), Offset(plotW, yy), fibPaint);
          final pct = (frac * 100);
          final label =
              '${pct == pct.roundToDouble() ? pct.toInt() : pct.toStringAsFixed(1)}% ${price.toStringAsFixed(2)}';
          final tp = TextPainter(
            text: TextSpan(
              text: label,
              style: const TextStyle(
                color: Color(0xCCFFD166),
                fontSize: 8,
                fontFamily: 'Roboto',
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(plotW - tp.width - 2, yy - tp.height - 1));
        }
      }
      if (pendingFib != null) {
        final p = pendingFib!;
        final x = stepF * (idxAtF(p.t1) - fv0 + 0.5);
        canvas.drawCircle(Offset(x, y(p.p1)), 3, fibPaint);
      }
    }

    // RSI sub-pane
    if (rsiH > 0 && rsi != null) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, plotH + 8, plotW, rsiH));
      final top = plotH + 8;
      final h = rsiH - 8;
      final rp = Paint()..color = grid;
      canvas.drawRect(
        Rect.fromLTWH(0, top, plotW, h),
        rp..color = const Color(0xFF141923),
      );
      double ry(double v) => top + h * (1 - v / 100);
      final band = Paint()..color = const Color(0xFF1E293F);
      canvas.drawLine(Offset(0, ry(70)), Offset(plotW, ry(70)), band);
      canvas.drawLine(Offset(0, ry(30)), Offset(plotW, ry(30)), band);
      final rPaint = Paint()
        ..color = const Color(0xFF4EA1FF)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (int i = 0; i < rsi!.length; i++) {
        final idx = rsiPeriod + i;
        if (idx >= n) break;
        final x = stepI * (idx - fv0 + 0.5);
        final yy = ry(rsi![i]);
        if (i == 0) {
          path.moveTo(x, yy);
        } else {
          path.lineTo(x, yy);
        }
      }
      canvas.drawPath(path, rPaint);
      final lbl = TextPainter(
        text: TextSpan(
          text: 'RSI ${rsi!.last.toStringAsFixed(1)}',
          style: const TextStyle(
            color: Color(0xFF4EA1FF),
            fontSize: 9,
            fontFamily: 'Roboto',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      lbl.paint(canvas, Offset(4, top + 2));
      canvas.restore();
    }

    // time labels: TradingView-style - clock times within a day, the date
    // only where the day rolls over (never the same bare date repeated).
    final tf = TextStyle(color: axis, fontSize: 9, fontFamily: 'Roboto');
    bool diffDay(DateTime a, DateTime b) =>
        a.year != b.year || a.month != b.month || a.day != b.day;
    final spansDays = diffDay(candles[fv0].time, candles[iEnd - 1].time);
    DateTime? prevTick;
    for (int t = 0; t < 4; t++) {
      final i = fv0 + ((vc0 - 1) * t / 3).round();
      final c = candles[i];
      final newDay = prevTick == null ? spansDays : diffDay(c.time, prevTick!);
      prevTick = c.time;
      final s = newDay
          ? '${c.time.month}/${c.time.day}'
          : '${c.time.hour.toString().padLeft(2, '0')}:${c.time.minute.toString().padLeft(2, '0')}';
      final tp = TextPainter(
        text: TextSpan(text: s, style: tf),
        textDirection: TextDirection.ltr,
      )..layout();
      final tx = (step * (i - fv0 + 0.5) - tp.width / 2).clamp(
        0.0,
        plotW - tp.width,
      );
      tp.paint(canvas, Offset(tx, plotH + 3));
    }

    // MACD sub-pane (histogram + line/signal, real closes only)
    if (macdH > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, plotH + 8 + rsiH, plotW, macdH));
      final top = plotH + 8 + rsiH;
      final h = macdH - 8;
      canvas.drawRect(
        Rect.fromLTWH(0, top, plotW, h),
        Paint()..color = const Color(0xFF141923),
      );
      double mn = 0, mx = 0;
      void ext(List<double>? s) {
        if (s == null) return;
        for (final v in s) {
          if (v < mn) mn = v;
          if (v > mx) mx = v;
        }
      }

      ext(macdLine);
      ext(macdSignal);
      ext(macdHist);
      if (mx - mn < 1e-9) mx = mn + 1;
      double my(double v) => top + h * (1 - (v - mn) / (mx - mn));
      canvas.drawLine(
        Offset(0, my(0)),
        Offset(plotW, my(0)),
        Paint()..color = const Color(0xFF1E293F),
      );
      final stepI = plotW / vc0;
      if (macdHist != null) {
        for (int i = 0; i < macdHist!.length; i++) {
          final idx = macdSlow + macdSignalPeriod - 2 + i;
          if (idx >= n) break;
          final x = stepI * (idx - fv0 + 0.5);
          final v = macdHist![i];
          final y0 = my(0), y1 = my(v);
          canvas.drawRect(
            Rect.fromLTRB(
              x - 1.5,
              y0 < y1 ? y0 : y1,
              x + 1.5,
              y0 > y1 ? y0 : y1,
            ),
            Paint()..color = v >= 0 ? bull : bear,
          );
        }
      }
      void mline(List<double> s, int off, Color c) {
        final paint = Paint()
          ..color = c
          ..strokeWidth = 1.1
          ..style = PaintingStyle.stroke;
        final path = Path();
        for (int i = 0; i < s.length; i++) {
          final idx = off + i;
          if (idx >= n) break;
          final x = stepI * (idx - fv0 + 0.5);
          if (i == 0) {
            path.moveTo(x, my(s[i]));
          } else {
            path.lineTo(x, my(s[i]));
          }
        }
        canvas.drawPath(path, paint);
      }

      mline(macdLine!, macdSlow - 1, const Color(0xFF4EA1FF));
      if (macdSignal != null && macdSignal!.isNotEmpty) {
        mline(
          macdSignal!,
          macdSlow + macdSignalPeriod - 2,
          const Color(0xFFFF9F43),
        );
      }
      final label = TextPainter(
        text: TextSpan(
          text: 'MACD ${macdLine!.last.toStringAsFixed(2)}',
          style: const TextStyle(
            color: axis,
            fontSize: 9,
            fontFamily: 'Roboto',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(4, top + 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(CandlePainter old) =>
      old.chartStyle != chartStyle ||
      old.positions != positions ||
      old.macdSlow != macdSlow ||
      old.macdSignalPeriod != macdSignalPeriod ||
      old.firstVisible != firstVisible ||
      old.visibleCount != visibleCount ||
      old.macdLine != macdLine ||
      old.macdSignal != macdSignal ||
      old.macdHist != macdHist ||
      old.candles != candles ||
      old.livePrice != livePrice ||
      old.now != now ||
      old.showCountdown != showCountdown ||
      old.selected != selected ||
      old.extraEmas != extraEmas ||
      old.bands != bands ||
      old.sma != sma ||
      old.strategySegments != strategySegments ||
      old.ema != ema ||
      old.rsi != rsi ||
      old.hLines != hLines ||
      old.fibs != fibs ||
      old.pendingFib != pendingFib ||
      old.trendLines != trendLines ||
      old.pendingTrend != pendingTrend;
}
