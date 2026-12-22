import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/screens/add_device_chooser.dart';
import 'package:isp_manager/screens/client_form_screen.dart';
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
      version: 13,
      onCreate: (db, _) => DbHelper.instance.createSchema(db),
    );
    DbHelper.useDatabaseForTesting(db);
  });

  tearDown(() async => db.close());

  Future<void> settle(WidgetTester tester, Widget home) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: home));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
    });
  }

  testWidgets('network device form has the six requested fields',
      (tester) async {
    await settle(tester, const DeviceFormScreen(networkId: 1));
    expect(find.text('نوع الجهاز'), findsOneWidget);
    expect(find.text('الموديل'), findsOneWidget);
    expect(find.text('عنوان MAC'), findsOneWidget);
    expect(find.text('عنوان IP'), findsOneWidget);
    expect(find.text('رقم الفيلان (VLAN)'), findsOneWidget);
    expect(find.text('اسم الجهاز'), findsOneWidget);
  });

  testWidgets('client form asks for name, number, area and device',
      (tester) async {
    await settle(tester, const ClientFormScreen(networkId: 1));
    expect(find.text('اسم العميل'), findsOneWidget);
    expect(find.text('رقم العميل'), findsOneWidget);
    expect(find.text('المنطقة الرئيسية'), findsOneWidget);
    expect(find.text('اختيار من الأجهزة الموجودة'), findsOneWidget);
    expect(find.text('إضافة جهاز جديد'), findsOneWidget);
  });

  testWidgets('adding a device offers network device or client device',
      (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => TextButton(
                  onPressed: () => showAddDeviceChooser(context, 1),
                  child: const Text('add')))));
      await tester.tap(find.text('add'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
    });
    expect(find.text('إضافة جهاز للشبكة'), findsOneWidget);
    expect(find.text('إضافة جهاز عميل'), findsOneWidget);
  });
}
