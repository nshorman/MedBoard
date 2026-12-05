import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'services/app_strings.dart';
import 'services/pomodoro_service.dart';
import 'services/progress_service.dart';
import 'theme/app_themes.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ProgressService.instance.init();
  S.init();
  await PomodoroService.instance.init();
  runApp(const Imp2NativeApp());
}

class Imp2NativeApp extends StatefulWidget {
  const Imp2NativeApp({super.key});

  @override
  State<Imp2NativeApp> createState() => _Imp2NativeAppState();
}

class _Imp2NativeAppState extends State<Imp2NativeApp> {
  late AppThemeMode _mode;

  @override
  void initState() {
    super.initState();
    final idx = ProgressService.instance.savedThemeIndex;
    _mode = AppThemeMode.values[idx.clamp(0, AppThemeMode.values.length - 1)];
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: S.langNotifier,
      builder: (context, lang, _) => MaterialApp(
        title: 'MedBoard IM',
        debugShowCheckedModeBanner: false,
        theme: AppThemes.getTheme(_mode),
        builder: (ctx, child) => Directionality(
          textDirection: S.isAr ? TextDirection.rtl : TextDirection.ltr,
          child: child ?? const SizedBox.shrink(),
        ),
        home: HomeScreen(
          themeMode: _mode,
          onThemeChanged: (m) {
            setState(() => _mode = m);
            ProgressService.instance.setSavedThemeIndex(m.index);
          },
        ),
      ),
    );
  }
}
