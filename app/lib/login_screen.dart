import 'package:material_ui/material_ui.dart';

import 'state.dart';
import 'theme.dart';

class LoginScreen extends StatefulWidget {
  final AppState state;
  const LoginScreen({super.key, required this.state});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  String area = 'duyong';
  final ic = TextEditingController();
  String? err;

  void _resident() {
    final digits = ic.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 12) return setState(() => err = 'An IC number has 12 digits.');
    final r = widget.state.data.register[digits];
    if (r == null) {
      return setState(() => err = 'This IC is not on the demo register. Tap one of the demo numbers below.');
    }
    widget.state.login(User(Role.citizen, r.area, ic: digits, district: r.district));
  }

  String _fmtIc(String s) => '${s.substring(0, 6)}-${s.substring(6, 8)}-${s.substring(8)}';

  @override
  Widget build(BuildContext context) {
    final areas = widget.state.data.areas.values.toList();
    final white = Colors.white;
    return Scaffold(
      backgroundColor: C.sea,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: white, fontSize: 16, height: 1.45),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.asset('assets/icon.png', width: 56, height: 56),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('MyDUN',
                              style: TextStyle(color: white, fontSize: 34, fontWeight: FontWeight.w800, height: 1.05)),
                          Text('Peta banjir & aduan kawasan anda',
                              style: TextStyle(color: white.withValues(alpha: .85), fontSize: 14, height: 1.3)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    const Text(
                        "Flood planning and help-needed cases for an ADUN's office and residents in Melaka. "
                        'This is a clickable prototype: pick an area, then a demo user.'),
                    const SizedBox(height: 18),
                    Text('Area (DUN)', style: TextStyle(color: white, fontWeight: FontWeight.w600, fontSize: 14)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: area,
                      isExpanded: true,
                      style: const TextStyle(color: C.ink, fontSize: 16),
                      items: [
                        for (final a in areas) DropdownMenuItem(value: a.id, child: Text('${a.code} ${a.name}')),
                      ],
                      onChanged: (v) => setState(() => area = v!),
                    ),
                    const SizedBox(height: 18),
                    _RoleCard(
                      title: 'ADUN',
                      icon: Icons.account_balance_rounded,
                      text: 'Sees only the chosen area, every case there, and can flag priorities.',
                      onTap: () => widget.state.login(User(Role.adun, area)),
                    ),
                    const SizedBox(height: 10),
                    _RoleCard(
                      title: 'Staff',
                      icon: Icons.badge_rounded,
                      text: 'Same area, and can update the status of each case.',
                      onTap: () => widget.state.login(User(Role.staff, area)),
                    ),
                    const SizedBox(height: 10),
                    _Card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            const Icon(Icons.home_rounded, color: Colors.white),
                            const SizedBox(width: 8),
                            Text('Resident',
                                style: TextStyle(color: white, fontSize: 18, fontWeight: FontWeight.w800)),
                          ]),
                          const SizedBox(height: 4),
                          const Text('Enter your IC number to see your own area and reports.'),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(
                              child: TextField(
                                controller: ic,
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.go,
                                style: const TextStyle(color: C.ink),
                                decoration: const InputDecoration(hintText: 'e.g. 850312-04-5521'),
                                onSubmitted: (_) => _resident(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(onPressed: _resident, child: const Text('Continue')),
                          ]),
                          if (err != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(err!, style: const TextStyle(color: Color(0xFFFFD0C2), fontSize: 14)),
                            ),
                          const SizedBox(height: 12),
                          Text('Demo ICs (made up). Tap one to fill it in. Your IC decides your area.',
                              style: TextStyle(color: white.withValues(alpha: .85), fontSize: 13)),
                          const SizedBox(height: 8),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            for (final e in widget.state.data.register.entries)
                              Material(
                                color: Colors.white.withValues(alpha: .12),
                                shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: .35))),
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  onTap: () => setState(() {
                                    ic.text = _fmtIc(e.key);
                                    err = null;
                                  }),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Text(
                                        '${_fmtIc(e.key)} · ${widget.state.data.areas[e.value.area]!.name}',
                                        style: const TextStyle(fontSize: 13, color: Colors.white)),
                                  ),
                                ),
                              ),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .1),
          border: Border.all(color: Colors.white.withValues(alpha: .3)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      );
}

class _RoleCard extends StatelessWidget {
  final String title, text;
  final IconData icon;
  final VoidCallback onTap;
  const _RoleCard({required this.title, required this.text, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: _Card(
            child: Row(children: [
              Icon(icon, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(text, style: const TextStyle(color: Colors.white)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ]),
          ),
        ),
      );
}
