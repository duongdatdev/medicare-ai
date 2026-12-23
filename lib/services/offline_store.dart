import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';

enum BookingResult { submitted, queued }

enum PendingBookingStatus { pending, failed }

class PendingBooking {
  const PendingBooking({
    required this.id,
    required this.doctorId,
    required this.apTime,
    required this.address,
    required this.note,
    required this.status,
    required this.attempted,
    this.error,
  });
  final String id;
  final int doctorId;
  final String apTime;
  final String address;
  final String? note;
  final PendingBookingStatus status;
  final bool attempted;
  final String? error;
  bool get canCancel => !attempted || status == PendingBookingStatus.failed;
}

class _Account {
  const _Account(this.scope, this.token, this.role);
  final String scope;
  final String token;
  final String role;
  Options get options => Options(
    headers: {'Authorization': 'Bearer $token'},
    connectTimeout: const Duration(seconds: 4),
    sendTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
  );
}

/// Encrypted, account-scoped persistent lists and a durable appointment outbox.
class OfflineStore extends ChangeNotifier {
  OfflineStore({
    this.factory,
    this.databasePath,
    Future<SecretKey> Function(String scope)? keys,
  }) : _keyLoader = keys;

  static final instance = OfflineStore();
  final DatabaseFactory? factory;
  final String? databasePath;
  final Future<SecretKey> Function(String scope)? _keyLoader;
  final _cipher = AesGcm.with256bits();
  final _keys = <String, Future<SecretKey>>{};
  final _sending = <String>{};
  final _syncing = <String>{};
  Future<Database>? _opening;
  _Account? _account;
  bool _offline = false;
  bool get active => _account != null;
  bool get offline => _offline;

  static const _listPaths = {
    '/patient/list-appointment',
    '/doctor/list-appointment',
    '/doctor/list-completed',
    '/doctor/list-unAcpappointment',
    '/doctor/list',
    '/doctor/availability',
    '/news',
  };

