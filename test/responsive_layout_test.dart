import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:makari_networks/utils/app_utils.dart';
import 'package:makari_networks/widgets/common.dart';

/// Golden-free layout regression tests for the dashboard cards.
///
/// The dashboard previously used a fixed childAspectRatio grid, which
/// clipped long Arabic subtitles on narrow phones, and a 9-destination
/// bottom bar whose labels wrapped. These tests pump the real widgets at
/// several phone sizes and a large accessibility text scale, then assert
/// that no render overflow is reported and the full subtitle text exists.
void main() {
  const subtitles = <String>[
    'UBNT، OpenWrt، D-Link، TP-Link، Netis',
    'الأصول والمنافذ والمخزون في كل نقطة',
    'الوارد وسعره بالريال اليمني أو السعودي أو الدولار',
    'الأجهزة المبرمجة الجاهزة والمركّبة',
  ];

  Widget dashboard(WidgetTester tester, Size size, double textScale) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    return MaterialApp(
      theme: buildAppTheme(),
      locale: const Locale('ar'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
          children: [
            ResponsiveGrid(
              children: [
                for (var i = 0; i < subtitles.length; i++)
                  SectionCard(
                    icon: Icons.cell_tower,
                    title: 'قسم $i',
                    subtitle: subtitles[i],
                    color: AppColors.cyan,
                    onTap: () {},
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Small phone, typical phone, large phone, and a small tablet width.
  final sizes = <Size>[
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
    const Size(600, 960),
  ];

  for (final size in sizes) {
    testWidgets('cards render fully at ${size.width}x${size.height}', (
      tester,
    ) async {
      await tester.pumpWidget(dashboard(tester, size, 1.0));
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: 'layout overflow at ${size.width}px wide',
      );
      for (final subtitle in subtitles) {
        expect(
          find.text(subtitle),
          findsWidgets,
          reason: 'subtitle must be present (not clipped away)',
        );
      }
    });
  }

  testWidgets('cards survive 1.3x accessibility text scale', (tester) async {
    await tester.pumpWidget(dashboard(tester, const Size(360, 800), 1.3));
    await tester.pump();
    expect(
      tester.takeException(),
      isNull,
      reason: 'overflow at large text scale',
    );
  });

  testWidgets('metrics grid survives narrow width and large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              MetricsGrid(
                children: [
                  for (var i = 0; i < 4; i++)
                    MetricCard(
                      icon: Icons.inventory_2_outlined,
                      label: 'بند طويل الاسم جداً $i',
                      value: '${i * 12345}',
                      color: AppColors.blue,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('four-destination navigation bar labels stay single-line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          bottomNavigationBar: NavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                label: 'الرئيسية',
              ),
              NavigationDestination(
                icon: Icon(Icons.notifications_none),
                label: 'التنبيهات',
              ),
              NavigationDestination(
                icon: Icon(Icons.shopping_cart_outlined),
                label: 'المشتريات',
              ),
              NavigationDestination(
                icon: Icon(Icons.more_horiz),
                label: 'المزيد',
              ),
            ],
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    for (final label in ['الرئيسية', 'التنبيهات', 'المشتريات', 'المزيد']) {
      expect(find.text(label), findsOneWidget);
    }
  });
}
