import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_screen.dart';
import 'login_screen.dart';
import 'models.dart';
import 'state.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final data = await AppData.load();
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(data, prefs);
  if (kIsWeb) _demoLogin(state, Uri.base.queryParameters['as']);
  runApp(AdunMapApp(state: state));
}

/// Web test link: ?as=adun, ?as=staff (with &area=molek) or ?as=(demo IC).
void _demoLogin(AppState s, String? as) {
  final area = Uri.base.queryParameters['area'] ?? 'duyong';
  if (!s.data.areas.containsKey(area)) return;
  if (as == 'adun') return s.login(User(Role.adun, area));
  if (as == 'staff') return s.login(User(Role.staff, area));
  final r = as == null ? null : s.data.register[as];
  if (r != null) s.login(User(Role.citizen, r.area, ic: as, district: r.district));
}

class AdunMapApp extends StatelessWidget {
  final AppState state;
  const AdunMapApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ADUN area map',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: state,
        builder: (context, _) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: state.user == null
              ? AnnotatedRegion(
                  value: SystemUiOverlayStyle.light,
                  child: LoginScreen(key: const ValueKey('login'), state: state),
                )
              : HomeScreen(key: ValueKey('home-${state.user!.area}-${state.user!.ic}'), state: state),
        ),
      ),
    );
  }
}