  void activate(String? token, {String? server}) {
    _Account? next;
    if (token != null && server != null && server.isNotEmpty) {
      try {
        final parts = token.split('.');
        if (parts.length == 3) {
          final claims = jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
          ) as Map<String, dynamic>;
          final sub = claims['sub'];
          final role = claims['role'];
          if ((sub is int || sub is String && sub.isNotEmpty) &&
              (role == 'patient' || role == 'doctor' || role == 'admin')) {
            final scope = base64Url.encode(
              utf8.encode(
                jsonEncode([
                  server.replaceFirst(RegExp(r'/+$'), ''),
                  sub.toString(),
                  role,
                ]),
              ),
            );
            next = _Account(scope, token, role as String);
          }
        }
      } catch (_) {
        // Invalid tokens never enable persistent offline data.
      }
    }
    if (_account?.token == next?.token && _account?.scope == next?.scope) {
      return;
    }
    _account = next;
    // In-flight requests may still encrypt data for their captured owner.
    // Keep key initialization serialized to avoid generating a second key.
    _offline = false;
    notifyListeners();
  }

  void signOut() => activate(null);

  void _check(_Account? owner) {
    if (!identical(_account, owner)) {
      throw StateError('Phiên đăng nhập đã thay đổi');
    }
  }

  void _report(_Account owner, {bool? offline, bool changed = false}) {
    if (!identical(_account, owner)) return;
    if (offline != null && _offline != offline) {
      _offline = offline;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  Future<Database> _db() async {
    final existing = _opening;
    if (existing != null) return existing;
    final dbFactory = factory ?? databaseFactory;
    final future = (() async {
      final path =
          databasePath ??
          '${await dbFactory.getDatabasesPath()}/clinic_offline.db';
      return dbFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute('''
CREATE TABLE cached_lists (
  owner TEXT NOT NULL,
  path TEXT NOT NULL,
  payload TEXT NOT NULL,
  PRIMARY KEY (owner, path)
)''');
            await db.execute('''
CREATE TABLE booking_outbox (
  owner TEXT NOT NULL,
  id TEXT NOT NULL,
  payload TEXT NOT NULL,
  created INTEGER NOT NULL,
  attempted INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'pending',
  error TEXT,
  PRIMARY KEY (owner, id)
)''');
          },
        ),
      );
    })();
    _opening = future;
    try {
      return await future;
    } catch (_) {
      if (identical(_opening, future)) _opening = null;
      rethrow;
    }
  }

  Future<void> close() async {
    signOut();
    final opening = _opening;
    _opening = null;
    _keys.clear();
    if (opening != null) await (await opening).close();
  }

  Future<SecretKey> _key(String scope) async {
    final future = _keys.putIfAbsent(
      scope,
      () => _keyLoader?.call(scope) ?? _deviceKey(scope),
    );
    try {
      return await future;
    } catch (_) {
      if (identical(_keys[scope], future)) _keys.remove(scope);
      rethrow;
    }
  }

  Future<SecretKey> _deviceKey(String scope) async {
    const storage = FlutterSecureStorage(
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.unlocked_this_device,
      ),
    );
    final name = 'clinic_offline_key_v1_$scope';
    var value = await storage.read(key: name);
    if (value == null) {
      final key = await _cipher.newSecretKey();
      value = base64Encode(await key.extractBytes());
      await storage.write(key: name, value: value);
      if (await storage.read(key: name) != value) {
        throw StateError('Không thể bảo vệ dữ liệu ngoại tuyến');
      }
    }
    final bytes = base64Decode(value);
    if (bytes.length != 32) throw StateError('Khóa cục bộ không hợp lệ');
    return SecretKey(bytes);
  }

  List<int> _aad(String scope, String key) =>
      utf8.encode(jsonEncode([scope, key]));

  Future<String> _seal(String scope, String key, Object value) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(value)),
      secretKey: await _key(scope),
      aad: _aad(scope, key),
    );
    return base64Encode(box.concatenation());
  }

  Future<dynamic> _open(String scope, String key, String value) async {
    final box = SecretBox.fromConcatenation(
      base64Decode(value),
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );
    final bytes = await _cipher.decrypt(
      box,
      secretKey: await _key(scope),
      aad: _aad(scope, key),
    );
    return jsonDecode(utf8.decode(bytes));
  }

  String _cachePath(Uri uri, Map<String, dynamic>? query) {
    final params = <String, String>{...uri.queryParameters};
    for (final e in (query ?? const <String, dynamic>{}).entries) {
      params[e.key] = e.value.toString();
    }
    final sorted = {
      for (final k in params.keys.toList()..sort()) k: params[k]!,
    };
    return Uri(
      path: uri.path,
      queryParameters: sorted.isEmpty ? null : sorted,
    ).toString();
  }

  static bool _transient(DioException error) => switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.connectionError => true,
    DioExceptionType.badResponse =>
      (error.response?.statusCode ?? 0) >= 500 ||
          const {408, 425, 429}.contains(error.response?.statusCode),
    // TLS and authentication failures must not silently use cached records.
    _ => false,
  };

  /// Read the current owner's cached list immediately without a network call.
  Future<List<dynamic>?> cachedList(
    Dio http,
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final owner = _account;
    final uri = Uri.parse(path);
    if (owner == null ||
        uri.hasAuthority ||
        uri.hasScheme ||
        !_listPaths.contains(uri.path)) {
      return null;
    }
    final key = _cachePath(uri, queryParameters);
    final db = await _db();
    final rows = await db.query(
      'cached_lists',
      columns: ['payload'],
      where: 'owner = ? AND path = ?',
      whereArgs: [owner.scope, key],
    );
    _check(owner);
    if (rows.isEmpty) return null;
    final list = _asList(
      await _open(owner.scope, 'list:$key', rows.single['payload'] as String),
    );
    _check(owner);
    return list;
  }

  Future<List<dynamic>> readList(
    Dio http,
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final owner = _account;
    final uri = Uri.parse(path);
    if (owner == null ||
        uri.hasAuthority ||
        uri.hasScheme ||
        !_listPaths.contains(uri.path)) {
      final response = await http.get(
        path,
        queryParameters: queryParameters,
        options: owner?.options,
      );
      _check(owner);
      return _asList(response.data);
    }
    final key = _cachePath(uri, queryParameters);
    try {
      final response = await http.get(
        path,
        queryParameters: queryParameters,
        options: owner.options,
      );
      final list = _asList(response.data);
      try {
        final payload = await _seal(owner.scope, 'list:$key', list);
        final db = await _db();
        await db.insert('cached_lists', {
          'owner': owner.scope,
          'path': key,
          'payload': payload,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } catch (_) {
        // A secure-storage/DB failure must not break an online read or store
        // any unencrypted medical data.
      }
      _check(owner);
      _report(owner, offline: false);
      return list;
    } on DioException catch (error) {
      _check(owner);
      if (!_transient(error)) rethrow;
      _report(owner, offline: true);
      final db = await _db();
      final rows = await db.query(
        'cached_lists',
        columns: ['payload'],
        where: 'owner = ? AND path = ?',
        whereArgs: [owner.scope, key],
      );
      if (rows.isEmpty) rethrow;
      final list = _asList(
        await _open(owner.scope, 'list:$key', rows.single['payload'] as String),
      );
      _check(owner);
      return list;
    }
  }

  List<dynamic> _asList(Object? data) {
    if (data is! List) throw const FormatException('Danh sách không hợp lệ');
    return data;
  }

  String _uuid() {
    final random = Random.secure();
    final b = List.generate(16, (_) => random.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final hex = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
  }

  Future<BookingResult> book(
    Dio http, {
    required int doctorId,
    required String apTime,
    required String address,
    String? note,
  }) async {
    final owner = _account;
    final body = <String, dynamic>{
      'doctorId': doctorId,
      'apTime': apTime,
      'address': address,
      if (note != null && note.isNotEmpty) 'note': note,
    };
    if (owner == null) {
      // A non-JWT test/legacy session uses the online route, never the outbox.
      await http.post('/patient/create-appointment', data: body);
      _check(owner);
      return BookingResult.submitted;
    }
    if (owner.role != 'patient') {
      throw StateError('Chỉ bệnh nhân được đặt lịch');
    }
    if (doctorId <= 0 ||
        DateTime.tryParse(apTime) == null ||
        address.trim().isEmpty) {
      throw const FormatException('Thông tin lịch hẹn không hợp lệ');
    }
    final id = _uuid();
    final claim = '${owner.scope}/$id';
    _sending.add(claim);
    try {
      final payload = await _seal(owner.scope, 'booking:$id', body);
      final db = await _db();
      _check(owner);
      await db.insert('booking_outbox', {
        'owner': owner.scope,
        'id': id,
        'payload': payload,
        'created': DateTime.now().millisecondsSinceEpoch,
      });
      _check(owner);
      _report(owner, changed: true);
      if (_offline) return BookingResult.queued;
      final submitted = await _send(http, db, owner, id, body);
      _check(owner);
      return submitted ? BookingResult.submitted : BookingResult.queued;
    } finally {
      _sending.remove(claim);
    }
  }

  /// Sync sequentially per account, preserving stable request IDs across retries.
  Future<bool> sync(Dio http) async {
    final owner = _account;
    if (owner == null ||
        owner.role != 'patient' ||
        !_syncing.add(owner.scope)) {
      return false;
    }
    var submitted = false;
    try {
      final db = await _db();
      final rows = await db.query(
        'booking_outbox',
        where: "owner = ? AND status = 'pending'",
        whereArgs: [owner.scope],
        orderBy: 'created, id',
      );
      for (final row in rows) {
        if (!identical(_account, owner)) break;
        final id = row['id'] as String;
        final claim = '${owner.scope}/$id';
        if (!_sending.add(claim)) continue;
        try {
          final body = (await _open(
            owner.scope,
            'booking:$id',
            row['payload'] as String,
          )) as Map<String, dynamic>;
          _check(owner);
          if (await _send(http, db, owner, id, body)) {
            submitted = true;
          } else {
            break;
          }
        } on DioException catch (error) {
          if (!_definitive(error)) break;
          // A terminal rejection must not block other queued appointments.
        } finally {
          _sending.remove(claim);
        }
      }
      return identical(_account, owner) && submitted;
    } finally {
      _syncing.remove(owner.scope);
    }
  }

  static bool _definitive(DioException error) {
    final status = error.response?.statusCode;
    return status != null &&
        status >= 400 &&
        status < 500 &&
        !const {401, 403, 408, 425, 429}.contains(status);
  }

  Future<bool> _send(
    Dio http,
    Database db,
    _Account owner,
    String id,
    Map<String, dynamic> body,
  ) async {
    _check(owner);
    final updated = await db.update(
      'booking_outbox',
      {'attempted': 1},
      where: "owner = ? AND id = ? AND status = 'pending'",
      whereArgs: [owner.scope, id],
    );
    if (updated == 0) return false;
    _check(owner);
    try {
      final response = await http.post(
        '/patient/create-appointment',
        data: {...body, 'clientRequestId': id},
        options: owner.options,
      );
      if (response.data is! Map ||
          response.data['clientRequestId'] != id ||
          response.data['id'] == null) {
        // The server may have accepted it; an ambiguous response cannot be
        // interpreted as success or silently discarded.
        await _setError(db, owner, id, 'Chưa nhận được xác nhận từ máy chủ');
        _report(owner, offline: false, changed: true);
        return false;
      }
      await db.delete(
        'booking_outbox',
        where: 'owner = ? AND id = ?',
        whereArgs: [owner.scope, id],
      );
      _report(owner, offline: false, changed: true);
      return true;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (_definitive(error)) {
        await db.update(
          'booking_outbox',
          {
            'status': 'failed',
            'error': status == 409
                ? 'Khung giờ không còn trống. Vui lòng chọn lại.'
                : 'Máy chủ từ chối yêu cầu. Vui lòng kiểm tra và đặt lại.',
          },
          where: 'owner = ? AND id = ?',
          whereArgs: [owner.scope, id],
        );
        _report(owner, offline: false, changed: true);
        rethrow;
      }
      final authError = status == 401 || status == 403;
      await _setError(
        db,
        owner,
        id,
        authError
            ? 'Cần đăng nhập lại để đồng bộ.'
            : 'Chưa nhận được xác nhận. Sẽ thử đồng bộ lại.',
      );
      _report(owner, offline: _transient(error), changed: true);
      return false;
    }
  }

  Future<void> _setError(
    Database db,
    _Account owner,
    String id,
    String error,
  ) async {
    await db.update(
      'booking_outbox',
      {'error': error},
      where: 'owner = ? AND id = ?',
      whereArgs: [owner.scope, id],
    );
  }

  Future<List<PendingBooking>> pendingBookings() async {
    final owner = _account;
    if (owner == null || owner.role != 'patient') return [];
    final db = await _db();
    final rows = await db.query(
      'booking_outbox',
      where: 'owner = ?',
      whereArgs: [owner.scope],
      orderBy: 'created DESC, id',
    );
    final bookings = <PendingBooking>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final body = (await _open(
        owner.scope,
        'booking:$id',
        row['payload'] as String,
      )) as Map<String, dynamic>;
      bookings.add(
        PendingBooking(
          id: id,
          doctorId: body['doctorId'] as int,
          apTime: body['apTime'] as String,
          address: body['address'] as String,
          note: body['note'] as String?,
          status: row['status'] == 'failed'
              ? PendingBookingStatus.failed
              : PendingBookingStatus.pending,
          attempted: row['attempted'] == 1,
          error: row['error'] as String?,
        ),
      );
    }
    _check(owner);
    return bookings;
  }

  Future<bool> cancelPending(String id) async {
    final owner = _account;
    if (owner == null || _sending.contains('${owner.scope}/$id')) {
      return false;
    }
    final db = await _db();
    _check(owner);
    final deleted = await db.delete(
      'booking_outbox',
      where: "owner = ? AND id = ? AND (attempted = 0 OR status = 'failed')",
      whereArgs: [owner.scope, id],
    );
    _check(owner);
    if (deleted > 0) _report(owner, changed: true);
    return deleted > 0;
  }
}
