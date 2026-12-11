import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'panels.dart';
import 'state.dart';
import 'theme.dart';
import 'weather.dart';

class HomeScreen extends StatefulWidget {
  final AppState state;
  const HomeScreen({super.key, required this.state});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _sheetMin = .1, _sheetMid = .45, _sheetMax = 1.0;
  final map = MapController();
  final sheet = DraggableScrollableController();
  final sheetExtent = ValueNotifier<double>(_sheetMid);
  int tab = 0;
  bool picking = false;
  XY? pin;
  LatLng? me;

  // Cases filters
  String? fType, fStatus;

  // Report form
  final formKey = GlobalKey<FormState>();
  String rType = 'help';
  final rTitle = TextEditingController(), rDesc = TextEditingController(), rPhone = TextEditingController();
  String? photo, rErr;
  bool locating = false;

  AppState get s => widget.state;
  Area get area => s.area;

  bool _wide(BuildContext c) => MediaQuery.sizeOf(c).width >= 860;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) tab = int.tryParse(Uri.base.queryParameters['tab'] ?? '')?.clamp(0, 2) ?? 0;
    // Re-fit once the real map size and sheet height are known.
    for (final ms in [60, 400]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (mounted) _fitPoly(s.home?.poly ?? area.outline);
      });
    }
  }

  @override
  void dispose() {
    sheet.dispose();
    rTitle.dispose();
    rDesc.dispose();
    rPhone.dispose();
    super.dispose();
  }

  void _sheetTo(double v) {
    if (sheet.isAttached) {
      sheet.animateTo(v, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
    }
  }

  /// Visible map height not covered by the sheet, in pixels from the top.
  double _coveredBottom(BuildContext c) =>
      _wide(c) ? 0 : sheetExtent.value * (MediaQuery.sizeOf(c).height - kToolbarHeight - MediaQuery.paddingOf(c).top);

  void _focus(double x, double y, [double zoom = 16]) {
    // Shift the target up so it sits in the middle of the part of the map the sheet leaves visible.
    map.move(LatLng(y, x), zoom, offset: Offset(0, -_coveredBottom(context) / 2));
  }

  void _fitPoly(List<XY> poly) {
    map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(lp(poly)),
      padding: EdgeInsets.fromLTRB(16, 110, 60, _coveredBottom(context) + 28),
    ));
  }

  void _openCase(Report o) {
    _focus(o.x, o.y);
    showCase(context, s, o);
  }

  void _onMapTap(LatLng p) {
    if (picking) return _pickAt(p.longitude, p.latitude);
    if (s.layers['flood']!) {
      for (final z in area.zones) {
        if (inPoly(p.longitude, p.latitude, z.poly)) {
          showZone(context, s, z);
          return;
        }
      }
    }
  }

  void _pickAt(double x, double y) {
    final err = s.checkPoint(x, y);
    setState(() {
      if (err == null) {
        pin = [x, y];
        rErr = null;
      } else {
        rErr = err;
      }
      picking = false;
      tab = 2;
    });
    _sheetTo(_sheetMid);
  }

  void _startPicking() {
    FocusScope.of(context).unfocus();
    setState(() => picking = true);
    _sheetTo(_sheetMin);
  }

  Future<LatLng?> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _toast('Location is turned off on this phone.');
        return null;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _toast('Allow location access in Settings to use your position.');
        return null;
      }
      final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)));
      final ll = LatLng(p.latitude, p.longitude);
      setState(() => me = ll);
      return ll;
    } catch (_) {
      _toast('Could not get your location.');
      return null;
    }
  }

  Future<void> _myLocation() async {
    final p = await _locate();
    if (p != null && mounted) _focus(p.longitude, p.latitude, 16);
  }

  Future<void> _useMyLocationForReport() async {
    setState(() => locating = true);
    final p = await _locate();
    if (!mounted) return;
    setState(() => locating = false);
    if (p == null) return;
    final err = s.checkPoint(p.longitude, p.latitude);
    setState(() {
      if (err == null) {
        pin = [p.longitude, p.latitude];
        rErr = null;
      } else {
        rErr = 'Your current location is outside ${s.user!.role == Role.citizen ? 'your area' : area.name}. '
            'Use "Pick on map" instead.';
      }
    });
    if (err == null) _focus(p.longitude, p.latitude, 16);
  }

  Future<void> _photo(ImageSource src) async {
    try {
      final f = await ImagePicker().pickImage(source: src, maxWidth: 640, maxHeight: 640, imageQuality: 70);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      setState(() => photo = toDataUrl(bytes));
    } catch (_) {
      _toast(src == ImageSource.camera ? 'Could not open the camera.' : 'Could not open your photos.');
    }
  }

  void _send() {
    if (!formKey.currentState!.validate()) return;
    if (pin == null) return setState(() => rErr = 'Pick the location on the map first.');
    final o = s.addReport(
      type: rType,
      title: rTitle.text.trim(),
      desc: rDesc.text.trim(),
      x: pin![0],
      y: pin![1],
      photo: photo,
    );
    FocusScope.of(context).unfocus();
    setState(() {
      rTitle.clear();
      rDesc.clear();
      rPhone.clear();
      photo = null;
      pin = null;
      rErr = null;
      tab = 1;
    });
    _sheetTo(_sheetMid);
    _toast('Report ${o.id} sent to the ADUN office.');
    _openCase(o);
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));
  }

  // ---------------------------------------------------------------- map

  List<Widget> _mapLayers() {
    final home = s.home, wx = s.weather, data = s.data;
    final grey = const Color(0xFF566A76);
    return [
      if (s.satellite)
        TileLayer(
          urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
          userAgentPackageName: 'my.adunmap.adun_map',
          maxZoom: 19,
        )
      else
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'my.adunmap.adun_map',
          maxZoom: 19,
        ),
      PolygonLayer(polygons: [
        if (s.layers['flood']!)
          for (final z in area.zones)
            if (wx.state == WxState.ok && wx.zoneLevel(z) > 0)
              Polygon(
                points: lp(z.poly),
                color: Color(data.levels[wx.zoneLevel(z)].color).withValues(alpha: .45),
                borderColor: Color(data.levels[wx.zoneLevel(z)].color),
                borderStrokeWidth: 4,
              )
            else
              Polygon(
                points: lp(z.poly),
                color: Color(data.riskColors[z.risk]!).withValues(alpha: .3),
                borderColor: Color(data.riskColors[z.risk]!),
                borderStrokeWidth: 2,
                pattern: StrokePattern.dashed(segments: [6, 4]),
              ),
        for (final d in area.districts)
          Polygon(
            points: lp(d.poly),
            borderColor: grey,
            borderStrokeWidth: 1.5,
            pattern: StrokePattern.dashed(segments: [3, 5]),
          ),
        for (final o in data.areas.values)
          if (o.id != area.id)
            Polygon(points: lp(o.outline), color: grey.withValues(alpha: .18), borderColor: grey, borderStrokeWidth: 1.5),
        Polygon(points: lp(area.outline), borderColor: C.ink, borderStrokeWidth: 3),
        if (home != null) ...[
          Polygon(
            points: _veil(home.poly),
            holePointsList: [lp(home.poly)],
            color: Colors.white.withValues(alpha: .6),
          ),
          Polygon(points: lp(home.poly), borderColor: C.acc, borderStrokeWidth: 3),
        ],
      ]),
      MarkerLayer(markers: [
        for (final d in area.districts)
          Marker(point: ll(d.c), width: 170, height: 22, child: IgnorePointer(child: _label(d.name))),
        for (final o in data.areas.values)
          if (o.id != area.id)
            Marker(
              point: ll(centroid(o.outline)),
              width: 170,
              height: 40,
              child: IgnorePointer(child: _label('${o.code} ${o.name}\nLocked')),
            ),
      ]),
      MarkerLayer(markers: [
        if (s.layers['pps']!)
          for (final p in area.pps)
            Marker(
              point: LatLng(p.y, p.x),
              width: 44,
              height: 44,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => picking ? _pickAt(p.x, p.y) : showPps(context, p),
                child: Center(child: ppsBadge(p.real, 24)),
              ),
            ),
        for (final o in s.visible)
          if (o.type == 'help' ? s.layers['help']! : s.layers['other']!)
            Marker(
              point: LatLng(o.y, o.x),
              width: 44,
              height: 44,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => picking ? _pickAt(o.x, o.y) : _openCase(o),
                child: Opacity(opacity: o.status == 'resolved' ? .5 : 1, child: _caseMarker(o)),
              ),
            ),
        if (me != null)
          Marker(
            point: me!,
            width: 22,
            height: 22,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1A73E8),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
              ),
            ),
          ),
        if (pin != null)
          Marker(
            point: ll(pin!),
            width: 40,
            height: 40,
            alignment: Alignment.topCenter,
            child: const IgnorePointer(
              child: Icon(Icons.location_on, color: C.acc, size: 40, shadows: [Shadow(blurRadius: 6, color: Colors.black38)]),
            ),
          ),
      ]),
      // Attribution and scale, kept just above the bottom sheet.
      ValueListenableBuilder(
        valueListenable: sheetExtent,
        builder: (ctx, _, _) => Padding(
          padding: EdgeInsets.only(bottom: _coveredBottom(ctx) + 4, left: 6, right: 6),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .85), borderRadius: BorderRadius.circular(4)),
                  child: Text(s.satellite ? 'Imagery © Esri' : '© OpenStreetMap contributors',
                      style: const TextStyle(fontSize: 11, color: C.ink)),
                ),
              ),
              const Spacer(),
              const SizedBox(
                width: 110,
                height: 30,
                child: Scalebar(
                  alignment: Alignment.bottomRight,
                  padding: EdgeInsets.zero,
                  textStyle: TextStyle(color: C.ink, fontSize: 11, fontWeight: FontWeight.w600),
                  lineColor: C.ink,
                  strokeWidth: 1.5,
                  lineHeight: 4,
                ),
              ),
            ]),
          ),
        ),
      ),
    ];
  }

  /// A large rectangle around [poly] (wound opposite to it) used as the
  /// "everything outside your district" veil.
  List<LatLng> _veil(List<XY> poly) {
    final c = centroid(poly);
    const d = 1.5;
    return [
      LatLng(c[1] - d, c[0] - d),
      LatLng(c[1] - d, c[0] + d),
      LatLng(c[1] + d, c[0] + d),
      LatLng(c[1] + d, c[0] - d),
    ];
  }

  Widget _label(String t) => Center(
        child: Text(
          t,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: C.ink,
            height: 1.2,
            shadows: [Shadow(color: Colors.white, blurRadius: 3), Shadow(color: Colors.white, blurRadius: 3)],
          ),
        ),
      );

  Widget _caseMarker(Report o) {
    final c = Color(s.data.types[o.type]?.color ?? 0xff5b7083);
    final help = o.type == 'help';
    final dotW = Container(
      width: help ? 20 : 15,
      height: help ? 20 : 15,
      decoration: BoxDecoration(
        color: c,
        shape: help ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: help ? null : BorderRadius.circular(3),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 4, offset: Offset(0, 1))],
      ),
    );
    return Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
      help ? dotW : Transform.rotate(angle: .785, child: dotW),
      if (o.pri)
        const Positioned(
          top: 0,
          left: 24,
          child: Text('★', style: TextStyle(color: C.acc, fontSize: 15, shadows: [Shadow(color: Colors.white, blurRadius: 2)])),
        ),
    ]);
  }

  Widget _mapStack(BuildContext context) {
    final fitPoly = s.home?.poly ?? area.outline;
    return Stack(children: [
      FlutterMap(
        mapController: map,
        options: MapOptions(
          initialCameraFit: CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(lp(fitPoly)),
            padding: EdgeInsets.fromLTRB(16, 110, 60, _coveredBottom(context) + 28),
          ),
          minZoom: 10,
          maxZoom: 19,
          backgroundColor: C.sea2,
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
          onTap: (_, p) => _onMapTap(p),
        ),
        children: _mapLayers(),
      ),
      // Layer toggles
      Positioned(
        top: 8,
        left: 8,
        right: 64,
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in s.layers.keys)
            Material(
              color: Colors.white,
              elevation: 2,
              shadowColor: Colors.black38,
              borderRadius: BorderRadius.circular(99),
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => s.toggleLayer(k),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(s.layers[k]! ? Icons.check_circle_rounded : Icons.circle_outlined,
                        size: 16, color: s.layers[k]! ? C.sea : C.mut),
                    const SizedBox(width: 5),
                    Text(AppState.layerNames[k]!,
                        style: TextStyle(fontSize: 13, color: s.layers[k]! ? C.ink : C.mut)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      // Map controls
      Positioned(
        top: 8,
        right: 8,
        child: Column(children: [
          _ctl(s.satellite ? Icons.map_rounded : Icons.satellite_alt_rounded,
              s.satellite ? 'Street map' : 'Satellite', s.toggleSatellite),
          const SizedBox(height: 8),
          _ctl(Icons.add_rounded, 'Zoom in', () => map.move(map.camera.center, map.camera.zoom + 1)),
          const SizedBox(height: 6),
          _ctl(Icons.remove_rounded, 'Zoom out', () => map.move(map.camera.center, map.camera.zoom - 1)),
          const SizedBox(height: 8),
          _ctl(Icons.my_location_rounded, 'My location', _myLocation),
          const SizedBox(height: 6),
          _ctl(Icons.crop_free_rounded, 'Show whole area', () => _fitPoly(fitPoly)),
        ]),
      ),
      if (picking)
        Positioned(
          top: 110,
          left: 0,
          right: 0,
          child: Center(
            child: Material(
              color: C.acc,
              elevation: 4,
              borderRadius: BorderRadius.circular(99),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Tap the map to place the report',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  TextButton(
                    onPressed: () {
                      setState(() => picking = false);
                      _sheetTo(_sheetMid);
                    },
                    child: const Text('Cancel', style: TextStyle(color: Colors.white, decoration: TextDecoration.underline)),
                  ),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }

  Widget _ctl(IconData i, String tip, VoidCallback onTap) => Material(
        color: Colors.white,
        elevation: 2,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Tooltip(message: tip, child: SizedBox(width: 44, height: 44, child: Icon(i, color: C.ink))),
        ),
      );

  // ---------------------------------------------------------------- panel

  Widget _tabs() {
    const labels = ['Overview', 'Cases', 'Report'];
    return Row(children: [
      for (var i = 0; i < 3; i++)
        Expanded(
          child: InkWell(
            onTap: () {
              setState(() => tab = i);
              if (!_wide(context) && sheetExtent.value < .3) _sheetTo(_sheetMid);
            },
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tab == i ? C.acc : C.line, width: tab == i ? 3 : 1)),
              ),
              child: Text(
                i == 1 && s.user?.role == Role.citizen ? 'My reports' : labels[i],
                style: TextStyle(fontWeight: FontWeight.w600, color: tab == i ? C.ink : C.mut),
              ),
            ),
          ),
        ),
    ]);
  }

  List<Widget> _overview() {
    final home = s.home, v = s.visible;
    final openHelp = v.where((o) => o.type == 'help' && o.status != 'resolved').length;
    final newC = v.where((o) => o.status == 'new').length;
    final zones = area.zones.where((z) => home == null || z.touches(home)).toList();
    return [
      if (home != null) ...[
        h2('Your area: ${home.name}'),
        Text('Polling district ${home.code}. Voting centre ${home.school}.', style: mutStyle),
        Lock(
            child: Text('Signed in with IC ending ${s.user!.ic!.substring(8)}. '
                'You see your own polling district and your own reports only.')),
      ] else ...[
        h2('$openHelp households still need help in ${area.name}'),
        Text('${area.code} ${area.name}, inside ${area.par}. ${area.km} km².', style: mutStyle),
        Lock(child: Text('Access limited to ${area.code} ${area.name}. Other seats are locked for this account.')),
      ],
      WeatherCard(state: s, home: home),
      if (home != null)
        kpiGrid([
          kpi('${v.length}', 'your reports'),
          kpi('${v.where((o) => o.status != 'resolved').length}', 'still open'),
        ])
      else
        kpiGrid([
          kpi('$openHelp', 'open help cases', hot: true),
          kpi('$newC', 'new, not yet seen'),
          kpi(area.pop, 'residents (DOSM 2024)'),
          kpi(area.voters, 'voters (2021)'),
        ]),
      h3(area.river),
      const Gauge(),
      h3('Flood zones'),
      if (zones.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('No mapped flood zone in your area.', style: mutStyle)),
      for (final z in zones)
        ListRow(
          lead: dot(Color(s.data.riskColors[z.risk]!)),
          title: z.name,
          sub: '${z.risk} risk',
          onTap: () {
            _fitPoly(z.poly);
            showZone(context, s, z);
          },
        ),
      h3('Relief centres (PPS)'),
      for (final p in area.pps)
        ListRow(
          lead: dot(p.real ? C.sea : C.line, border: C.sea),
          title: p.name,
          sub: p.state,
          onTap: () {
            _focus(p.x, p.y);
            showPps(context, p);
          },
        ),
      const SizedBox(height: 12),
      const Text('DUN borders: official SPR data. Polling-area lines, flood zones and sites are estimates.',
          style: mutStyle),
      if (home == null) ...[const SizedBox(height: 6), Sources(area: area)],
    ];
  }

  List<Widget> _cases() {
    final types = s.data.types;
    final v = s.visible.where((o) => (fType == null || o.type == fType) && (fStatus == null || o.status == fStatus)).toList()
      ..sort((a, b) {
        final p = (b.pri ? 1 : 0) - (a.pri ? 1 : 0);
        return p != 0 ? p : b.date.compareTo(a.date);
      });
    return [
      h2(s.user!.role == Role.citizen ? 'My reports' : 'Case tracker'),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String?>(
            initialValue: fType,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Type'),
            items: [
              const DropdownMenuItem(value: null, child: Text('All types')),
              for (final t in types.values) DropdownMenuItem(value: t.key, child: Text(t.label)),
            ],
            onChanged: (x) => setState(() => fType = x),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButtonFormField<String?>(
            initialValue: fStatus,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [
              const DropdownMenuItem(value: null, child: Text('All statuses')),
              for (final e in statusLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (x) => setState(() => fStatus = x),
          ),
        ),
      ]),
      const SizedBox(height: 6),
      if (v.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('No reports yet. Use the Report tab to send one.', style: mutStyle),
        ),
      for (final o in v)
        ListRow(
          lead: dot(Color(types[o.type]?.color ?? 0xff5b7083)),
          title: '${o.pri ? '★ ' : ''}${o.title}',
          sub: '${o.id} · ${area.districtAt(o.x, o.y)?.name ?? ''} · ${fmtDate(o.date)}',
          trail: Padding(padding: const EdgeInsets.only(top: 2), child: Pill(statusLabels[o.status] ?? '', statusColor(o.status))),
          onTap: () => _openCase(o),
        ),
    ];
  }

  List<Widget> _report() {
    final pinD = pin == null ? null : area.districtAt(pin![0], pin![1]);
    void expand() {
      if (!_wide(context)) _sheetTo(_sheetMax);
    }

    const lbl = TextStyle(fontWeight: FontWeight.w600, fontSize: 14);
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: lbl));
    return [
      h2('Report a problem'),
      const Text("Goes to the ADUN's office. Your report is only visible to you and the office.", style: mutStyle),
      Form(
        key: formKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          label('What is it?'),
          DropdownButtonFormField<String>(
            initialValue: rType,
            isExpanded: true,
            items: [for (final t in s.data.types.values) DropdownMenuItem(value: t.key, child: Text(t.label))],
            onChanged: (x) => setState(() => rType = x!),
          ),
          label('Short title'),
          TextFormField(
            controller: rTitle,
            maxLength: 80,
            onTap: expand,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'e.g. Water entering house after rain', counterText: ''),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Give the report a short title.' : null,
          ),
          label('Details'),
          TextFormField(
            controller: rDesc,
            maxLength: 600,
            minLines: 3,
            maxLines: 6,
            onTap: expand,
            decoration: const InputDecoration(hintText: 'Who is affected, how bad, since when', counterText: ''),
          ),
          label('Photo (optional)'),
          if (photo != null)
            Stack(children: [
              photoOf(photo!),
              Positioned(
                top: 6,
                right: 6,
                child: IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  tooltip: 'Remove photo',
                  onPressed: () => setState(() => photo = null),
                ),
              ),
            ])
          else
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: const Text('Camera'),
                  onPressed: () => _photo(ImageSource.camera),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.photo_library_rounded),
                  label: const Text('Photos'),
                  onPressed: () => _photo(ImageSource.gallery),
                ),
              ),
            ]),
          label('Location'),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.touch_app_rounded),
                label: const Text('Pick on map'),
                onPressed: _startPicking,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                icon: locating
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.my_location_rounded),
                label: const Text('I am here'),
                onPressed: locating ? null : _useMyLocationForReport,
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Icon(pin == null ? Icons.location_off_outlined : Icons.location_on_rounded,
                size: 18, color: pin == null ? C.mut : C.acc),
            const SizedBox(width: 6),
            Text(pin == null ? 'Not set' : '${pinD?.name ?? ''} (pin placed)', style: mutStyle),
          ]),
          label('Phone (optional)'),
          TextFormField(
            controller: rPhone,
            maxLength: 20,
            onTap: expand,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(hintText: '01x-xxx xxxx', counterText: ''),
          ),
          if (rErr != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(rErr!, style: const TextStyle(color: C.acc, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            icon: const Icon(Icons.send_rounded),
            label: const Text('Send report'),
            onPressed: _send,
          ),
        ]),
      ),
    ];
  }

  Widget _panel({ScrollController? controller, bool handle = false}) {
    final body = switch (tab) { 0 => _overview(), 1 => _cases(), _ => _report() };
    return CustomScrollView(
      controller: controller,
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _Header(
            height: handle ? 70 : 48,
            child: Container(
              color: Colors.white,
              child: Column(children: [
                if (handle)
                  GestureDetector(
                    onTap: () => _sheetTo(sheetExtent.value < .3 ? _sheetMid : _sheetMin),
                    child: Container(
                      height: 22,
                      alignment: Alignment.center,
                      color: Colors.white,
                      child: Container(
                          width: 40, height: 5, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(3))),
                    ),
                  ),
                _tabs(),
              ]),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 28 + MediaQuery.paddingOf(context).bottom),
          sliver: SliverList.list(children: body),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final u = s.user;
        if (u == null) return const SizedBox();
        final who = switch (u.role) {
          Role.adun => 'Signed in as ADUN, ${area.code} ${area.name}',
          Role.staff => 'Signed in as ADUN office staff, ${area.name}',
          Role.citizen => 'Resident, ${s.home?.name}, ${area.name}',
        };
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${area.name} area map', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white)),
              Text(who, style: TextStyle(fontSize: 12.5, color: Colors.white.withValues(alpha: .85))),
            ]),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.transparent,
                    side: BorderSide(color: Colors.white.withValues(alpha: .45)),
                    minimumSize: const Size(44, 36),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: s.logout,
                  child: const Text('Switch user', style: TextStyle(fontSize: 13)),
                ),
              ),
            ],
          ),
          body: _wide(context)
              ? Row(children: [
                  Expanded(child: _mapStack(context)),
                  const VerticalDivider(width: 1, color: C.line),
                  SizedBox(width: 440, child: _panel()),
                ])
              : Stack(children: [
                  Positioned.fill(child: _mapStack(context)),
                  NotificationListener<DraggableScrollableNotification>(
                    onNotification: (n) {
                      sheetExtent.value = n.extent;
                      return false;
                    },
                    child: DraggableScrollableSheet(
                      controller: sheet,
                      initialChildSize: _sheetMid,
                      minChildSize: _sheetMin,
                      maxChildSize: _sheetMax,
                      snap: true,
                      snapSizes: const [_sheetMid],
                      builder: (context, sc) => Material(
                        color: Colors.white,
                        elevation: 12,
                        shadowColor: Colors.black54,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                        clipBehavior: Clip.antiAlias,
                        child: _panel(controller: sc, handle: true),
                      ),
                    ),
                  ),
                ]),
        );
      },
    );
  }
}

class _Header extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;
  _Header({required this.height, required this.child});
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => child;
  @override
  bool shouldRebuild(_Header old) => true;
}
