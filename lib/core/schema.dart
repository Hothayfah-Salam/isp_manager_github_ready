/// Schema v1 for the 2.0.0 line. Databases from the 1.x line are intentionally
/// not reused: the owner asked to start with a clean database.
const int schemaVersion = 1;
const String databaseFileName = 'makari_networks_v2.db';
const List<String> legacyDatabaseFileNames = ['isp_devices.db'];

/// Columns replicated through [sync_changes] for a future technician app.
/// Values are stored as returned by the SQLite query, so encrypted columns
/// remain encrypted and are only useful on a device holding the same key.
const Map<String, List<String>> syncedTables = {
  'networks': ['id', 'uuid', 'name', 'owner', 'location', 'notes', 'updatedAt', 'deletedAt'],
  'areas': ['id', 'uuid', 'networkId', 'name', 'parentId', 'areaType', 'notes', 'updatedAt', 'deletedAt'],
  'points': ['id', 'uuid', 'networkId', 'areaId', 'name', 'placeType', 'location', 'notes', 'updatedAt', 'deletedAt'],
  'clients': ['id', 'uuid', 'networkId', 'fullName', 'phone', 'altPhone', 'areaId', 'address', 'connectionType', 'notes', 'updatedAt', 'deletedAt'],
  'devices': ['id', 'uuid', 'networkId', 'kind', 'clientId', 'pointId', 'name', 'manufacturer', 'deviceType', 'model', 'macAddress', 'ipAddress', 'vlanId', 'broadcastType', 'username', 'password', 'location', 'installDate', 'status', 'lastCheckDate', 'notes', 'updatedAt', 'deletedAt'],
  'purchases': ['id', 'uuid', 'networkId', 'category', 'itemName', 'type', 'model', 'quantity', 'unit', 'unitPrice', 'currency', 'minQuantity', 'invoiceNumber', 'supplier', 'purchaseDate', 'notes', 'isDemo', 'updatedAt', 'deletedAt'],
  'stock_movements': ['id', 'uuid', 'networkId', 'purchaseId', 'type', 'quantity', 'unitCost', 'currency', 'pointId', 'clientId', 'deviceId', 'transferRef', 'note', 'createdAt', 'updatedAt', 'deletedAt'],
  'point_assets': ['id', 'uuid', 'networkId', 'pointId', 'purchaseId', 'name', 'assetType', 'model', 'quantity', 'isManual', 'notes', 'updatedAt', 'deletedAt'],
  'switch_ports': ['id', 'uuid', 'networkId', 'pointId', 'switchAssetId', 'portNumber', 'isUplink', 'deviceId', 'notes', 'updatedAt', 'deletedAt'],
};

const List<String> _baseTables = [
  'meta',
  'networks',
  'areas',
  'points',
  'clients',
  'devices',
  'purchases',
  'stock_movements',
  'point_assets',
  'switch_ports',
  'alerts_state',
  'attachments',
  'audit_log',
  'sync_changes',
];

bool isApplicationSchema(Set<String> tables) => _baseTables.every(tables.contains);

