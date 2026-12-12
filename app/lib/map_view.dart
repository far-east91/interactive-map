import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'public_reports.dart';
import 'state.dart';
import 'theme.dart';
import 'weather.dart';

/// 3D-capable map (MapLibre): Esri satellite or OSM street base, OpenFreeMap
/// 3D buildings, and the app's own layers (borders, flood zones, relief
/// centres, cases, report pin, current position).
class AdunMapView extends StatefulWidget {
  final AppState state;
  final bool picking;
  final XY? pin, me;
  final bool threeD, satellite;
  final void Function(Report) onCase;
  final void Function(ReliefCentre) onPps;
  final void Function(FloodZone) onZone;
  final void Function(double x, double y) onPick;
  final void Function(PublicItem) onPublic;
  final Future<void> Function() onReady;

  const AdunMapView({
    super.key,
    required this.state,
    required this.picking,
    required this.pin,
    required this.me,
    required this.threeD,
    required this.satellite,
    required this.onCase,
    required this.onPps,
    required this.onZone,
    required this.onPick,
    required this.onPublic,
    required this.onReady,
  });

  @override
  State<AdunMapView> createState() => AdunMapViewState();
}

const _ofmFonts = 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf';
const _esri = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';

String _style() => jsonEncode({
      'version': 8,
      'glyphs': _ofmFonts,
      'sources': {
        'osm': {
          'type': 'raster',
          'tiles': ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'],
          'tileSize': 256,
          'maxzoom': 19,
          'attribution': '© OpenStreetMap contributors',
        },
        'esri': {
          'type': 'raster',
          'tiles': [_esri],
          'tileSize': 256,
          'maxzoom': 19,
          'attribution': 'Imagery © Esri',
        },
        'ofm': {'type': 'vector', 'url': 'https://tiles.openfreemap.org/planet'},
      },
      'layers': [
        {'id': 'bg', 'type': 'background', 'paint': {'background-color': '#d6ebf3'}},
        {'id': 'osm', 'type': 'raster', 'source': 'osm', 'layout': {'visibility': 'none'}},
        {'id': 'esri', 'type': 'raster', 'source': 'esri'},
        {
          'id': 'roads',
          'type': 'symbol',
          'source': 'ofm',
          'source-layer': 'transportation_name',
          'minzoom': 14,
          'layout': {
            'symbol-placement': 'line',
            'text-field': ['get', 'name'],
            'text-font': ['Noto Sans Regular'],
            'text-size': 12,
          },
          'paint': {'text-color': '#ffffff', 'text-halo-color': 'rgba(0,0,0,0.75)', 'text-halo-width': 1.4},
        },
        {
          'id': 'buildings',
          'type': 'fill-extrusion',
          'source': 'ofm',
          'source-layer': 'building',
          'minzoom': 13,
          'paint': {
            'fill-extrusion-color': [
              'interpolate', ['linear'], ['coalesce', ['get', 'render_height'], 6],
              0, '#e9e3d6', 30, '#d9d2c4', 80, '#c9c2b4',
            ],
            'fill-extrusion-height': ['coalesce', ['get', 'render_height'], 6],
            'fill-extrusion-base': ['coalesce', ['get', 'render_min_height'], 0],
            'fill-extrusion-opacity': 0.88,
          },
        },
      ],
    });

String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
String _hexC(Color c) => _hex(c.toARGB32());

List<List<double>> _ring(List<XY> p) {
  final r = [for (final q in p) [q[0], q[1]]];
  if (r.isNotEmpty && (r.first[0] != r.last[0] || r.first[1] != r.last[1])) r.add(r.first);
  return r;
}

Map<String, dynamic> _poly(List<XY> p, Map<String, dynamic> props, {int? id, List<List<XY>> holes = const []}) => {
      'type': 'Feature',
      'id': ?id,
      'properties': props,
      'geometry': {
        'type': 'Polygon',
        'coordinates': [_ring(p), for (final h in holes) _ring(h)],
      },
    };

