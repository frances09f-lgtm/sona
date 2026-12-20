import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Official TradingView Advanced Chart widget showing OANDA:XAUUSD —
/// the same OANDA gold feed Frances sees on TradingView. Embedded via
/// WebView with TradingView's own widget script; attribution kept as
/// required by TradingView's widget terms. No fabricated candles: if
/// the widget cannot load (offline), we show a retry message instead.
class OandaChart {
  static const symbol = 'OANDA:XAUUSD';
  static const prefsKey = 'tj_chart_mode'; // 'oanda' | 'sona'

  /// HTML for the official TradingView Advanced Real-Time Chart widget.
  static String html({String interval = '5'}) =>
      '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
  html, body { margin:0; padding:0; height:100%; background:#0D1526; overflow:hidden; }
  .tradingview-widget-container { height:100%; width:100%; position:relative; }
  .tradingview-widget-container__widget { height:100%; width:100%; }
  .tradingview-widget-copyright { position:absolute; left:10px; bottom:4px; font-size:10px; font-family:sans-serif; color:#5b6b87; }
  .tradingview-widget-copyright a { color:#5b6b87; text-decoration:none; }
</style>
</head>
<body>
<div class="tradingview-widget-container">
  <div class="tradingview-widget-container__widget"></div>
  <div class="tradingview-widget-copyright"><a href="https://www.tradingview.com/symbols/XAUUSD/?exchange=OANDA" rel="noopener nofollow" target="_blank"><span class="blue-text">XAUUSD chart</span></a><span class="trademark"> by TradingView</span></div>
  <script type="text/javascript" src="https://s3.tradingview.com/external-embedding/embed-widget-advanced-chart.js" async>
  {
  "autosize": true,
  "symbol": "$symbol",
  "interval": "$interval",
  "timezone": "Asia/Kolkata",
  "theme": "dark",
  "style": "1",
  "locale": "en",
  "backgroundColor": "rgba(13, 21, 38, 1)",
  "gridColor": "rgba(147, 163, 189, 0.08)",
  "allow_symbol_change": false,
  "hide_side_toolbar": false,
  "hide_top_toolbar": false,
  "hide_legend": false,
  "save_image": false,
  "calendar": false,
  "hotlist": false,
  "details": false,
  "withdateranges": true,
  "studies": ["STD;EMA", "STD;RSI"],
  "support_host": "https://www.tradingview.com"
}
  </script>
</div>
</body>
</html>
''';
}

/// WebView hosting the OANDA TradingView widget, with loading and
/// offline/retry states (never a blank screen).
class OandaChartView extends StatefulWidget {
  final String interval;

  /// Fullscreen copy: fills the screen and shows only a close button, so
  /// the enlarged chart keeps every widget control (indicators, timeframes,
  /// zoom) that the in-page box has.
  final bool fullscreen;
  const OandaChartView({
    super.key,
    this.interval = '5',
    this.fullscreen = false,
  });

  @override
  State<OandaChartView> createState() => _OandaChartViewState();
}

class _OandaChartViewState extends State<OandaChartView> {
  WebViewController? _controller;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    try {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF0D1526))
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageStarted: (_) {
              if (mounted) setState(() => _loading = true);
            },
            onPageFinished: (_) {
              if (mounted) setState(() => _loading = false);
            },
            onWebResourceError: (error) {
              // Only a main-frame failure means the chart itself is down;
              // subresource hiccups should not blank the chart.
              if (error.isForMainFrame == true && mounted) {
                setState(() {
                  _loading = false;
                  _failed = true;
                });
              }
            },
          ),
        );
      _load();
    } catch (_) {
      // No WebView platform (tests/unsupported): honest fallback below.
      _controller = null;
      _loading = false;
      _failed = true;
    }
  }

  /// Opens the same widget fullscreen. The chart is re-created there, so
  /// TradingView keeps its own zoom/indicator state per view.
  void _openFullscreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xFF0D1526),
          body: SafeArea(
            child: OandaChartView(
              interval: widget.interval,
              fullscreen: true,
            ),
          ),
        ),
      ),
    );
  }

  void _load() {
    setState(() {
      _loading = true;
      _failed = false;
    });
    _controller?.loadHtmlString(OandaChart.html(interval: widget.interval));
  }

  @override
  void didUpdateWidget(OandaChartView old) {
    super.didUpdateWidget(old);
    if (old.interval != widget.interval) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('oanda-chart'),
      color: const Color(0xFF0D1526),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!_failed && _controller != null)
            WebViewWidget(controller: _controller!),
          // Fullscreen lives INSIDE the chart box, top-right, like his
          // TradingView reference (user request 20 Nov 2026: "I can't
          // maximize or zoom in it" -> fullscreen button inside the box).
          if (!widget.fullscreen)
            Positioned(
              top: 6,
              right: 6,
              child: Material(
                color: const Color(0xCC0D1526),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  key: const ValueKey('oanda-fullscreen'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: _openFullscreen,
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.fullscreen,
                      size: 20,
                      color: Color(0xFF93A3BD),
                    ),
                  ),
                ),
              ),
            )
          else
            Positioned(
              top: 6,
              right: 6,
              child: Material(
                color: const Color(0xCC0D1526),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  key: const ValueKey('oanda-fullscreen-close'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => Navigator.of(context).maybePop(),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.close,
                      size: 20,
                      color: Color(0xFF93A3BD),
                    ),
                  ),
                ),
              ),
            ),
          if (_loading && !_failed)
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Color(0xFF2ECC71)),
                  SizedBox(height: 12),
                  Text(
                    'Loading OANDA chart…',
                    style: TextStyle(color: Color(0xFF93A3BD), fontSize: 13),
                  ),
                ],
              ),
            ),
          if (_failed)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.wifi_off,
                    color: Color(0xFF93A3BD),
                    size: 32,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'OANDA chart could not load.\nCheck internet, or use Sona chart.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF93A3BD), fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _load,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2ECC71),
                      foregroundColor: Colors.black,
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
