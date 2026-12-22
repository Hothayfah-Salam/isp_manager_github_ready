import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'services/db_helper.dart';
import 'services/legacy_router_cleanup.dart';
import 'services/temp_files.dart';
import 'utils/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DbHelper.initPlatform();
  await LegacyRouterCleanup.clear();
  await TempFiles.cleanupStale();
  runApp(const IspManagerApp());
}

class IspManagerApp extends StatelessWidget {
  const IspManagerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مكاري سوفت لإدارة الشبكة',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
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
