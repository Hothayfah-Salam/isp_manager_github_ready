import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../models/device_model.dart';
import 'db_helper.dart';
import 'settings_service.dart';

class MikrotikException implements Exception {
  final String message;
  const MikrotikException(this.message);
  @override
  String toString() => message;
}

class _Reply {
  final List<Map<String, String>> rows;
  final Map<String, String> done;
  _Reply(this.rows, this.done);
}

/// Minimal RouterOS API client (plain TCP, port 8728).
class RouterOsClient {
  static const int _maxBufferedBytes = 8 * 1024 * 1024;
  static const int _maxWordBytes = 1024 * 1024;
  static const int _maxSentenceBytes = 4 * 1024 * 1024;
  static const int _maxReplyBytes = 32 * 1024 * 1024;
  static const int _maxReplyRows = 10000;

  RouterOsClient(this.host, this.port,
      {this.timeout = const Duration(seconds: 8)});

  final String host;
  final int port;
  final Duration timeout;

  Socket? _socket;
  final List<int> _buf = <int>[];
  int _pos = 0;
  bool _closed = false;
  bool _oversizeResponse = false;
  Completer<void>? _waiter;

  int get _available => _buf.length - _pos;

  Future<void> connect() async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    _socket = socket;
    socket.setOption(SocketOption.tcpNoDelay, true);
    socket.listen(
      (data) {
        if (_available + data.length > _maxBufferedBytes) {
          _oversizeResponse = true;
          _closed = true;
          _socket?.destroy();
          _wake();
          return;
        }
        _buf.addAll(data);
        _wake();
      },
      onError: (Object _) {
        _closed = true;
        _wake();
      },
      onDone: () {
        _closed = true;
        _wake();
      },
      cancelOnError: true,
    );
  }

  void close() {
    _closed = true;
    _socket?.destroy();
    _socket = null;
  }

  void _wake() {
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  Future<List<int>> _readBytes(int n) async {
    if (_oversizeResponse) {
      throw const FormatException(
          'RouterOS response exceeded the buffer limit');
    }
    while (_available < n) {
      if (_oversizeResponse) {
        throw const FormatException(
            'RouterOS response exceeded the buffer limit');
      }
      if (_closed) throw const SocketException('Connection closed by router');
      final waiter = Completer<void>();
      _waiter = waiter;
      await waiter.future.timeout(timeout);
    }
    final out = _buf.sublist(_pos, _pos + n);
    _pos += n;
    if (_pos > 65536 && _pos * 2 > _buf.length) {
      _buf.removeRange(0, _pos);
      _pos = 0;
    }
    return out;
  }

  static List<int> _encodeLength(int len) {
    if (len < 0x80) return [len];
    if (len < 0x4000) {
      final v = len | 0x8000;
      return [(v >> 8) & 0xFF, v & 0xFF];
    }
    if (len < 0x200000) {
      final v = len | 0xC00000;
      return [(v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];
    }
    if (len < 0x10000000) {
      final v = len | 0xE0000000;
      return [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];
    }
    return [
      0xF0,
      (len >> 24) & 0xFF,
      (len >> 16) & 0xFF,
      (len >> 8) & 0xFF,
      len & 0xFF
    ];
  }

  Future<int> _readLength() async {
    final b = (await _readBytes(1))[0];
    if ((b & 0x80) == 0) return b;
    if ((b & 0xC0) == 0x80) {
      final r = await _readBytes(1);
      return ((b & 0x3F) << 8) | r[0];
    }
    if ((b & 0xE0) == 0xC0) {
      final r = await _readBytes(2);
      return ((b & 0x1F) << 16) | (r[0] << 8) | r[1];
    }
    if ((b & 0xF0) == 0xE0) {
      final r = await _readBytes(3);
      return ((b & 0x0F) << 24) | (r[0] << 16) | (r[1] << 8) | r[2];
    }
    if (b == 0xF0) {
      final r = await _readBytes(4);
      return (r[0] << 24) | (r[1] << 16) | (r[2] << 8) | r[3];
    }
    throw const FormatException('Invalid length prefix from router');
  }

  Future<String> _readWord() async {
    final len = await _readLength();
    if (len > _maxWordBytes) {
      throw const FormatException('RouterOS word exceeded the size limit');
    }
    if (len == 0) return '';
    final bytes = await _readBytes(len);
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<List<String>> _readSentence() async {
    final words = <String>[];
    var sentenceBytes = 0;
    while (true) {
      final w = await _readWord();
      if (w.isEmpty) break;
      sentenceBytes += utf8.encode(w).length;
      if (sentenceBytes > _maxSentenceBytes || words.length >= 4096) {
        throw const FormatException(
            'RouterOS sentence exceeded the size limit');
      }
      words.add(w);
    }
    return words;
  }

  static Map<String, String> _parseAttrs(Iterable<String> words) {
    final map = <String, String>{};
    for (final w in words) {
      if (!w.startsWith('=')) continue;
      final s = w.substring(1);
      final idx = s.indexOf('=');
      if (idx < 0) {
        map[s] = '';
      } else {
        map[s.substring(0, idx)] = s.substring(idx + 1);
      }
    }
    return map;
  }

  Future<_Reply> _talk(List<String> words) async {
    final socket = _socket;
    if (socket == null) throw const SocketException('Not connected');

    final out = BytesBuilder();
    for (final w in words) {
      final b = utf8.encode(w);
      out.add(_encodeLength(b.length));
      out.add(b);
    }
    out.addByte(0);
    socket.add(out.toBytes());
    await socket.flush();

    final rows = <Map<String, String>>[];
    var done = <String, String>{};
    String? trap;
    var replyBytes = 0;

    while (true) {
      final sentence = await _readSentence();
      if (sentence.isEmpty) continue;
      replyBytes += sentence.fold<int>(
        0,
        (sum, word) => sum + utf8.encode(word).length,
      );
      if (replyBytes > _maxReplyBytes) {
        throw const FormatException('RouterOS reply exceeded the size limit');
      }
      final type = sentence.first;
      if (type == '!re') {
        if (rows.length >= _maxReplyRows) {
          throw const FormatException('RouterOS reply exceeded the row limit');
        }
        rows.add(_parseAttrs(sentence.skip(1)));
      } else if (type == '!done') {
        done = _parseAttrs(sentence.skip(1));
        break;
      } else if (type == '!trap') {
        trap = _parseAttrs(sentence.skip(1))['message'] ?? 'unknown error';
      } else if (type == '!fatal') {
        throw MikrotikException(sentence.skip(1).join(' '));
      }
    }
    if (trap != null) throw MikrotikException(trap);
    return _Reply(rows, done);
  }

  Future<List<Map<String, String>>> command(List<String> words) async =>
      (await _talk(words)).rows;

  /// Supports RouterOS >= 6.43 (plain login) and older versions (MD5 challenge).
  Future<void> login(String user, String pass) async {
    final r = await _talk(['/login', '=name=$user', '=password=$pass']);
    final ret = r.done['ret'];
    if (ret != null) {
      final challenge = <int>[];
      for (var i = 0; i + 1 < ret.length; i += 2) {
        challenge.add(int.parse(ret.substring(i, i + 2), radix: 16));
      }
      final digest = md5.convert([0, ...utf8.encode(pass), ...challenge]);
      await _talk(['/login', '=name=$user', '=response=00$digest']);
    }
  }
}

class _QueueEntry {
  final String name;
  final String target;
  final int bytes;
  const _QueueEntry(this.name, this.target, this.bytes);
}

class SyncSummary {
  final int total;
  final int activeNow;
  final int unchanged;
  final List<String> notFound;
  const SyncSummary({
    required this.total,
    required this.activeNow,
    required this.unchanged,
    required this.notFound,
  });
}

class MikrotikService {
  MikrotikService(this.config, {this.minActivityBytes = 0});

  final RouterConfig config;
  final int minActivityBytes;

  Future<T> _withClient<T>(Future<T> Function(RouterOsClient c) action) async {
    if (!config.isComplete) {
      throw const MikrotikException(
        'أدخل عنوان IPv4 داخلياً أو عبر WireGuard، واسم مستخدم وكلمة مرور لحساب API محدود الصلاحيات.',
      );
    }
    final client = RouterOsClient(config.host.trim(), config.port);
    try {
      await client.connect();
      await client.login(config.username.trim(), config.password);
      return await action(client);
    } on MikrotikException catch (e) {
      throw MikrotikException(_translate(e.message));
    } on SocketException {
      throw const MikrotikException(
          'تعذر الاتصال بالميكروتك. تأكد أنك متصل بشبكة الميكروتك المحلية (أو عبر VPN) وأن خدمة API مفعّلة على المنفذ الصحيح.');
    } on TimeoutException {
      throw const MikrotikException(
          'انتهت مهلة الاتصال بالميكروتك. تأكد من أنك على نفس الشبكة المحلية وأن العنوان صحيح.');
    } on FormatException {
      throw const MikrotikException(
          'استجابة غير مفهومة من الميكروتك. تأكد من أن المنفذ هو منفذ API (8728).');
    } finally {
      client.close();
    }
  }

  String _translate(String m) {
    final l = m.toLowerCase();
    if (l.contains('cannot log in') ||
        l.contains('invalid user') ||
        l.contains('invalid password')) {
      return 'فشل تسجيل الدخول: اسم المستخدم أو كلمة المرور غير صحيحة.';
    }
    if (l.contains('permission')) {
      return 'المستخدم لا يملك صلاحيات كافية (يحتاج api و read على الأقل).';
    }
    return 'خطأ من الميكروتك: $m';
  }

  /// Returns the router identity name if the connection + login succeed.
  Future<String> testConnection() {
    return _withClient((c) async {
      final rows = await c.command(['/system/identity/print']);
      return rows.isNotEmpty ? (rows.first['name'] ?? 'MikroTik') : 'MikroTik';
    });
  }

  Future<List<_QueueEntry>> _fetchQueues() {
    return _withClient((c) async {
      final rows = await c.command([
        '/queue/simple/print',
        '=.proplist=name,target,bytes',
      ]);
      return rows
          .map((r) => _QueueEntry(
                r['name'] ?? '',
                r['target'] ?? '',
                _parseBytes(r['bytes']),
              ))
          .toList();
    });
  }

  /// RouterOS "bytes" is "upload/download" -> total = rx + tx.
  static int _parseBytes(String? v) {
    if (v == null) return 0;
    var sum = 0;
    for (final part in v.split('/')) {
      sum += int.tryParse(part.trim()) ?? 0;
    }
    return sum;
  }

  static int? _ipToInt(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    var v = 0;
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return null;
      v = (v << 8) | n;
    }
    return v;
  }

  /// Matches "192.168.88.10/32", "192.168.88.10", or a /24-/31 range containing the IP.
  static bool _targetMatches(String target, String ip) {
    final ipInt = _ipToInt(ip.trim());
    if (ipInt == null) return false;
    for (final raw in target.split(',')) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      final parts = t.split('/');
      final baseInt = _ipToInt(parts[0]);
      if (baseInt == null) continue;
      final prefix = parts.length > 1 ? (int.tryParse(parts[1]) ?? 32) : 32;
      if (prefix >= 32) {
        if (baseInt == ipInt) return true;
      } else if (prefix >= 24) {
        final mask = (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
        if ((baseInt & mask) == (ipInt & mask)) return true;
      }
    }
    return false;
  }

  /// Reads current counters from the router and updates SQLite for every device.
  Future<SyncSummary> syncDevices(List<Device> devices) async {
    final queues = await _fetchQueues();
    final db = DbHelper.instance;
    final nowIso = DateTime.now().toIso8601String();

    var active = 0;
    var unchanged = 0;
    final notFound = <String>[];

    for (final d in devices) {
      if (d.id == null) continue;
      final matches =
          queues.where((q) => _targetMatches(q.target, d.ipAddress));
      if (matches.isEmpty) {
        notFound.add(d.ssid);
        continue;
      }
      final current = matches.fold<int>(0, (s, q) => s + q.bytes);
      final previous = d.lastBytesTotal;

      // If the counter went down, the queue/router was reset: everything
      // counted since the reset is new traffic.
      final delta = current >= previous ? current - previous : current;
      final isActive = delta > 0 && delta > minActivityBytes;

      if (isActive) {
        await db.updateTraffic(d.id!, current, lastActiveDate: nowIso);
        active++;
      } else {
        // No real usage: keep lastActiveDate untouched, only refresh the baseline.
        if (current != previous) {
          await db.updateTraffic(d.id!, current);
        }
        unchanged++;
      }
    }

    return SyncSummary(
      total: devices.length,
      activeNow: active,
      unchanged: unchanged,
      notFound: notFound,
    );
  }
}
