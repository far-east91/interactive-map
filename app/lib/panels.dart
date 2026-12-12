import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import 'public_reports.dart';
import 'state.dart';
import 'theme.dart';
import 'weather.dart';

Widget h2(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(t, style: const TextStyle(fontSize: 22, height: 1.15, fontWeight: FontWeight.w800)),
    );
Widget h3(String t) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
    );

class Lock extends StatelessWidget {
  final Widget child;
  final Color? edge;
  const Lock({super.key, required this.child, this.edge});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: C.card,
          borderRadius: BorderRadius.circular(8),
          border: edge == null ? null : Border(left: BorderSide(color: edge!, width: 4)),
        ),
        child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 13), child: child),
      );
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  const Pill(this.text, this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

Widget dot(Color c, {Color? border}) => Container(
      width: 12,
      height: 12,
      margin: const EdgeInsets.only(top: 5),
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        border: border == null ? null : Border.all(color: border, width: 2),
      ),
    );

class ListRow extends StatelessWidget {
  final Widget lead;
  final String title;
  final String sub;
  final Widget? trail;
  final VoidCallback onTap;
  final int? maxLines;
  const ListRow(
      {super.key, required this.lead, required this.title, required this.sub, this.trail, required this.onTap, this.maxLines});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            lead,
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    maxLines: maxLines,
                    overflow: maxLines == null ? null : TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(sub, style: mutStyle),
              ]),
            ),
            if (trail != null) ...[const SizedBox(width: 8), trail!],
          ]),
        ),
      );
}

Widget kpi(String big, String label, {bool hot = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: hot ? C.hot : C.card, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(big,
            style: TextStyle(
                fontSize: 26, height: 1.1, fontWeight: FontWeight.w800, color: hot ? const Color(0xFF4A1606) : C.ink)),
        Text(label, style: TextStyle(color: hot ? const Color(0xFF4A1606) : C.ink)),
      ]),
    );

Widget kpiGrid(List<Widget> cells) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(children: [
        for (var i = 0; i < cells.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: cells[i]),
                const SizedBox(width: 8),
                Expanded(child: i + 1 < cells.length ? cells[i + 1] : const SizedBox()),
              ]),
            ),
          ),
      ]),
    );

Widget photoOf(String dataUrl) {
  try {
    final bytes = UriData.parse(dataUrl).contentAsBytes();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
    );
  } catch (_) {
    return const SizedBox();
  }
}

String toDataUrl(List<int> jpeg) => 'data:image/jpeg;base64,${base64Encode(jpeg)}';

/// Flood early warning card (Overview tab).
class WeatherCard extends StatelessWidget {
  final AppState state;
  final District? home;
  const WeatherCard({super.key, required this.state, this.home});

  @override
  Widget build(BuildContext context) {
    final wx = state.weather, data = state.data, area = state.area;
    if (wx.state != WxState.ok) {
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Flood early warning', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          if (wx.state == WxState.loading)
            const Row(children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Expanded(child: Text('Loading forecast from MET Malaysia and Open-Meteo...', style: mutStyle)),
            ])
          else ...[
            const Text('Could not reach the forecast services. Check your connection.'),
            TextButton(onPressed: state.refreshWeather, child: const Text('Try again')),
          ],
        ]),
      );
    }
    final al = wx.areaLevel(), lv = data.levels[al];
    final zs = area.zones
        .where((z) => home == null || z.touches(home!))
        .map((z) => (z: z, l: wx.zoneLevel(z)))
        .where((o) => o.l > 0)
        .toList()
      ..sort((a, b) => b.l - a.l);
    final risk = home != null
        ? <Report>[]
        : state.visible
            .where((o) =>
                o.type == 'help' &&
                o.status != 'resolved' &&
                area.zones.any((z) => wx.zoneLevel(z) >= 2 && inPoly(o.x, o.y, z.poly)))
            .toList();
    final pps = area.pps.firstWhere((p) => p.real, orElse: () => area.pps.first);
    const w = TextStyle(color: Colors.white, fontSize: 14);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Color(lv.color), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(al > 0 ? '${lv.name}: flooding possible in the next 3 days' : 'No flood threat in the next 3 days',
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(lv.text, style: w),
          if (zs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(TextSpan(style: w, children: [
                TextSpan(
                    text: '${zs.length} flood zone${zs.length > 1 ? 's' : ''} to watch${home != null ? ' near you' : ''}: ',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                TextSpan(text: '${zs.map((o) => '${o.z.name} (${data.levels[o.l].name})').join(', ')}.'),
              ])),
            ),
          if (risk.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(TextSpan(style: w, children: [
                TextSpan(
                    text: '${risk.length} household${risk.length > 1 ? 's' : ''} needing help sit in alert zones. ',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                TextSpan(text: 'Contact them first. Nearest relief centre: ${pps.name}.'),
              ])),
            ),
        ]),
      ),
      if (wx.warnings.isNotEmpty)
        Lock(
          edge: const Color(0xFFC62828),
          child: Text.rich(TextSpan(children: [
            const TextSpan(text: 'MET Malaysia warning: ', style: TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: wx.warnings.join('; ')),
          ])),
        ),
      const SizedBox(height: 10),
      SizedBox(
        height: 132,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: wx.days.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final d = wx.days[i], l = wx.dayLevel(d), c = Color(data.levels[l].color);
            final met = data.translate(d.met);
            final when = d.when != null ? (data.when[d.when] ?? '') : '';
            return Container(
              width: 96,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: C.card,
                borderRadius: BorderRadius.circular(10),
                border: Border(top: BorderSide(color: c, width: 5)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.i == 0 ? 'Today' : fmtDay(d.date),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                Text('${wx.rainOf(d).toStringAsFixed(0)} mm',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                Expanded(
                  child: Text('${met.isEmpty ? 'No MET forecast' : met}${when.isNotEmpty ? ', $when' : ''}',
                      style: const TextStyle(fontSize: 11.5, height: 1.3), overflow: TextOverflow.fade),
                ),
                Text(data.levels[l].name, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12)),
              ]),
            );
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
            'Rain totals: Open-Meteo forecast for this area. Text forecast and warnings: MET Malaysia via '
            'data.gov.my (Melaka Tengah). Updated ${fmtTime(wx.at!)}. Warning levels use starter thresholds '
            '(15, 30 and 60 mm a day) to be tuned with JPS.',
            style: mutStyle),
      ),
      if (home == null)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: wx.simulate,
          onChanged: state.setSimulate,
          title: const Text('Simulate heavy rain today and tomorrow (demo only)', style: TextStyle(fontSize: 13)),
        ),
    ]);
  }
}

