import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' as flutter_l10n;
import 'package:material_ui/material_ui.dart';

import 'core/db.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'services/notification_service.dart';
import 'services/temp_files.dart';
import 'utils/app_utils.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MakariDb.initPlatform();
  // Remove shared export leftovers from earlier sessions (they may contain
  // customer names and phone numbers).
  await TempFiles.cleanupStale();
  runApp(const MakariApp());
}

class MakariApp extends StatefulWidget {
  const MakariApp({super.key});

  @override
  State<MakariApp> createState() => _MakariAppState();
}

class _MakariAppState extends State<MakariApp> {
  @override
  void initState() {
    super.initState();
    NotificationService.instance.init();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مكاري سوفت لإدارة الشبكات',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        flutter_l10n.GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: AppLockGate(child: child ?? const SizedBox.shrink()),
      ),
      home: const HomeScreen(),
    );
  }
}