/// SQL executed inside `onCreate`. `_updatedAt` defaults are applied by the
/// services (ISO-8601 UTC text) so backups stay comparable across devices.
const String createSchemaSql = '''
CREATE TABLE IF NOT EXISTS meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS networks (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL UNIQUE COLLATE NOCASE,
  owner TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  createdAt TEXT NOT NULL,
  updatedAt TEXT NOT NULL,
  deletedAt TEXT
);

CREATE TABLE IF NOT EXISTS areas (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  name TEXT NOT NULL COLLATE NOCASE,
  parentId INTEGER NOT NULL DEFAULT 0,
  areaType TEXT NOT NULL DEFAULT 'main',
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  UNIQUE(networkId, parentId, name)
);

CREATE TABLE IF NOT EXISTS points (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  areaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  name TEXT NOT NULL COLLATE NOCASE,
  placeType TEXT NOT NULL DEFAULT 'other',
  location TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  UNIQUE(networkId, name)
);

CREATE TABLE IF NOT EXISTS clients (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  fullName TEXT NOT NULL COLLATE NOCASE,
  phone TEXT NOT NULL DEFAULT '',
  phoneHash TEXT NOT NULL DEFAULT '',
  altPhone TEXT NOT NULL DEFAULT '',
  areaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  address TEXT NOT NULL DEFAULT '',
  connectionType TEXT NOT NULL DEFAULT 'wireless',
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT
);

CREATE TABLE IF NOT EXISTS devices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  kind TEXT NOT NULL DEFAULT 'home',
  clientId INTEGER REFERENCES clients(id) ON DELETE SET NULL,
  pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  name TEXT NOT NULL DEFAULT '',
  manufacturer TEXT NOT NULL DEFAULT '',
  deviceType TEXT NOT NULL DEFAULT '',
  model TEXT NOT NULL DEFAULT '',
  macAddress TEXT NOT NULL DEFAULT '',
  ipAddress TEXT NOT NULL DEFAULT '',
  vlanId TEXT NOT NULL DEFAULT '',
  broadcastType TEXT NOT NULL DEFAULT 'home',
  username TEXT NOT NULL DEFAULT '',
  password TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '',
  installDate TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'monitoring',
  lastCheckDate TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  CHECK(kind IN ('broadcast','home'))
);

CREATE TABLE IF NOT EXISTS purchases (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  category TEXT NOT NULL COLLATE NOCASE,
  itemName TEXT NOT NULL COLLATE NOCASE,
  type TEXT NOT NULL DEFAULT '',
  model TEXT NOT NULL DEFAULT '',
  quantity REAL NOT NULL DEFAULT 0 CHECK(quantity >= 0),
  unit TEXT NOT NULL DEFAULT 'قطعة',
  unitPrice REAL NOT NULL DEFAULT 0 CHECK(unitPrice >= 0),
  currency TEXT NOT NULL DEFAULT 'YER' CHECK(currency IN ('YER','SAR','USD')),
  minQuantity REAL NOT NULL DEFAULT 0 CHECK(minQuantity >= 0),
  invoiceNumber TEXT NOT NULL DEFAULT '',
  supplier TEXT NOT NULL DEFAULT '',
  purchaseDate TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  isDemo INTEGER NOT NULL DEFAULT 0,
  updatedAt TEXT NOT NULL,
  deletedAt TEXT
);

CREATE TABLE IF NOT EXISTS stock_movements (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  purchaseId INTEGER NOT NULL REFERENCES purchases(id) ON DELETE RESTRICT,
  type TEXT NOT NULL,
  quantity REAL NOT NULL CHECK(quantity <> 0),
  unitCost REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'YER',
  pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  clientId INTEGER REFERENCES clients(id) ON DELETE SET NULL,
  deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  transferRef TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  createdAt TEXT NOT NULL,
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  CHECK(type IN ('receipt','issue','return','transfer_out','transfer_in','adjustment','opening'))
);

CREATE TABLE IF NOT EXISTS point_assets (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  pointId INTEGER NOT NULL REFERENCES points(id) ON DELETE CASCADE,
  purchaseId INTEGER REFERENCES purchases(id) ON DELETE SET NULL,
  name TEXT NOT NULL COLLATE NOCASE,
  assetType TEXT NOT NULL DEFAULT 'other',
  model TEXT NOT NULL DEFAULT '',
  quantity REAL NOT NULL DEFAULT 1 CHECK(quantity >= 0),
  isManual INTEGER NOT NULL DEFAULT 0,
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT
);

CREATE TABLE IF NOT EXISTS switch_ports (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  pointId INTEGER NOT NULL REFERENCES points(id) ON DELETE CASCADE,
  switchAssetId INTEGER NOT NULL REFERENCES point_assets(id) ON DELETE CASCADE,
  portNumber INTEGER NOT NULL CHECK(portNumber > 0),
  isUplink INTEGER NOT NULL DEFAULT 0,
  deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  UNIQUE(switchAssetId, portNumber)
);

CREATE TABLE IF NOT EXISTS alerts_state (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  alertKey TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'snoozed',
  snoozedUntil TEXT,
  note TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  UNIQUE(networkId, alertKey)
);

CREATE TABLE IF NOT EXISTS attachments (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  entityType TEXT NOT NULL,
  entityId INTEGER NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  data BLOB NOT NULL,
  createdAt TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  networkId INTEGER NOT NULL DEFAULT 0,
  at TEXT NOT NULL,
  action TEXT NOT NULL,
  entity TEXT NOT NULL,
  entityId INTEGER,
  summary TEXT NOT NULL DEFAULT ''
);

CREATE TABLE IF NOT EXISTS sync_changes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  networkId INTEGER NOT NULL DEFAULT 0,
  entity TEXT NOT NULL,
  entityUuid TEXT NOT NULL,
  operation TEXT NOT NULL,
  payload TEXT NOT NULL,
  changedAt TEXT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_devices_ip_unique
  ON devices(networkId, ipAddress) WHERE ipAddress <> '' AND deletedAt IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_devices_mac_unique
  ON devices(networkId, macAddress) WHERE macAddress <> '' AND deletedAt IS NULL;
CREATE INDEX IF NOT EXISTS idx_devices_network_kind ON devices(networkId, kind, deletedAt);
CREATE INDEX IF NOT EXISTS idx_devices_client ON devices(clientId);
CREATE INDEX IF NOT EXISTS idx_devices_point ON devices(pointId);
CREATE INDEX IF NOT EXISTS idx_clients_network ON clients(networkId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_clients_phone ON clients(networkId, phoneHash);
CREATE INDEX IF NOT EXISTS idx_areas_network ON areas(networkId, parentId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_points_network_area ON points(networkId, areaId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_assets_point ON point_assets(pointId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_assets_purchase ON point_assets(purchaseId);
CREATE INDEX IF NOT EXISTS idx_ports_point ON switch_ports(pointId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_ports_device ON switch_ports(deviceId);
CREATE INDEX IF NOT EXISTS idx_purchases_network ON purchases(networkId, deletedAt, category);
CREATE INDEX IF NOT EXISTS idx_movements_purchase ON stock_movements(purchaseId, createdAt);
CREATE INDEX IF NOT EXISTS idx_movements_network_date ON stock_movements(networkId, createdAt);
CREATE INDEX IF NOT EXISTS idx_movements_point ON stock_movements(pointId, createdAt);
CREATE INDEX IF NOT EXISTS idx_movements_client ON stock_movements(clientId, createdAt);
CREATE INDEX IF NOT EXISTS idx_attachments_entity ON attachments(entityType, entityId);
CREATE INDEX IF NOT EXISTS idx_audit_network ON audit_log(networkId, id);
CREATE INDEX IF NOT EXISTS idx_sync_network ON sync_changes(networkId, id);
''';

