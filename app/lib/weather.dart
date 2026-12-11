import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class WxDay {
  final int i;
  final String date;
  final double rain, maxHourly;
  final num? prob;
  final String? met, when;
  final bool warn;
  WxDay(this.i, this.date, this.rain, this.prob, this.maxHourly, this.met, this.when, this.warn);
}

enum WxState { loading, ok, error }

/// Rain-based flood early warning: Open-Meteo totals plus MET Malaysia
/// text forecast and warnings from data.gov.my. Same rules as the web app.
class Weather {
  WxState state = WxState.loading;
  List<WxDay> days = [];
  List<String> warnings = [];
  DateTime? at;
  bool simulate = false;

  double rainOf(WxDay d) => d.rain + (simulate && d.i < 2 ? 75 : 0);

  int dayLevel(WxDay d) {
    final r = rainOf(d), h = d.maxHourly + (simulate && d.i < 2 ? 25 : 0);
    var l = r >= 60 || h >= 30
        ? 3
        : r >= 30 || h >= 15
            ? 2
            : r >= 15 || h >= 8
                ? 1
                : 0;
    final met = d.met ?? '';
    if (l < 3 &&
        (RegExp('lebat', caseSensitive: false).hasMatch(met) ||
            RegExp('kebanyakan', caseSensitive: false).hasMatch(met) &&
                RegExp('ribut', caseSensitive: false).hasMatch(met))) {
      l = l < 1 ? 1 : l;
    }
    if (l < 3 && d.warn) l++;
    return l;
  }

  int areaLevel() {
    var m = 0;
    for (final d in days.take(3)) {
      final l = dayLevel(d);
      if (l > m) m = l;
    }
    return m;
  }

  int zoneLevel(FloodZone z) {
    final a = areaLevel();
    if (a == 0) return 0;
    final adj = {'High': 1, 'Medium': 0, 'Low': -1}[z.risk] ?? 0;
    return (a + adj).clamp(0, 3);
  }

  static Future<dynamic> _get(String url) async {
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body);
  }

  static Future<dynamic> _try(String url) async {
    try {
      return await _get(url);
    } catch (_) {
      return null;
    }
  }

  /// Fetches the forecast for [area]. Returns a fresh [Weather] keeping the
  /// simulate toggle.
  static Future<Weather> load(Area area, {bool simulate = false}) async {
    final c = centroid(area.outline);
    final res = await Future.wait([
      _try('https://api.open-meteo.com/v1/forecast?latitude=${c[1].toStringAsFixed(4)}'
          '&longitude=${c[0].toStringAsFixed(4)}&daily=precipitation_sum,precipitation_probability_max'
          '&hourly=precipitation&timezone=Asia%2FKuala_Lumpur&forecast_days=7'),
      _try('https://api.data.gov.my/weather/forecast/?contains=Ds078@location__location_id&sort=date&limit=10'),
      _try('https://api.data.gov.my/weather/warning/?limit=15'),
    ]);
    final w = Weather()..simulate = simulate;
    final now = DateTime.now(), today = ymd(now);
    final rawWarn = res[2] is List ? (res[2] as List).cast<Map>() : <Map>[];
    String issueTitle(Map x) => ((x['warning_issue'] as Map?)?['title_en'] ?? '') as String;
    final warn = rawWarn.where((x) {
      final txt = '${x['text_en'] ?? ''}${x['text_bm'] ?? ''}';
      final to = DateTime.tryParse('${x['valid_to']}');
      return RegExp('melaka|malacca', caseSensitive: false).hasMatch(txt) &&
          to != null &&
          to.isAfter(now) &&
          !RegExp('laut|seas', caseSensitive: false).hasMatch(issueTitle(x));
    }).toList();
    final met = res[1] is List ? (res[1] as List).cast<Map>() : <Map>[];
    final om = res[0];
    if (om is Map && om['daily'] is Map) {
      final daily = om['daily'] as Map, hourly = om['hourly'] as Map;
      final times = (daily['time'] as List).cast<String>();
      final hTimes = (hourly['time'] as List).cast<String>();
      final hPrec = hourly['precipitation'] as List;
      final days = <WxDay>[];
      for (var i = 0; i < times.length; i++) {
        final t = times[i];
        if (t.compareTo(today) < 0) continue;
        var maxH = 0.0;
        for (var j = 0; j < hTimes.length; j++) {
          if (hTimes[j].startsWith(t)) {
            final v = (hPrec[j] as num?)?.toDouble() ?? 0;
            if (v > maxH) maxH = v;
          }
        }
        Map? m;
        for (final x in met) {
          if (x['date'] == t) m = x;
        }
        final hasWarn = warn.any((x) {
          final title = '${issueTitle(x)}${x['heading_en'] ?? ''}';
          final from = '${x['valid_from']}', to = '${x['valid_to']}';
          return RegExp('hujan lebat|heavy rain|continuous rain|hujan berterusan', caseSensitive: false)
                  .hasMatch(title) &&
              from.length >= 10 &&
              to.length >= 10 &&
              from.substring(0, 10).compareTo(t) <= 0 &&
              to.substring(0, 10).compareTo(t) >= 0;
        });
        days.add(WxDay(
          days.length,
          t,
          ((daily['precipitation_sum'] as List)[i] as num?)?.toDouble() ?? 0,
          (daily['precipitation_probability_max'] as List)[i] as num?,
          maxH,
          m?['summary_forecast'] as String?,
          m?['summary_when'] as String?,
          hasWarn,
        ));
      }
      w.days = days;
    }
    w.warnings = warn
        .map((x) => (issueTitle(x).isNotEmpty ? issueTitle(x) : '${x['heading_en'] ?? ''}'))
        .where((s) => s.isNotEmpty)
        .toList();
    w.state = w.days.isEmpty ? WxState.error : WxState.ok;
    w.at = DateTime.now();
    return w;
  }
}