class Gauge extends StatelessWidget {
  const Gauge({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('1.8 m', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            Pill('Normal', C.sea),
          ]),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (_, c) => Stack(clipBehavior: Clip.none, children: [
              Container(
                height: 14,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  gradient: const LinearGradient(
                    colors: [C.sea2, C.sea2, Color(0xFFFFE2A8), Color(0xFFFFE2A8), Color(0xFFFFC2B0), Color(0xFFFFC2B0)],
                    stops: [0, .66, .66, .83, .83, 1],
                  ),
                ),
              ),
              Positioned(
                left: c.maxWidth * 1.8 / 3.5 - 2,
                top: -4,
                bottom: -4,
                child: Container(
                    width: 4, decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(2))),
              ),
            ]),
          ),
          const SizedBox(height: 6),
          const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('Normal', style: mutStyle),
            Text('Alert 2.3 m', style: mutStyle),
            Text('Danger 2.9 m', style: mutStyle),
          ]),
          const SizedBox(height: 6),
          const Text('Sample reading. A live version would pull JPS telemetry from publicinfobanjir.water.gov.my.',
              style: mutStyle),
        ]),
      );
}

Widget link(String text, String url) => InkWell(
      onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      child: Text(text, style: const TextStyle(color: C.sea, decoration: TextDecoration.underline)),
    );

class Sources extends StatelessWidget {
  final Area area;
  const Sources({super.key, required this.area});
  @override
  Widget build(BuildContext context) {
    Widget li(List<Widget> parts) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DefaultTextStyle.merge(
            style: mutStyle,
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: parts),
          ),
        );
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: const Text('Data sources and what is sample', style: TextStyle(fontWeight: FontWeight.w800)),
        children: [
          li([const Text('Population: '), link('DOSM population by DUN', 'https://open.dosm.gov.my/data-catalogue/population_dun'), const Text(', 2024 estimate.')]),
          li([const Text('Polling districts and voters: '), link('${area.name} (state constituency)', area.wiki), const Text(', from the 2022 gazette.')]),
          for (final s in area.extra) li([Text('${s.text} '), link(s.label, s.url)]),
          li([Text('${area.name} border: '), link('SPR open data map', 'https://opendata.spr.gov.my/peta'), Text(' (${area.code} ${area.name}, ${area.km} km²).')]),
          li([const Text('Base map: OpenStreetMap contributors; satellite: Esri.')]),
          li([const Text('Estimated, to be replaced: polling-area lines (drawn around each polling centre), school locations, flood zone extents, river level, all cases and all IC numbers.')]),
        ],
      ),
    );
  }
}