/// AFTER triggers write one row per change into [sync_changes]. The future
/// technician app can pull rows newer than its last cursor without the main
/// app being rewritten; nothing in the UI depends on this table yet.
String syncTriggersSql() {
  final buffer = StringBuffer();
  syncedTables.forEach((table, columns) {
    final columnList = columns.map((c) => "'$c', NEW.$c").join(', ');
    final oldColumnList = columns.map((c) => "'$c', OLD.$c").join(', ');
    for (final op in const ['INSERT', 'UPDATE', 'DELETE']) {
      final isDelete = op == 'DELETE';
      final isUpdate = op == 'UPDATE';
      final ref = isDelete ? 'OLD' : 'NEW';
      final columnsForOp = isDelete ? oldColumnList : columnList;
      // The networks table has no networkId column; its own id is the scope.
      final networkRef = table == 'networks' ? '$ref.id' : '$ref.networkId';
      buffer.writeln('''
CREATE TRIGGER IF NOT EXISTS trg_${table}_${op.toLowerCase()}
AFTER $op ON $table
BEGIN
  INSERT INTO sync_changes(networkId, entity, entityUuid, operation, payload, changedAt)
  VALUES (
    $networkRef,
    '$table',
    $ref.uuid,
    ${isDelete ? "'delete'" : "'upsert'"},
    json_object($columnsForOp),
    strftime('%Y-%m-%dT%H:%M:%fZ','now')
  );
  ${isUpdate ? '' : ''}
END;
''');
    }
  });
  return buffer.toString();
}
