import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart';

/// A point stored as [lng, lat], the same order the web app and SPR data use.
typedef XY = List<double>;

List<XY> _poly(dynamic v) => (v as List)
    .map((q) => [(q[0] as num).toDouble(), (q[1] as num).toDouble()])
    .toList();

LatLng ll(XY p) => LatLng(p[1], p[0]);
List<LatLng> lp(List<XY> poly) => poly.map(ll).toList();

bool inPoly(double x, double y, List<XY> p) {
  var c = false;
  for (var i = 0, j = p.length - 1; i < p.length; j = i++) {
    final xi = p[i][0], yi = p[i][1], xj = p[j][0], yj = p[j][1];
    if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
      c = !c;
    }
  }
  return c;
}

XY centroid(List<XY> p) {
  var sx = 0.0, sy = 0.0;
  for (final q in p) {
    sx += q[0];
    sy += q[1];
  }
  return [sx / p.length, sy / p.length];
}

class District {
  final String id, code, name, school;
  final List<XY> poly;
  final XY c;
  District.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        code = j['code'],
        name = j['name'],
        school = j['school'],
        poly = _poly(j['poly']),
        c = [(j['c'][0] as num).toDouble(), (j['c'][1] as num).toDouble()];
}

class FloodZone {
  final String id, name, risk, note;
  final List<XY> poly;
  FloodZone.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['name'],
        risk = j['risk'],
        note = j['note'],
        poly = _poly(j['poly']);

  /// True if this zone touches the given polling district.
  bool touches(District d) =>
      poly.any((q) => inPoly(q[0], q[1], d.poly)) ||
      inPoly(centroid(poly)[0], centroid(poly)[1], d.poly);
}

class ReliefCentre {
  final String name, state;
  final double x, y;
  final bool real;
  ReliefCentre.fromJson(Map<String, dynamic> j)
      : name = j['name'],
        state = j['state'],
        x = (j['x'] as num).toDouble(),
        y = (j['y'] as num).toDouble(),
        real = j['real'] == 1 || j['real'] == true;
}

class Source {
  final String label, text, url;
  const Source(this.label, this.text, this.url);
}

class Area {
  final String id, code, name, par, pop, voters, km, river, wiki;
  final List<District> districts;
  final List<XY> outline;
  final List<FloodZone> zones;
  final List<ReliefCentre> pps;
  final List<Source> extra;
  Area.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        code = j['code'],
        name = j['name'],
        par = j['par'],
        pop = j['pop'],
        voters = j['voters'],
        km = j['km'],
        river = j['river'],
        wiki = j['wiki'],
        districts = (j['D'] as List).map((e) => District.fromJson(e)).toList(),
        outline = _poly(j['OUT']),
        zones = (j['FZ'] as List).map((e) => FloodZone.fromJson(e)).toList(),
        pps = (j['PPS'] as List).map((e) => ReliefCentre.fromJson(e)).toList(),
        extra = _sources(j['extra'] as String? ?? '');

  District? districtAt(double x, double y) {
    for (final d in districts) {
      if (inPoly(x, y, d.poly)) return d;
    }
    return null;
  }

  District? district(String? id) {
    for (final d in districts) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Turns the web app's HTML source note into plain (text, link) pairs.
  static List<Source> _sources(String html) {
    final out = <Source>[];
    final re = RegExp(r'([^<>]*?)<a href="([^"]+)">([^<]+)</a>');
    for (final m in re.allMatches(html.replaceAll(RegExp(r'</?li>'), ''))) {
      out.add(Source(m.group(3)!, m.group(1)!.replaceAll(RegExp(r'^[\s.]+'), '').trim(), m.group(2)!));
    }
    return out;
  }
}

class CaseType {
  final String key, label;
  final int color;
  const CaseType(this.key, this.label, this.color);
}

class Level {
  final String name, text;
  final int color;
  const Level(this.name, this.color, this.text);
}

class Report {
  String id, area, type, title, status, date;
  String? desc, photo, ic;
  double x, y;
  bool pri;
  Report({
    required this.id,
    required this.area,
    required this.type,
    required this.title,
    required this.x,
    required this.y,
    required this.status,
    required this.date,
    this.desc,
    this.photo,
    this.ic,
    this.pri = false,
  });
  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: j['id'],
        area: j['area'],
        type: j['type'],
        title: j['title'],
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        status: j['status'],
        date: j['date'],
        desc: j['desc'],
        photo: j['photo'],
        ic: j['ic'],
        pri: j['pri'] == 1 || j['pri'] == true,
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'area': area,
        'type': type,
        'title': title,
        'x': x,
        'y': y,
        'status': status,
        'date': date,
        if (desc != null && desc!.isNotEmpty) 'desc': desc,
        if (photo != null) 'photo': photo,
        if (ic != null) 'ic': ic,
        'pri': pri ? 1 : 0,
      };
}

class Resident {
  final String name, area, district;
  const Resident(this.name, this.area, this.district);
}

/// Everything bundled in assets/data.json (extracted from the web app).
class AppData {
  final Map<String, Area> areas;
  final Map<String, int> riskColors;
  final Map<String, CaseType> types;
  final List<Map<String, dynamic>> seed;
  final Map<String, Resident> register;
  final List<Level> levels;
  final Map<String, String> bm, when;

  AppData._(this.areas, this.riskColors, this.types, this.seed, this.register, this.levels, this.bm, this.when);

  static int hex(String s) => int.parse('ff${s.substring(1)}', radix: 16);

  static Future<AppData> load() async {
    final j = jsonDecode(await rootBundle.loadString('assets/data.json')) as Map<String, dynamic>;
    return AppData._(
      {for (final e in (j['AREAS'] as Map).entries) e.key as String: Area.fromJson(e.value)},
      {for (final e in (j['RC'] as Map).entries) e.key as String: hex(e.value)},
      {for (final e in (j['TYPES'] as Map).entries) e.key as String: CaseType(e.key, e.value[0], hex(e.value[1]))},
      (j['SEED'] as List).cast<Map<String, dynamic>>(),
      {for (final e in (j['REG'] as Map).entries) e.key as String: Resident(e.value['name'], e.value['a'], e.value['d'])},
      (j['LV'] as List).map((e) => Level(e['n'], hex(e['c']), e['t'])).toList(),
      (j['BM'] as Map).cast<String, String>(),
      (j['WHEN'] as Map).cast<String, String>(),
    );
  }

  String translate(String? t) {
    if (t == null || t.isEmpty) return '';
    for (final e in bm.entries) {
      if (e.key.toLowerCase() == t.toLowerCase()) return e.value;
    }
    return t;
  }
}

const statusLabels = {'new': 'New', 'progress': 'In progress', 'resolved': 'Resolved'};

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

DateTime parseYmd(String s) => DateTime.parse('${s}T00:00:00');
String ymd(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
String fmtDate(String s) {
  final d = parseYmd(s);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

String fmtDay(String s) {
  final d = parseYmd(s);
  return '${_days[d.weekday - 1]} ${d.day}';
}

String fmtTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';
}
