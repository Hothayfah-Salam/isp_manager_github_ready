import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/screens/device_form_screen.dart';

void main() {
  testWidgets('device form shows IP, password, and concise status label',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DeviceFormScreen()),
    );

    expect(find.text('عنوان IP الجهاز'), findsOneWidget);
    expect(find.text('عنوان MAC (اختياري)'), findsOneWidget);
    expect(find.text('نوع البث'), findsOneWidget);
    expect(find.text('رقم VLAN'), findsOneWidget);
    expect(find.text('كلمة مرور الجهاز (اختياري)'), findsOneWidget);
    expect(find.text('حالة الجهاز'), findsOneWidget);
    expect(
      find.text(
        'سجّل بيانات الجهاز يدويًا. لا يجري التطبيق اتصالًا بالشبكة أو بالراوتر.',
      ),
      findsNothing,
    );
  });
}