Map<String, dynamic> _pt(double x, double y, Map<String, dynamic> props, {int? id}) => {
      'type': 'Feature',
      'id': ?id,
      'properties': props,
      'geometry': {'type': 'Point', 'coordinates': [x, y]},
    };

Map<String, dynamic> _fc(List<Map<String, dynamic>> f) => {'type': 'FeatureCollection', 'features': f};

class AdunMapViewState extends State<AdunMapView> {
  MapLibreMapController? _c;
  bool _ready = false;
  bool _syncing = false, _again = false;
  double _bottomInset = 0;

  // Tap lookup tables, rebuilt on every sync.
  final _cases = <int, Report>{};
  final _pps = <int, ReliefCentre>{};
  final _zones = <int, FloodZone>{};
  final _public = <int, PublicItem>{};

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    s.addListener(_sync);
  }

  @override
  void dispose() {
    s.removeListener(_sync);
    _c?.onFeatureTapped.remove(_onFeature);
    super.dispose();
  }

  @override
  void didUpdateWidget(AdunMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_ready) return;
    if (oldWidget.threeD != widget.threeD) _apply3d(animate: true);
    if (oldWidget.satellite != widget.satellite) {
      _applyBase();
      _sync(); // border colour depends on the base map
    }
    if (oldWidget.pin != widget.pin || oldWidget.me != widget.me) _sync();
  }

  // ------------------------------------------------------------ camera API

  Future<void> setBottomInset(double px) async {
    if (_c == null || (px - _bottomInset).abs() < 12) return;
    _bottomInset = px;
    await _c!.updateContentInsets(EdgeInsets.only(bottom: px));
  }

  Future<void> fitPoly(List<XY> poly, {bool animate = true}) async {
    final c = _c;
    if (c == null) return;
    var minX = 999.0, minY = 999.0, maxX = -999.0, maxY = -999.0;
    for (final q in poly) {
      minX = math.min(minX, q[0]);
      maxX = math.max(maxX, q[0]);
      minY = math.min(minY, q[1]);
      maxY = math.max(maxY, q[1]);
    }
    final u = CameraUpdate.newLatLngBounds(
      LatLngBounds(southwest: LatLng(minY, minX), northeast: LatLng(maxY, maxX)),
      left: 16,
      top: 110,
      right: 60,
      bottom: 24,
    );
    if (animate) {
      await c.animateCamera(u, duration: const Duration(milliseconds: 500));
    } else {
      await c.moveCamera(u);
    }
    if (widget.threeD) await c.animateCamera(CameraUpdate.tiltTo(55), duration: const Duration(milliseconds: 600));
  }

  Future<void> focus(double x, double y, [double zoom = 16.5]) async {
    final c = _c;
    if (c == null) return;
    final cam = c.cameraPosition;
    await c.animateCamera(
      CameraUpdate.newCameraPosition(CameraPosition(
        target: LatLng(y, x),
        zoom: zoom,
        tilt: widget.threeD ? 55 : 0,
        bearing: cam?.bearing ?? 0,
      )),
      duration: const Duration(milliseconds: 700),
    );
  }

  Future<void> zoomBy(double d) async => _c?.animateCamera(d > 0 ? CameraUpdate.zoomIn() : CameraUpdate.zoomOut());

  Future<void> resetNorth() async => _c?.animateCamera(CameraUpdate.bearingTo(0));

  // ------------------------------------------------------------ setup

  Future<Uint8List> _draw(double w, double h, void Function(Canvas c) paint) async {
    const r = 3.0;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(r);
    paint(canvas);
    final img = await rec.endRecording().toImage((w * r).ceil(), (h * r).ceil());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  Future<void> _addImages() async {
    final c = _c!;
    final shadow = Paint()
      ..color = const Color(0x59000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    final white = Paint()..color = Colors.white;
    Future<void> add(String name, double w, double h, void Function(Canvas) p) async =>
        c.addImage(name, await _draw(w, h, p), false, 3);

    void star(Canvas cv, Offset at) {
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final rad = i.isEven ? 6.0 : 2.6;
        final a = -math.pi / 2 + i * math.pi / 5;
        final o = at + Offset(math.cos(a) * rad, math.sin(a) * rad);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      path.close();
      cv.drawPath(path, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2);
      cv.drawPath(path, Paint()..color = C.acc);
    }

    for (final t in s.data.types.values) {
      final col = Paint()..color = Color(t.color);
      for (final pri in [false, true]) {
        final name = 'case-${t.key}${pri ? '-pri' : ''}';
        if (t.key == 'help') {
          await add(name, 36, 36, (cv) {
            const o = Offset(18, 19);
            cv.drawCircle(o + const Offset(0, 1), 11, shadow);
            cv.drawCircle(o, 11, white);
            cv.drawCircle(o, 8.5, col);
            if (pri) star(cv, const Offset(29, 7));
          });
        } else {
          await add(name, 36, 36, (cv) {
            cv.save();
            cv.translate(18, 19);
            cv.rotate(math.pi / 4);
            final rr = RRect.fromRectAndRadius(const Rect.fromLTWH(-8, -8, 16, 16), const Radius.circular(3));
            cv.drawRRect(rr.shift(const Offset(1, 1)), shadow);
            cv.drawRRect(rr, white);
            cv.drawRRect(rr.deflate(2), col);
            cv.restore();
            if (pri) star(cv, const Offset(29, 7));
          });
        }
      }
    }
    for (final real in [true, false]) {
      await add(real ? 'pps-real' : 'pps', 28, 28, (cv) {
        final rr = RRect.fromRectAndRadius(const Rect.fromLTWH(2, 2, 24, 24), const Radius.circular(6));
        cv.drawRRect(rr.shift(const Offset(0, 1)), shadow);
        cv.drawRRect(rr, Paint()..color = C.sea);
        if (!real) cv.drawRRect(rr.deflate(2), white);
        final tp = TextPainter(
          text: TextSpan(
              text: 'P',
              style: TextStyle(color: real ? Colors.white : C.sea, fontSize: 14, fontWeight: FontWeight.w800)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(cv, Offset(14 - tp.width / 2, 14 - tp.height / 2));
      });
    }
    for (final e in publicCategories.entries) {
      await add('pub-${e.key}', 30, 30, (cv) {
        final rr = RRect.fromRectAndRadius(const Rect.fromLTWH(3, 3, 24, 24), const Radius.circular(5));
        cv.drawRRect(rr.shift(const Offset(0, 1)), shadow);
        cv.drawRRect(rr, white);
        cv.drawRRect(rr.deflate(2), Paint()..color = Color(e.value.$2));
        final line = Paint()
          ..color = Colors.white
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        cv.drawRect(const Rect.fromLTWH(9, 9, 6, 5), Paint()..color = Colors.white);
        cv.drawLine(const Offset(17.5, 10), const Offset(21, 10), line);
        cv.drawLine(const Offset(17.5, 13.5), const Offset(21, 13.5), line);
        cv.drawLine(const Offset(9, 17.5), const Offset(21, 17.5), line);
        cv.drawLine(const Offset(9, 21), const Offset(21, 21), line);
      });
    }
    await add('pin', 36, 46, (cv) {
      final p = Path()
        ..moveTo(18, 45)
        ..cubicTo(18, 45, 3, 27, 3, 17)
        ..arcToPoint(const Offset(33, 17), radius: const Radius.circular(15))
        ..cubicTo(33, 27, 18, 45, 18, 45)
        ..close();
      cv.drawPath(p.shift(const Offset(0, 1)), shadow);
      cv.drawPath(p, Paint()..color = C.acc);
      cv.drawPath(p, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2.5);
      cv.drawCircle(const Offset(18, 17), 5.5, white);
    });
  }

  Future<void> _onStyleLoaded() async {
    final c = _c!;
    await _addImages();
    final empty = _fc([]);
    for (final id in ['zones', 'zonesw', 'others', 'districts', 'outline', 'veil', 'labels', 'public', 'pps', 'cases', 'pin', 'me']) {
      await c.addGeoJsonSource(id, empty);
    }
    const below = 'roads';
    await c.addFillLayer('zones', 'zones-fill', const FillLayerProperties(fillColor: ['get', 'color'], fillOpacity: .38),
        belowLayerId: below);
    await c.addLineLayer('zones', 'zones-line',
        const LineLayerProperties(lineColor: ['get', 'color'], lineWidth: 3, lineDasharray: [2.5, 1.5]),
        belowLayerId: below, enableInteraction: false);
    await c.addFillLayer('zonesw', 'zonesw-fill', const FillLayerProperties(fillColor: ['get', 'color'], fillOpacity: .45),
        belowLayerId: below);
    await c.addLineLayer('zonesw', 'zonesw-line', const LineLayerProperties(lineColor: ['get', 'color'], lineWidth: 4),
        belowLayerId: below, enableInteraction: false);
    await c.addFillLayer('others', 'others-fill', const FillLayerProperties(fillColor: '#566a76', fillOpacity: .3),
        belowLayerId: below, enableInteraction: false);
    await c.addLineLayer('districts', 'districts-line',
        const LineLayerProperties(lineColor: '#ffffff', lineWidth: 1.6, lineOpacity: .9, lineDasharray: [2, 2.5]),
        belowLayerId: below, enableInteraction: false);
    await c.addFillLayer('veil', 'veil-fill', const FillLayerProperties(fillColor: '#ffffff', fillOpacity: .55),
        belowLayerId: below, enableInteraction: false);
    await c.addLineLayer('outline', 'outline-line',
        const LineLayerProperties(lineColor: ['get', 'color'], lineWidth: ['get', 'width']),
        belowLayerId: below, enableInteraction: false);
    await c.addSymbolLayer(
        'labels',
        'labels-text',
        const SymbolLayerProperties(
          textField: ['get', 'name'],
          textFont: ['Noto Sans Bold'],
          textSize: 12.5,
          textColor: '#10232e',
          textHaloColor: '#ffffff',
          textHaloWidth: 1.6,
          textAllowOverlap: false,
          textOffset: [0, 1.4],
        ),
        enableInteraction: false);
    await c.addSymbolLayer(
        'public',
        'public-icon',
        const SymbolLayerProperties(iconImage: ['get', 'icon'], iconAllowOverlap: true, iconIgnorePlacement: true));
    await c.addSymbolLayer(
        'pps',
        'pps-icon',
        const SymbolLayerProperties(iconImage: ['get', 'icon'], iconAllowOverlap: true, iconIgnorePlacement: true));
    await c.addSymbolLayer(
        'cases',
        'cases-icon',
        const SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconOpacity: ['get', 'opacity'],
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
          symbolSortKey: ['get', 'sort'],
        ));
    await c.addCircleLayer(
        'me',
        'me-dot',
        const CircleLayerProperties(
          circleRadius: 8,
          circleColor: '#1a73e8',
          circleStrokeColor: '#ffffff',
          circleStrokeWidth: 3,
          circlePitchAlignment: 'map',
        ),
        enableInteraction: false);
    await c.addSymbolLayer(
        'pin',
        'pin-icon',
        const SymbolLayerProperties(
            iconImage: 'pin', iconAnchor: 'bottom', iconAllowOverlap: true, iconIgnorePlacement: true),
        enableInteraction: false);
    c.onFeatureTapped.add(_onFeature);
    _ready = true;
    await _applyBase();
    await _sync();
    await widget.onReady();
    await fitPoly(s.home?.poly ?? s.area.outline, animate: false);
  }

  Future<void> _applyBase() async {
    final c = _c!;
    await c.setLayerVisibility('osm', !widget.satellite);
    await c.setLayerVisibility('esri', widget.satellite);
    await c.setLayerVisibility('roads', widget.satellite);
    await _apply3d(animate: false);
  }

  Future<void> _apply3d({required bool animate}) async {
    final c = _c!;
    await c.setLayerVisibility('buildings', widget.threeD);
    final u = CameraUpdate.tiltTo(widget.threeD ? 55 : 0);
    if (animate) {
      await c.animateCamera(u, duration: const Duration(milliseconds: 700));
      if (!widget.threeD) await c.animateCamera(CameraUpdate.bearingTo(0));
    } else {
      await c.moveCamera(u);
    }
  }

  // ------------------------------------------------------------ data

  /// Pushes the current app state into the map sources. Calls made while a
  /// sync is running are coalesced into one more pass.
  Future<void> _sync() async {
    if (!_ready || !mounted) return;
    if (_syncing) {
      _again = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _again = false;
        await _push();
      } while (_again && mounted);
    } finally {
      _syncing = false;
    }
  }

  Future<void> _push() async {
    final c = _c!, area = s.area, wx = s.weather, data = s.data, home = s.home;
    _cases.clear();
    _pps.clear();
    _zones.clear();
    _public.clear();

    final zones = <Map<String, dynamic>>[], zonesw = <Map<String, dynamic>>[];
    if (s.layers['flood']!) {
      var i = 0;
      for (final z in area.zones) {
        _zones[++i] = z;
        final wl = wx.state == WxState.ok ? wx.zoneLevel(z) : 0;
        if (wl > 0) {
          zonesw.add(_poly(z.poly, {'color': _hex(data.levels[wl].color)}, id: i));
        } else {
          zones.add(_poly(z.poly, {'color': _hex(data.riskColors[z.risk]!)}, id: i));
        }
      }
    }
    final labels = <Map<String, dynamic>>[
      for (final d in area.districts) _pt(d.c[0], d.c[1], {'name': d.name}),
      for (final o in data.areas.values)
        if (o.id != area.id) _pt(centroid(o.outline)[0], centroid(o.outline)[1], {'name': '${o.code} ${o.name}\nLocked'}),
    ];
    var pi = 0;
    final pps = <Map<String, dynamic>>[
      if (s.layers['pps']!)
        for (final p in area.pps) _pt(p.x, p.y, {'icon': p.real ? 'pps-real' : 'pps'}, id: _reg(_pps, ++pi, p)),
    ];
    var ci = 0;
    final cases = <Map<String, dynamic>>[
      for (final o in s.visible)
        if (o.type == 'help' ? s.layers['help']! : s.layers['other']!)
          _pt(o.x, o.y, {
            'icon': 'case-${data.types.containsKey(o.type) ? o.type : 'other'}${o.pri ? '-pri' : ''}',
            'opacity': o.status == 'resolved' ? .5 : 1.0,
            'sort': (o.pri ? 2 : 0) + (o.type == 'help' ? 1 : 0),
          }, id: _reg(_cases, ++ci, o)),
    ];
    final veil = <Map<String, dynamic>>[];
    if (home != null) {
      final ctr = centroid(home.poly);
      const d = 1.5;
      veil.add(_poly([
        [ctr[0] - d, ctr[1] - d],
        [ctr[0] + d, ctr[1] - d],
        [ctr[0] + d, ctr[1] + d],
        [ctr[0] - d, ctr[1] + d],
      ], {}, holes: [home.poly]));
    }
    final outline = <Map<String, dynamic>>[
      _poly(area.outline, {'color': widget.satellite ? '#ffd23f' : '#10232e', 'width': 3.5}),
      if (home != null) _poly(home.poly, {'color': _hexC(C.acc), 'width': 3.5}),
    ];

    await c.setGeoJsonSource('zones', _fc(zones));
    await c.setGeoJsonSource('zonesw', _fc(zonesw));
    await c.setGeoJsonSource('others', _fc([
      for (final o in data.areas.values)
        if (o.id != area.id) _poly(o.outline, {}),
    ]));
    await c.setGeoJsonSource('districts', _fc([for (final d in area.districts) _poly(d.poly, {})]));
    await c.setGeoJsonSource('outline', _fc(outline));
    await c.setGeoJsonSource('veil', _fc(veil));
    await c.setGeoJsonSource('labels', _fc(labels));
    var ui = 0;
    // Several items often name the same place; fan them out a little so each can be tapped.
    final perPlace = <String, int>{};
    final pub = <Map<String, dynamic>>[
      if (s.isOffice && s.layers['public']!)
        for (final it in s.publicItems)
          if (it.status == 'new' && it.isIssue && it.area == area.id)
            () {
              final k = perPlace.update(it.place, (v) => v + 1, ifAbsent: () => 0);
              final a = k * 2.4, r = k == 0 ? 0.0 : 0.00045 + k * 0.00008;
              return _pt(it.x + math.cos(a) * r, it.y + math.sin(a) * r, {
                'icon': publicCategories.containsKey(it.category) ? 'pub-${it.category}' : 'pub-other',
              }, id: _reg(_public, ++ui, it));
            }(),
    ];
    await c.setGeoJsonSource('public', _fc(pub));
    await c.setGeoJsonSource('pps', _fc(pps));
    await c.setGeoJsonSource('cases', _fc(cases));
    await c.setGeoJsonSource('pin', _fc([if (widget.pin != null) _pt(widget.pin![0], widget.pin![1], {})]));
    await c.setGeoJsonSource('me', _fc([if (widget.me != null) _pt(widget.me![0], widget.me![1], {})]));
  }

  int _reg<T>(Map<int, T> m, int id, T v) {
    m[id] = v;
    return id;
  }

  // ------------------------------------------------------------ taps

  void _onFeature(math.Point<double> p, LatLng ll, String id, String layerId, Annotation? _) {
    final n = int.tryParse(id) ?? double.tryParse(id)?.toInt();
    if (widget.picking) return widget.onPick(ll.longitude, ll.latitude);
    if (n == null) return;
    switch (layerId) {
      case 'cases-icon':
        final o = _cases[n];
        if (o != null) widget.onCase(o);
      case 'public-icon':
        final o = _public[n];
        if (o != null) widget.onPublic(o);
      case 'pps-icon':
        final o = _pps[n];
        if (o != null) widget.onPps(o);
      case 'zones-fill' || 'zonesw-fill':
        final o = _zones[n];
        if (o != null) widget.onZone(o);
    }
  }

  void _onMapClick(math.Point<double> p, LatLng ll) {
    if (widget.picking) widget.onPick(ll.longitude, ll.latitude);
  }

  @override
  Widget build(BuildContext context) {
    final fit = s.home?.poly ?? s.area.outline;
    final ctr = centroid(fit);
    return MapLibreMap(
      styleString: _style(),
      initialCameraPosition: CameraPosition(target: LatLng(ctr[1], ctr[0]), zoom: 13.5, tilt: widget.threeD ? 55 : 0),
      onMapCreated: (c) => _c = c,
      onStyleLoadedCallback: _onStyleLoaded,
      onMapClick: _onMapClick,
      trackCameraPosition: true,
      compassEnabled: false,
      logoEnabled: false,
      attributionEnabled: false, // shown by the home screen above the sheet
      rotateGesturesEnabled: true,
      tiltGesturesEnabled: true,
      minMaxZoomPreference: const MinMaxZoomPreference(10, 19.5),
      featureTapsTriggersMapClick: false,
    );
  }
}
