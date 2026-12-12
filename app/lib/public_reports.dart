import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

/// Server that collects public reports. The web build talks to the server it
/// was loaded from; the phone app uses API_BASE (set with
/// `flutter run --dart-define=API_BASE=https://...`).
String get apiBase {
  const fromBuild = String.fromEnvironment('API_BASE');
  if (fromBuild.isNotEmpty) return fromBuild;
  if (kIsWeb) return Uri.base.origin;
  return 'https://tidy-sambal-swv6vbyk.bxcpreview.site';
}

/// A news item or public post that names a place in the DUN.
class PublicItem {
  final String id, area, place, category, title, source, url, published;
  final String? district, caseId;
  final double x, y;
  String status;

  PublicItem.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        area = j['area'],
        district = j['district'],
        place = j['place'],
        x = (j['x'] as num).toDouble(),
        y = (j['y'] as num).toDouble(),
        category = j['category'],
        title = j['title'],
        source = j['source'] ?? '',
        url = j['url'] ?? '',
        published = j['published'] ?? '',
        status = j['status'] ?? 'new',
        caseId = j['case_id'];

  DateTime? get date => DateTime.tryParse(published)?.toLocal();

  bool get isIssue => !const {'politics', 'mention'}.contains(category);
}

const publicCategories = {
  'help': ('Needs help', 0xffe2552f),
  'flood': ('Flooding', 0xff0b7fb0),
  'drain': ('Drain', 0xff7a5cc4),
  'road': ('Road', 0xff8a6d3b),
  'other': ('Other issue', 0xff5b7083),
  'politics': ('Politics', 0xff8a96a0),
  'mention': ('Mention', 0xff8a96a0),
};

/// Maps a public item's category to an app case type.
String caseTypeFor(String category) => const {
      'help': 'help',
      'flood': 'flood',
      'drain': 'drain',
      'road': 'road',
    }[category] ??
    'other';

class PublicApi {
  static Future<({List<PublicItem> items, String? updated})> list(String area, {bool all = false}) async {
    final r = await http
        .get(Uri.parse('$apiBase/api/public?area=$area${all ? '&all=1' : ''}'))
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    return (
      items: (j['items'] as List).map((e) => PublicItem.fromJson(e)).toList(),
      updated: j['updated'] as String?,
    );
  }

  static Future<void> setStatus(String id, String status, {String? caseId}) async {
    final r = await http
        .post(
          Uri.parse('$apiBase/api/public/$id'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'status': status, 'case_id': caseId}),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  }
}
