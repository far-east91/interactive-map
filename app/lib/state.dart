import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'public_reports.dart';
import 'weather.dart';

enum Role { adun, staff, citizen }

class User {
  final Role role;
  final String area;
  final String? ic, district;
  const User(this.role, this.area, {this.ic, this.district});
}

/// All app state, shared by the screens. Mirrors the web app's globals.
class AppState extends ChangeNotifier {
  static const _key = 'adunmap.v3';
  final AppData data;
  final SharedPreferences _prefs;
  late List<Report> items;
  User? user;
  Weather weather = Weather();
  Timer? _wxTimer;

  final layers = <String, bool>{'flood': true, 'pps': true, 'help': true, 'other': true, 'public': true};
  static const layerNames = {
    'flood': 'Flood zones',
    'pps': 'Relief centres',
    'help': 'Help needed',
    'other': 'Other reports',
    'public': 'Public reports',
  };

  // Public reports (news and public posts) for ADUN and staff.
  List<PublicItem> publicItems = [];
  bool publicAll = false, publicLoading = false;
  String? publicError, publicUpdated;

  bool get isOffice => user != null && user!.role != Role.citizen;

  /// Layer keys shown to the current user (residents don't see public reports).
  Iterable<String> get layerKeys => layers.keys.where((k) => k != 'public' || isOffice);
  bool satellite = true;

  AppState(this.data, this._prefs) {
    List<Report>? saved;
    try {
      final raw = _prefs.getString(_key);
      if (raw != null) {
        saved = (jsonDecode(raw) as List).map((e) => Report.fromJson(e)).toList();
      }
    } catch (_) {}
    items = saved ?? data.seed.map(Report.fromJson).toList();
  }

  Area get area => data.areas[user?.area ?? 'duyong']!;
  District? get home => user?.role == Role.citizen ? area.district(user!.district) : null;

  List<Report> get visible => items
      .where((o) =>
          user != null && o.area == user!.area && (user!.role != Role.citizen || o.ic == user!.ic))
      .toList();

  void _save() => _prefs.setString(_key, jsonEncode(items.map((e) => e.toJson()).toList()));

  void login(User u) {
    user = u;
    weather = Weather();
    notifyListeners();
    refreshWeather();
    _wxTimer?.cancel();
    _wxTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      refreshWeather();
      refreshPublic();
    });
    publicItems = [];
    publicError = null;
    refreshPublic();
  }

  Future<void> refreshPublic() async {
    if (!isOffice) return;
    final a = area.id, all = publicAll;
    publicLoading = true;
    notifyListeners();
    try {
      final r = await PublicApi.list(a, all: all);
      if (user == null || area.id != a || publicAll != all) return;
      publicItems = r.items;
      publicUpdated = r.updated;
      publicError = null;
    } catch (e) {
      publicError = 'Could not reach the public reports server.';
    } finally {
      publicLoading = false;
      notifyListeners();
    }
  }

  void setPublicAll(bool v) {
    publicAll = v;
    refreshPublic();
  }

  Future<String?> setPublicStatus(PublicItem it, String status, {String? caseId}) async {
    final old = it.status;
    it.status = status;
    notifyListeners();
    try {
      await PublicApi.setStatus(it.id, status, caseId: caseId);
      return null;
    } catch (_) {
      it.status = old;
      notifyListeners();
      return 'Could not save. Check your connection.';
    }
  }

  /// Turns a public item into a case on the map. Returns the new case.
  Report caseFromPublic(PublicItem it) {
    final d = it.date;
    final o = addReport(
      type: caseTypeFor(it.category),
      title: it.title.length > 80 ? '${it.title.substring(0, 77)}...' : it.title,
      desc: 'From a public report: ${it.source}${d != null ? ', ${fmtDate(ymd(d))}' : ''}. '
          'Pin is at ${it.place}; confirm the exact spot.',
      x: it.x,
      y: it.y,
      link: it.url,
    );
    setPublicStatus(it, 'case', caseId: o.id);
    return o;
  }

  void logout() {
    user = null;
    _wxTimer?.cancel();
    notifyListeners();
  }

  Future<void> refreshWeather() async {
    final a = area, sim = weather.simulate;
    final w = await Weather.load(a, simulate: sim);
    if (user == null || area != a) return;
    w.simulate = weather.simulate;
    weather = w;
    notifyListeners();
  }

  void setSimulate(bool v) {
    weather.simulate = v;
    notifyListeners();
  }

  void toggleLayer(String k) {
    layers[k] = !layers[k]!;
    notifyListeners();
  }

  void toggleSatellite() {
    satellite = !satellite;
    notifyListeners();
  }

  void setStatus(Report o, String s) {
    o.status = s;
    _save();
    notifyListeners();
  }

  void togglePriority(Report o) {
    o.pri = !o.pri;
    _save();
    notifyListeners();
  }

  Report addReport({
    required String type,
    required String title,
    required String desc,
    required double x,
    required double y,
    String? photo,
    String? link,
  }) {
    var n = 300;
    for (final i in items) {
      final v = int.tryParse(i.id.split('-').last) ?? 0;
      if (v > n) n = v;
    }
    final o = Report(
      id: 'R-${n + 1}',
      area: user!.area,
      type: type,
      title: title,
      desc: desc,
      x: x,
      y: y,
      status: 'new',
      date: ymd(DateTime.now()),
      photo: photo,
      link: link,
      ic: user!.role == Role.citizen ? user!.ic : null,
    );
    items.add(o);
    _save();
    notifyListeners();
    return o;
  }

  /// Checks a picked point. Returns an error message, or null if it is fine.
  String? checkPoint(double x, double y) {
    final d = area.districtAt(x, y);
    if (d == null) return 'That spot is outside ${area.name}. Pick a point inside the boundary.';
    if (user!.role == Role.citizen && d.id != user!.district) {
      return 'Please pick a point inside your own area.';
    }
    return null;
  }

  @override
  void dispose() {
    _wxTimer?.cancel();
    super.dispose();
  }
}
