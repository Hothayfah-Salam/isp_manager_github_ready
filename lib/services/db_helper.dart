import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../models/device_model.dart';
import '../models/purchase_model.dart';
import 'credential_vault.dart';

class DbHelper {
  DbHelper._();
  static final instance = DbHelper._();
  static const _table = 'devices';
  static const _purchaseTable = 'purchases';
  static const _encryptedFields = <String>['ssid','vlanId','ipAddress','username','password','location','clientPhone','deviceType','macAddress','broadcastType','installDate','lastBytesTotal','lastActiveDate','status','notes'];
  static Database? _db;
  static void initPlatform() { if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) { sqfliteFfiInit(); databaseFactory = databaseFactoryFfi; } }
  Future<Database> get database async => _db ??= await _open();

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    return openDatabase(p.join(dir.path, 'isp_devices.db'), version: 5,
      onCreate: (db, version) async { await _createDevices(db); await _createPurchases(db); },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _encryptLegacyRows(db);
        if (oldVersion < 3) await _migrateToManualStatus(db);
        if (oldVersion < 4) await _migrateToIpAndPassword(db);
        if (oldVersion < 5) await _migrateToV5(db);
      });
  }
  Future<void> _createDevices(Database db) => db.execute('''CREATE TABLE devices (
    id INTEGER PRIMARY KEY AUTOINCREMENT, ssid TEXT NOT NULL, vlanId TEXT NOT NULL DEFAULT '',
    ipAddress TEXT NOT NULL, username TEXT NOT NULL, password TEXT NOT NULL, location TEXT NOT NULL,
    clientPhone TEXT NOT NULL, deviceType TEXT NOT NULL, macAddress TEXT NOT NULL DEFAULT '',
    broadcastType TEXT NOT NULL DEFAULT 'home', installDate TEXT NOT NULL, lastBytesTotal INTEGER NOT NULL DEFAULT 0,
    lastActiveDate TEXT NOT NULL, status TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '')''');
  Future<void> _createPurchases(Database db) => db.execute('''CREATE TABLE purchases (
    id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, invoiceNumber TEXT NOT NULL DEFAULT '',
    purchaseDate TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '', deviceType TEXT NOT NULL DEFAULT '',
    model TEXT NOT NULL DEFAULT '', cableType TEXT NOT NULL DEFAULT '', meterQuantity REAL NOT NULL DEFAULT 0,
    meterPrice REAL NOT NULL DEFAULT 0, switchClass TEXT NOT NULL DEFAULT '', quantity REAL NOT NULL DEFAULT 0,
    type TEXT NOT NULL DEFAULT '', size TEXT NOT NULL DEFAULT '', price REAL NOT NULL DEFAULT 0)''');
  Future<void> _encryptLegacyRows(Database db) async { final rows=await db.query(_table); for(final row in rows){ final values=<String,Object?>{}; for(final f in _encryptedFields.take(11)){final raw=row[f]; if(raw!=null){final text=raw.toString(); values[f]=CredentialVault.isEncrypted(text)?text:await CredentialVault.encrypt(text);}} if(values.isNotEmpty) await db.update(_table, values, where:'id = ?', whereArgs:[row['id']]); } await db.execute('DROP INDEX IF EXISTS idx_devices_ip'); }
  Future<void> _migrateToManualStatus(Database db) async { await db.execute("ALTER TABLE devices ADD COLUMN status TEXT NOT NULL DEFAULT 'monitoring'"); await db.execute("ALTER TABLE devices ADD COLUMN notes TEXT NOT NULL DEFAULT ''"); }
  Future<void> _migrateToIpAndPassword(Database db) async { final rows=await db.query(_table, columns:['id','ssid','ipAddress','password','notes']); for(final row in rows){ final old=await CredentialVault.decrypt((row['ssid']??'').toString()); var ip=await CredentialVault.decrypt((row['ipAddress']??'').toString()); var notes=await CredentialVault.decrypt((row['notes']??'').toString()); if(ip.isEmpty && old.isNotEmpty){ ip=InternetAddress.tryParse(old)!=null?old:''; if(ip.isEmpty) notes=notes.isEmpty?'المعرّف السابق: $old':'$notes\nالمعرّف السابق: $old'; } await db.update(_table, {'ssid':await CredentialVault.encrypt(''),'ipAddress':await CredentialVault.encrypt(ip),'password':await CredentialVault.encrypt(await CredentialVault.decrypt((row['password']??'').toString())),'notes':await CredentialVault.encrypt(notes)}, where:'id = ?', whereArgs:[row['id']]); } }
  Future<void> _migrateToV5(Database db) async { await db.execute("ALTER TABLE devices ADD COLUMN macAddress TEXT NOT NULL DEFAULT ''"); await db.execute("ALTER TABLE devices ADD COLUMN broadcastType TEXT NOT NULL DEFAULT 'home'"); await _createPurchases(db); }
  Future<Map<String,Object?>> _encryptedMap(Device device) async { final values=Map<String,Object?>.from(device.toMap()); for(final f in _encryptedFields){final raw=values[f]; if(raw!=null) values[f]=await CredentialVault.encrypt(raw.toString());} return values; }
  Future<Device> _decryptRow(Map<String,Object?> row) async { final values=Map<String,Object?>.from(row); for(final f in _encryptedFields){final raw=values[f]; if(raw!=null) values[f]=await CredentialVault.decrypt(raw.toString());} return Device.fromMap(values); }
  Future<int> insert(Device d) async { final map=await _encryptedMap(d); map.remove('id'); return (await database).insert(_table,map); }
  Future<int> update(Device d) async => (await database).update(_table,await _encryptedMap(d),where:'id = ?',whereArgs:[d.id]);
  Future<int> delete(int id) async => (await database).delete(_table,where:'id = ?',whereArgs:[id]);
  Future<List<Device>> getAll() async { final rows=await (await database).query(_table); final result=<Device>[]; for(final r in rows) result.add(await _decryptRow(r)); result.sort((a,b)=>a.ipAddress.toLowerCase().compareTo(b.ipAddress.toLowerCase())); return result; }
  Future<Device?> getById(int id) async { final rows=await (await database).query(_table,where:'id = ?',whereArgs:[id],limit:1); return rows.isEmpty?null:_decryptRow(rows.first); }
  Future<int> insertPurchase(Purchase value) async { final map=value.toMap()..remove('id'); return (await database).insert(_purchaseTable,map); }
  Future<int> updatePurchase(Purchase value) async => (await database).update(_purchaseTable,value.toMap(),where:'id = ?',whereArgs:[value.id]);
  Future<int> deletePurchase(int id) async => (await database).delete(_purchaseTable,where:'id = ?',whereArgs:[id]);
  Future<List<Purchase>> getPurchases() async { final rows=await (await database).query(_purchaseTable,orderBy:'purchaseDate DESC, id DESC'); return rows.map(Purchase.fromMap).toList(); }
  Future<Purchase?> getPurchaseById(int id) async { final rows=await (await database).query(_purchaseTable,where:'id = ?',whereArgs:[id],limit:1); return rows.isEmpty?null:Purchase.fromMap(rows.first); }
}
