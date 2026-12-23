import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:dacn_app/services/offline_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const origin = 'https://clinic.test';
const path = '/patient/list-appointment';
String token(int sub, {String role = 'patient', String signature = 'a'}) =>
    'x.${base64Url.encode(utf8.encode(jsonEncode({'sub': sub, 'role': role})))}.$signature';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory directory;
  late OfflineStore store;
  late Dio http;
  late Future<void> Function(RequestOptions, RequestInterceptorHandler) respond;
  late int requests;
  late String dbPath;
  final keys = <String, SecretKey>{};
  Future<SecretKey> key(String scope) async => keys.putIfAbsent(
    scope,
    () => SecretKey(List.filled(32, keys.length + 1)),
  );

  OfflineStore open() => OfflineStore(
    factory: databaseFactoryFfi,
    databasePath: dbPath,
    keys: key,
  );
  void activate(int id, {String server = origin, String signature = 'a'}) =>
      store.activate(token(id, signature: signature), server: server);
  void networkError(
    RequestOptions request,
    RequestInterceptorHandler handler,
  ) => handler.reject(
    DioException(
      requestOptions: request,
      type: DioExceptionType.connectionError,
    ),
  );
  void ok(
    RequestOptions request,
    RequestInterceptorHandler handler,
    Object data, {
    int status = 200,
  }) => handler.resolve(
    Response(requestOptions: request, statusCode: status, data: data),
  );
  void reject(
    RequestOptions request,
    RequestInterceptorHandler handler,
    int status,
  ) => handler.reject(
    DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      response: Response(requestOptions: request, statusCode: status),
    ),
  );
  Future<BookingResult> book({String address = 'private address sample'}) =>
      store.book(
        http,
        doctorId: 7,
        apTime: '2027-01-02T01:00:00.000Z',
        address: address,
        note: 'private note sample',
      );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('clinic_offline_test_');
    dbPath = '${directory.path}/cache.sqlite';
    store = open();
    activate(11);
    requests = 0;
    http = Dio(BaseOptions(baseUrl: origin));
    http.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          requests++;
          await respond(request, handler);
        },
      ),
    );
    respond = (r, h) async => networkError(r, h);
  });
  tearDown(() async {
    await store.close();
    http.close(force: true);
    if (await directory.exists()) await directory.delete(recursive: true);
    keys.clear();
  });

  test('cache survives restart, SQLite payload is encrypted, cache-only read makes no API call', () async {
    respond = (r, h) async {
      expect(r.headers['Authorization'], 'Bearer ${token(11)}');
      ok(r, h, [
        {'note': 'private appointment sample'},
      ]);
    };
    expect(await store.readList(http, path), [
      {'note': 'private appointment sample'},
    ]);
    final db = await databaseFactoryFfi.openDatabase(dbPath);
    final payload =
        (await db.query('cached_lists')).single['payload'] as String;
    expect(payload, isNot(contains('private appointment sample')));
    await store.close();
    store = open();
    activate(11, signature: 'refreshed');
    respond = (r, h) async => networkError(r, h);
    expect(await store.cachedList(http, path), [
      {'note': 'private appointment sample'},
    ]);
    expect(requests, 1);
    expect(await store.readList(http, path), [
      {'note': 'private appointment sample'},
    ]);
    expect(store.offline, isTrue);
  });

  test(
    'cache is isolated across accounts, backend origins, and disallowed paths',
    () async {
      respond = (r, h) async => ok(r, h, [
        {'id': 11},
      ]);
      await store.readList(http, path);
      await store.readList(http, '/patient/me');
      expect(await store.cachedList(http, '/patient/me'), isNull);
      activate(12);
      expect(await store.cachedList(http, path), isNull);
      respond = (r, h) async => networkError(r, h);
      await expectLater(
        store.readList(http, path),
        throwsA(isA<DioException>()),
      );
      activate(11, server: 'https://other.test');
      expect(await store.cachedList(http, path), isNull);
      activate(11);
      expect(await store.cachedList(http, path), [
        {'id': 11},
      ]);
      store.signOut();
      expect(await store.cachedList(http, path), isNull);
      expect(await store.pendingBookings(), isEmpty);
    },
  );

  test('401/403 response is not replaced by a cached record', () async {
    respond = (r, h) async => ok(r, h, [1]);
    await store.readList(http, path);
    for (final status in [401, 403]) {
      respond = (r, h) async => reject(r, h, status);
      await expectLater(
        store.readList(http, path),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            status,
          ),
        ),
      );
    }
  });

  test('availability query cache uses canonical parameters', () async {
    respond = (r, h) async => ok(r, h, ['2027-01-02T01:00:00Z']);
    await store.readList(
      http,
      '/doctor/availability',
      queryParameters: {'doctorId': 7, 'date': '2027-01-02'},
    );
    expect(
      await store.cachedList(
        http,
        '/doctor/availability',
        queryParameters: {'date': '2027-01-02', 'doctorId': 7},
      ),
      hasLength(1),
    );
    expect(
      await store.cachedList(
        http,
        '/doctor/availability',
        queryParameters: {'doctorId': 8, 'date': '2027-01-02'},
      ),
      isNull,
    );
  });

  test('late response from old account not returned to new account', () async {
    final started = Completer<void>();
    final finished = Completer<void>();
    respond = (r, h) async {
      started.complete();
      await finished.future;
      ok(r, h, [
        {'id': 11},
      ]);
    };
    final result = store.readList(http, path);
    await started.future;
    activate(12);
    final check = expectLater(result, throwsStateError);
    finished.complete();
    await check;
    expect(await store.cachedList(http, path), isNull);
    activate(11);
    expect(await store.cachedList(http, path), [
      {'id': 11},
    ]);
  });

  test('offline request retained through restart and synchronized once with original UUID', () async {
    // Establish disconnected state before entering the form.
    await expectLater(store.readList(http, path), throwsA(isA<DioException>()));
    expect(await book(), BookingResult.queued);
    final original = (await store.pendingBookings()).single;
    expect(original.attempted, isFalse);
    expect(original.canCancel, isTrue);
    final db = await databaseFactoryFfi.openDatabase(dbPath);
    final row = (await db.query('booking_outbox')).single;
    expect(row.toString(), isNot(contains('private address sample')));
    expect(row.toString(), isNot(contains('private note sample')));
    await store.close();
    store = open();
    activate(12);
    expect(await store.pendingBookings(), isEmpty);
    expect(await store.sync(http), isFalse);
    activate(11, signature: 'refreshed');
    expect((await store.pendingBookings()).single.id, original.id);
    var sends = 0;
    respond = (r, h) async {
      sends++;
      expect(r.path, '/patient/create-appointment');
      expect(
        r.headers['Authorization'],
        'Bearer ${token(11, signature: 'refreshed')}',
      );
      expect(r.data['clientRequestId'], original.id);
      expect(r.data['address'], 'private address sample');
      ok(r, h, {'id': 99, 'clientRequestId': original.id}, status: 201);
    };
    expect(await store.sync(http), isTrue);
    expect(await store.sync(http), isFalse);
    expect(sends, 1);
    expect(await store.pendingBookings(), isEmpty);
  });

  test('uncertain response preserves UUID and cannot be cancelled; later retry succeeds', () async {
    String? requestId;
    respond = (r, h) async {
      requestId = r.data['clientRequestId'] as String;
      networkError(r, h);
    };
    expect(await book(), BookingResult.queued);
    var item = (await store.pendingBookings()).single;
    expect(item.id, requestId);
    expect(item.attempted, isTrue);
    expect(await store.cancelPending(item.id), isFalse);
    respond = (r, h) async => ok(r, h, {'id': 1}, status: 201);
    expect(await store.sync(http), isFalse);
    expect((await store.pendingBookings()).single.id, requestId);
    respond = (r, h) async {
      expect(r.data['clientRequestId'], requestId);
      ok(r, h, {'id': 1, 'clientRequestId': requestId}, status: 201);
    };
    expect(await store.sync(http), isTrue);
    expect(await store.pendingBookings(), isEmpty);
  });

  test('authentication failure retains pending; conflict is terminal and dismissible', () async {
    respond = (r, h) async => reject(r, h, 401);
    expect(await book(), BookingResult.queued);
    var item = (await store.pendingBookings()).single;
    expect(item.status, PendingBookingStatus.pending);
    expect(item.error, isNotNull);
    expect(item.canCancel, isFalse);
    respond = (r, h) async => reject(r, h, 409);
    expect(await store.sync(http), isFalse);
    item = (await store.pendingBookings()).single;
    expect(item.status, PendingBookingStatus.failed);
    expect(item.canCancel, isTrue);
    expect(await store.cancelPending(item.id), isTrue);
    expect(await store.pendingBookings(), isEmpty);
  });

  test(
    'never-sent request can be cancelled, cannot be sent on restart',
    () async {
      await expectLater(
        store.readList(http, path),
        throwsA(isA<DioException>()),
      );
      await book();
      final item = (await store.pendingBookings()).single;
      expect(await store.cancelPending(item.id), isTrue);
      expect(await store.sync(http), isFalse);
      expect(requests, 1);
    },
  );
}
