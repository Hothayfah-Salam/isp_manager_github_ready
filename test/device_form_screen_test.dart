import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/screens/device_form_screen.dart';
import 'package:isp_manager/services/db_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    FlutterSecureStorage.setMockInitialValues({});
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 12,
      onCreate: (db, _) => DbHelper.instance.createSchema(db),
    );
    DbHelper.useDatabaseForTesting(db);
  });

  tearDown(() async => db.close());

  testWidgets('device form shows area, client, IP, password and status',
      (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: DeviceFormScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
    });

    expect(find.text('المنطقة الرئيسية'), findsOneWidget);
    expect(find.text('العميل (اختياري)'), findsOneWidget);
    expect(find.text('عنوان IP الجهاز'), findsOneWidget);
    expect(find.text('عنوان MAC (اختياري)'), findsOneWidget);
    expect(find.text('رقم VLAN'), findsOneWidget);
    expect(find.text('كلمة مرور الجهاز (اختياري)'), findsOneWidget);
    expect(find.text('حالة الجهاز'), findsOneWidget);
  });

  testWidgets('quick mode shows only the customer name and phone',
      (tester) async {
    await tester.runAsync(() async {
      await tester
          .pumpWidget(const MaterialApp(home: DeviceFormScreen(quick: true)));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
    });

    expect(find.text('اسم العميل'), findsOneWidget);
    expect(find.text('رقم الجوال'), findsOneWidget);
    expect(find.text('عنوان IP الجهاز'), findsNothing);
    expect(find.text('رقم VLAN'), findsNothing);
  });
}