/// Bottom sheet with case details; staff can change status, the ADUN can flag priority.
Future<void> showCase(BuildContext context, AppState state, Report o) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (ctx) => ListenableBuilder(
        listenable: state,
        builder: (ctx, _) {
          final d = state.area.districtAt(o.x, o.y);
          final t = state.data.types[o.type];
          final role = state.user?.role;
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(o.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Pill(statusLabels[o.status] ?? '', statusColor(o.status)),
                  if (o.pri) const Pill('★ ADUN priority', C.acc),
                  Text('${o.id} · ${t?.label ?? ''} · ${d?.name ?? 'Outside ${state.area.name}'} · ${fmtDate(o.date)}',
                      style: mutStyle),
                ]),
                if (o.desc != null && o.desc!.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 10), child: Text(o.desc!)),
                if (o.photo != null) Padding(padding: const EdgeInsets.only(top: 10), child: photoOf(o.photo!)),
                if (o.link != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: const Text('Open the source'),
                      onPressed: () => launchUrl(Uri.parse(o.link!), mode: LaunchMode.externalApplication),
                    ),
                  ),
                if (role == Role.staff) ...[
                  const SizedBox(height: 14),
                  const Text('Update status', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: [
                      for (final e in statusLabels.entries) ButtonSegment(value: e.key, label: Text(e.value)),
                    ],
                    selected: {o.status},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => state.setStatus(o, s.first),
                  ),
                ],
                if (role == Role.adun) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    icon: Icon(o.pri ? Icons.star_rounded : Icons.star_outline_rounded, color: C.acc),
                    label: Text(o.pri ? 'Remove ADUN priority' : 'Flag as ADUN priority'),
                    onPressed: () => state.togglePriority(o),
                  ),
                ],
              ]),
            ),
          );
        },
      ),
    );

Future<void> showInfo(BuildContext context, List<Widget> children) => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );

Future<void> showZone(BuildContext context, AppState state, FloodZone z) {
  final wx = state.weather;
  final lv = state.data.levels[wx.zoneLevel(z)];
  return showInfo(context, [
    Text(z.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    const SizedBox(height: 4),
    Text.rich(TextSpan(style: mutStyle, children: [
      TextSpan(text: '${z.risk} flood risk'),
      if (wx.state == WxState.ok) ...[
        const TextSpan(text: ' · Next 3 days: '),
        TextSpan(text: lv.name, style: TextStyle(color: Color(lv.color), fontWeight: FontWeight.w800)),
      ],
    ])),
    const SizedBox(height: 8),
    Text(z.note),
  ]);
}

Future<void> showPps(BuildContext context, ReliefCentre p) => showInfo(context, [
      Row(children: [
        _ppsBadge(p.real, 26),
        const SizedBox(width: 10),
        Expanded(child: Text(p.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
      ]),
      const SizedBox(height: 8),
      Text(p.state),
      const SizedBox(height: 4),
      const Text('Location approximate.', style: mutStyle),
    ]);

Widget _ppsBadge(bool real, double s) => Container(
      width: s,
      height: s,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: real ? C.sea : Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: C.sea, width: 2),
      ),
      child: Text('P',
          style: TextStyle(color: real ? Colors.white : C.sea, fontWeight: FontWeight.w800, fontSize: s * .5, height: 1)),
    );

Widget ppsBadge(bool real, [double s = 24]) => _ppsBadge(real, s);

/// Bottom sheet for one public report: open the source, make a case, or ignore it.
Future<void> showPublic(BuildContext context, AppState state, PublicItem it,
        {required void Function(Report) onCase}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (ctx) => ListenableBuilder(
        listenable: state,
        builder: (ctx, _) {
          final cat = publicCategories[it.category] ?? publicCategories['other']!;
          final d = it.date;
          final district = it.district == null ? null : state.area.district(it.district);
          Future<void> status(String st) async {
            final err = await state.setPublicStatus(it, st);
            if (err != null && ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(err)));
            }
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Pill(cat.$1, Color(cat.$2)),
                if (it.status == 'case') Pill('Case ${it.caseId ?? ''}', C.sea),
                if (it.status == 'ignored') const Pill('Ignored', C.done),
              ]),
              const SizedBox(height: 8),
              Text(it.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.3)),
              const SizedBox(height: 6),
              Text(
                  '${it.source}${d != null ? ' · ${fmtDate(ymd(d))}' : ''} · '
                  'Place: ${it.place}${district != null ? ' (${district.name})' : ''}',
                  style: mutStyle),
              const SizedBox(height: 4),
              const Text('Found automatically from public news. The map pin is the named place, not an exact address.',
                  style: mutStyle),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Open the source'),
                onPressed: () => launchUrl(Uri.parse(it.url), mode: LaunchMode.externalApplication),
              ),
              const SizedBox(height: 8),
              if (it.status != 'case')
                FilledButton.icon(
                  icon: const Icon(Icons.add_location_alt_rounded),
                  label: const Text('Make a case'),
                  onPressed: () {
                    final o = state.caseFromPublic(it);
                    Navigator.pop(ctx);
                    onCase(o);
                  },
                ),
              const SizedBox(height: 8),
              if (it.status == 'new')
                TextButton(onPressed: () => status('ignored'), child: const Text('Ignore'))
              else
                TextButton(onPressed: () => status('new'), child: const Text('Move back to new')),
            ]),
          );
        },
      ),
    );
