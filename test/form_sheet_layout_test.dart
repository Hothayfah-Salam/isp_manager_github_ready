import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:makari_networks/utils/app_utils.dart';
import 'package:makari_networks/widgets/common.dart';

/// Layout regression tests for the shared FormSheet shell.
///
/// Every add/edit form now opens as a keyboard-aware bottom sheet: the
/// body scrolls, the title stays pinned, and the Cancel/Save actions stay
/// visible above the soft keyboard. These tests pump a long form at a
/// narrow phone size with a simulated open keyboard (viewInsets) and a
/// large accessibility text scale, then assert no overflow is reported
/// and both actions remain on screen and tappable.
void main() {
  Widget harness(WidgetTester tester, {required double keyboard}) {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final controller = TextEditingController(text: 'قيمة أولية طويلة');
    addTearDown(controller.dispose);
    return MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.3),
          viewInsets: EdgeInsets.only(bottom: keyboard),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showFormSheet<void>(
                context,
                (context) => FormSheet(
                  title: 'نموذج إضافة طويل',
                  onSave: () {},
                  body: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: controller,
                        decoration: fieldDecoration('الحقل الأول'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        decoration: fieldDecoration('الحقل الثاني'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        maxLines: 3,
                        decoration: fieldDecoration('ملاحظات طويلة'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        decoration: fieldDecoration('الحقل الرابع'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        decoration: fieldDecoration('الحقل الخامس'),
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('افتح النموذج'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('form sheet keeps actions visible above the keyboard',
      (tester) async {
    await tester.pumpWidget(harness(tester, keyboard: 300));
    await tester.tap(find.text('افتح النموذج'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'overflow with keyboard open at 320x640');
    expect(find.text('إلغاء'), findsOneWidget);
    expect(find.text('حفظ'), findsOneWidget);
    // Both actions must be inside the visible area above the keyboard:
    // their bottom edge stays above y = 640 - 300 = 340.
    final saveBottom =
        tester.getBottomLeft(find.text('حفظ')).dy;
    expect(saveBottom, lessThanOrEqualTo(340));
    final cancelBottom =
        tester.getBottomLeft(find.text('إلغاء')).dy;
    expect(cancelBottom, lessThanOrEqualTo(340));
  });

  testWidgets('form sheet scrolls a tall body at large text scale',
      (tester) async {
    await tester.pumpWidget(harness(tester, keyboard: 0));
    await tester.tap(find.text('افتح النموذج'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'overflow with tall body at 1.3x text scale');
    expect(find.text('إلغاء'), findsOneWidget);
    expect(find.text('حفظ'), findsOneWidget);
  });
}
