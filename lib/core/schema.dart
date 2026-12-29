/// Schema v7: ready devices gain a `unitKind` ('broadcast' or 'switch') so a
/// ready switch can be prepared from «سويتشات» purchases and installed as a
/// point asset instead of a device record. Existing rows default to
/// 'broadcast'.
///
/// Schema v6: ready devices may stand alone without a purchase — the
/// `purchaseId` column becomes nullable (table rebuilt during the v5 -> v6
/// upgrade) and standalone label/manufacturer/model columns plus the
/// `stockDeducted` flag are added. Linked ready units now deduct one unit
/// from the purchase ledger at prepare time instead of only reserving it.
///
/// Schema v5: adds the missing `alerts_state.fingerprint` column to databases
/// that were already upgraded to v4 (the v4 migration added every other v4
/// column, but the fingerprint column was only added to fresh installs, so
/// snoozing/resolving alerts failed on upgraded databases). The v5 migration
/// re-applies every v4 addition idempotently and then the fingerprint.
///
/// Schema v4 (2.1.0 line): adds the owner-requested fields on top of v3 —
/// linked broadcast device + copied customer name/phone on home devices,
/// free-text place type and power-source point on points, client link on
/// switch ports, and a free-text broadcast type on ready devices. The v3
/// schema itself added the field-work features merged from the reference
/// build (network identity, point site details with GPS, ready devices and
/// switch/broadcast links) plus the free-text area code.
/// Databases from the 1.x line are intentionally not reused: the owner asked
/// to start with a clean database.
const int schemaVersion = 7;
// The file name deliberately stays on the v3 name: an existing v3 database is
// upgraded in place (columns only) instead of the app starting over empty.
const String databaseFileName = 'makari_networks_v3.db';
const List<String> legacyDatabaseFileNames = ['isp_devices.db'];

/// Columns replicated through [sync_changes] for a future technician app.
/// Values are stored as returned by the SQLite query, so encrypted columns
/// remain encrypted and are only useful on a device holding the same key.
const Map<String, List<String>> syncedTables = {
  'networks': [
    'id',
    'uuid',
    'name',
    'code',
    'colorHex',
    'isActive',
    'owner',
    'phone',
    'area',
    'location',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'areas': [
    'id',
    'uuid',
    'networkId',
    'name',
    'code',
    'parentId',
    'areaType',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'points': [
    'id',
    'uuid',
    'networkId',
    'areaId',
    'pointNumber',
    'name',
    'placeType',
    'placeTypeLabel',
    'location',
    'status',
    'ownerName',
    'ownerPhone',
    'powerSourceType',
    'powerSourceNote',
    'netSourceType',
    'netSourceNote',
    'netSourcePointId',
    'powerSourcePointId',
    'powerSourceAreaId',
    'netSourceAreaId',
    'latitude',
    'longitude',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'clients': [
    'id',
    'uuid',
    'networkId',
    'fullName',
    'phone',
    'altPhone',
    'areaId',
    'address',
    'connectionType',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'devices': [
    'id',
    'uuid',
    'networkId',
    'kind',
    'clientId',
    'pointId',
    'broadcastDeviceId',
    'clientName',
    'clientPhone',
    'name',
    'manufacturer',
    'deviceType',
    'model',
    'macAddress',
    'ipAddress',
    'vlanId',
    'broadcastType',
    'username',
    'password',
    'location',
    'installDate',
    'status',
    'lastCheckDate',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'purchases': [
    'id',
    'uuid',
    'networkId',
    'category',
    'itemName',
    'type',
    'model',
    'quantity',
    'unit',
    'unitPrice',
    'currency',
    'minQuantity',
    'invoiceNumber',
    'supplier',
    'purchaseDate',
    'notes',
    'isDemo',
    'updatedAt',
    'deletedAt',
  ],
  'stock_movements': [
    'id',
    'uuid',
    'networkId',
    'purchaseId',
    'type',
    'quantity',
    'unitCost',
    'currency',
    'pointId',
    'clientId',
    'deviceId',
    'transferRef',
    'note',
    'createdAt',
    'updatedAt',
    'deletedAt',
  ],
  'point_assets': [
    'id',
    'uuid',
    'networkId',
    'pointId',
    'purchaseId',
    'name',
    'assetType',
    'model',
    'quantity',
    'isManual',
    'conditionStatus',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'switch_ports': [
    'id',
    'uuid',
    'networkId',
    'pointId',
    'switchAssetId',
    'portNumber',
    'isUplink',
    'deviceId',
    'clientId',
    'customerName',
    'modemReference',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'switch_broadcast_links': [
    'id',
    'uuid',
    'networkId',
    'pointId',
    'switchAssetId',
    'deviceId',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
  'ready_devices': [
    'id',
    'uuid',
    'networkId',
    'purchaseId',
    'deviceLabel',
    'manufacturer',
    'model',
    'stockDeducted',
    'unitKind',
    'ipAddress',
    'macAddress',
    'vlanId',
    'broadcastType',
    'broadcastTypeLabel',
    'location',
    'status',
    'pointId',
    'assetId',
    'deviceId',
    'createdAt',
    'notes',
    'updatedAt',
    'deletedAt',
  ],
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
  'switch_broadcast_links',
  'ready_devices',
  'alerts_state',
  'attachments',
  'audit_log',
  'sync_changes',
];

bool isApplicationSchema(Set<String> tables) =>
    _baseTables.every(tables.contains);

/// Tables expected by a v1 database, used to recognise a database that still
/// needs the v1 -> v2 upgrade before it can be verified as current.
const List<String> schemaV1Tables = [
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

bool isSchemaV1(Set<String> tables) => schemaV1Tables.every(tables.contains);

/// Columns added by the v1 -> v2 upgrade: table -> (column, SQL definition).
const Map<String, List<(String, String)>> schemaV2AddedColumns = {
  'networks': [
    ('code', "TEXT NOT NULL DEFAULT ''"),
    ('colorHex', "TEXT NOT NULL DEFAULT '#0d9488'"),
    ('isActive', 'INTEGER NOT NULL DEFAULT 1'),
    ('area', "TEXT NOT NULL DEFAULT ''"),
    ('phone', "TEXT NOT NULL DEFAULT ''"),
  ],
  'points': [
    ('pointNumber', "TEXT NOT NULL DEFAULT ''"),
    ('status', "TEXT NOT NULL DEFAULT 'active'"),
    ('ownerName', "TEXT NOT NULL DEFAULT ''"),
    ('ownerPhone', "TEXT NOT NULL DEFAULT ''"),
    ('powerSourceType', "TEXT NOT NULL DEFAULT ''"),
    ('powerSourceNote', "TEXT NOT NULL DEFAULT ''"),
    ('netSourceType', "TEXT NOT NULL DEFAULT ''"),
    ('netSourceNote', "TEXT NOT NULL DEFAULT ''"),
    ('netSourcePointId', 'INTEGER'),
    ('powerSourceAreaId', 'INTEGER'),
    ('netSourceAreaId', 'INTEGER'),
    ('latitude', "TEXT NOT NULL DEFAULT ''"),
    ('longitude', "TEXT NOT NULL DEFAULT ''"),
  ],
  'point_assets': [('conditionStatus', "TEXT NOT NULL DEFAULT 'good'")],
  'switch_ports': [
    ('customerName', "TEXT NOT NULL DEFAULT ''"),
    ('modemReference', "TEXT NOT NULL DEFAULT ''"),
  ],
};

/// Columns added by the v2 -> v3 upgrade: table -> (column, SQL definition).
const Map<String, List<(String, String)>> schemaV3AddedColumns = {
  'areas': [('code', "TEXT NOT NULL DEFAULT ''")],
};

/// Columns added by the v3 -> v4 upgrade: table -> (column, SQL definition).
const Map<String, List<(String, String)>> schemaV4AddedColumns = {
  'points': [
    ('placeTypeLabel', "TEXT NOT NULL DEFAULT ''"),
    ('powerSourcePointId', 'INTEGER'),
  ],
  'devices': [
    ('broadcastDeviceId', 'INTEGER'),
    ('clientName', "TEXT NOT NULL DEFAULT ''"),
    ('clientPhone', "TEXT NOT NULL DEFAULT ''"),
  ],
  'switch_ports': [('clientId', 'INTEGER')],
  'ready_devices': [('broadcastTypeLabel', "TEXT NOT NULL DEFAULT ''")],
  'alerts_state': [('fingerprint', "TEXT NOT NULL DEFAULT ''")],
};

/// Columns added by the v4 -> v5 upgrade. Databases that reached v4 through
/// the v3 -> v4 migration already have the v4 columns (except fingerprint);
/// listing them all here is safe because the migration only adds a column
/// when it is missing.
const Map<String, List<(String, String)>> schemaV5AddedColumns = {
  'points': [
    ('placeTypeLabel', "TEXT NOT NULL DEFAULT ''"),
    ('powerSourcePointId', 'INTEGER'),
  ],
  'devices': [
    ('broadcastDeviceId', 'INTEGER'),
    ('clientName', "TEXT NOT NULL DEFAULT ''"),
    ('clientPhone', "TEXT NOT NULL DEFAULT ''"),
  ],
  'switch_ports': [('clientId', 'INTEGER')],
  'ready_devices': [('broadcastTypeLabel', "TEXT NOT NULL DEFAULT ''")],
  'alerts_state': [('fingerprint', "TEXT NOT NULL DEFAULT ''")],
};

/// Columns added by the v5 -> v6 upgrade. The v6 upgrade additionally
/// rebuilds `ready_devices` so `purchaseId` becomes nullable (SQLite cannot
/// drop NOT NULL/FK in place); that rebuild lives in MakariDb._upgrade.
const Map<String, List<(String, String)>> schemaV6AddedColumns = {
  'ready_devices': [
    ('deviceLabel', "TEXT NOT NULL DEFAULT ''"),
    ('manufacturer', "TEXT NOT NULL DEFAULT ''"),
    ('model', "TEXT NOT NULL DEFAULT ''"),
    ('stockDeducted', 'INTEGER NOT NULL DEFAULT 0'),
  ],
};

/// Columns added by the v6 -> v7 upgrade.
const Map<String, List<(String, String)>> schemaV7AddedColumns = {
  'ready_devices': [('unitKind', "TEXT NOT NULL DEFAULT 'broadcast'")],
};

/// Tables created by the v1 -> v2 upgrade (also part of [createSchemaSql]).
const String createSchemaV2TablesSql = '''
CREATE TABLE IF NOT EXISTS switch_broadcast_links (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  pointId INTEGER NOT NULL REFERENCES points(id) ON DELETE CASCADE,
  switchAssetId INTEGER NOT NULL REFERENCES point_assets(id) ON DELETE CASCADE,
  deviceId INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  UNIQUE(switchAssetId, deviceId)
);

CREATE TABLE IF NOT EXISTS ready_devices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  purchaseId INTEGER REFERENCES purchases(id) ON DELETE RESTRICT,
  deviceLabel TEXT NOT NULL DEFAULT '',
  manufacturer TEXT NOT NULL DEFAULT '',
  model TEXT NOT NULL DEFAULT '',
  stockDeducted INTEGER NOT NULL DEFAULT 0,
  ipAddress TEXT NOT NULL DEFAULT '',
  macAddress TEXT NOT NULL DEFAULT '',
  vlanId TEXT NOT NULL DEFAULT '',
  broadcastType TEXT NOT NULL DEFAULT 'home',
  broadcastTypeLabel TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'ready',
  pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  assetId INTEGER REFERENCES point_assets(id) ON DELETE SET NULL,
  deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  createdAt TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT
);

CREATE INDEX IF NOT EXISTS idx_links_switch ON switch_broadcast_links(switchAssetId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_links_device ON switch_broadcast_links(deviceId);
CREATE INDEX IF NOT EXISTS idx_ready_network ON ready_devices(networkId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_ready_purchase ON ready_devices(purchaseId, status, deletedAt);
CREATE INDEX IF NOT EXISTS idx_ready_point ON ready_devices(pointId);
CREATE INDEX IF NOT EXISTS idx_ready_asset ON ready_devices(assetId);
CREATE INDEX IF NOT EXISTS idx_ready_device ON ready_devices(deviceId);
''';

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
  code TEXT NOT NULL DEFAULT '',
  colorHex TEXT NOT NULL DEFAULT '#0d9488',
  isActive INTEGER NOT NULL DEFAULT 1,
  owner TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  area TEXT NOT NULL DEFAULT '',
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
  code TEXT NOT NULL DEFAULT '',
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
  pointNumber TEXT NOT NULL DEFAULT '',
  name TEXT NOT NULL COLLATE NOCASE,
  placeType TEXT NOT NULL DEFAULT 'other',
  placeTypeLabel TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'active',
  ownerName TEXT NOT NULL DEFAULT '',
  ownerPhone TEXT NOT NULL DEFAULT '',
  powerSourceType TEXT NOT NULL DEFAULT '',
  powerSourceNote TEXT NOT NULL DEFAULT '',
  netSourceType TEXT NOT NULL DEFAULT '',
  netSourceNote TEXT NOT NULL DEFAULT '',
  netSourcePointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  powerSourcePointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  powerSourceAreaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  netSourceAreaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  latitude TEXT NOT NULL DEFAULT '',
  longitude TEXT NOT NULL DEFAULT '',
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
  broadcastDeviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  clientName TEXT NOT NULL DEFAULT '',
  clientPhone TEXT NOT NULL DEFAULT '',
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
  conditionStatus TEXT NOT NULL DEFAULT 'good',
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
  clientId INTEGER REFERENCES clients(id) ON DELETE SET NULL,
  customerName TEXT NOT NULL DEFAULT '',
  modemReference TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  UNIQUE(switchAssetId, portNumber)
);

CREATE TABLE IF NOT EXISTS switch_broadcast_links (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  pointId INTEGER NOT NULL REFERENCES points(id) ON DELETE CASCADE,
  switchAssetId INTEGER NOT NULL REFERENCES point_assets(id) ON DELETE CASCADE,
  deviceId INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT,
  UNIQUE(switchAssetId, deviceId)
);

CREATE TABLE IF NOT EXISTS ready_devices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  purchaseId INTEGER REFERENCES purchases(id) ON DELETE RESTRICT,
  deviceLabel TEXT NOT NULL DEFAULT '',
  manufacturer TEXT NOT NULL DEFAULT '',
  model TEXT NOT NULL DEFAULT '',
  stockDeducted INTEGER NOT NULL DEFAULT 0,
  unitKind TEXT NOT NULL DEFAULT 'broadcast',
  ipAddress TEXT NOT NULL DEFAULT '',
  macAddress TEXT NOT NULL DEFAULT '',
  vlanId TEXT NOT NULL DEFAULT '',
  broadcastType TEXT NOT NULL DEFAULT 'home',
  broadcastTypeLabel TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'ready',
  pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  assetId INTEGER REFERENCES point_assets(id) ON DELETE SET NULL,
  deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  createdAt TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL,
  deletedAt TEXT
);

CREATE TABLE IF NOT EXISTS alerts_state (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  alertKey TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'snoozed',
  snoozedUntil TEXT,
  note TEXT NOT NULL DEFAULT '',
  fingerprint TEXT NOT NULL DEFAULT '',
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
CREATE UNIQUE INDEX IF NOT EXISTS idx_networks_code
  ON networks(code) WHERE code <> '' AND deletedAt IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_areas_code
  ON areas(networkId, code) WHERE code <> '' AND deletedAt IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_points_number
  ON points(networkId, pointNumber) WHERE pointNumber <> '' AND deletedAt IS NULL;
CREATE INDEX IF NOT EXISTS idx_links_switch ON switch_broadcast_links(switchAssetId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_links_device ON switch_broadcast_links(deviceId);
CREATE INDEX IF NOT EXISTS idx_ready_network ON ready_devices(networkId, deletedAt);
CREATE INDEX IF NOT EXISTS idx_ready_purchase ON ready_devices(purchaseId, status, deletedAt);
CREATE INDEX IF NOT EXISTS idx_ready_point ON ready_devices(pointId);
CREATE INDEX IF NOT EXISTS idx_ready_asset ON ready_devices(assetId);
CREATE INDEX IF NOT EXISTS idx_ready_device ON ready_devices(deviceId);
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
