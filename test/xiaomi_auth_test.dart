import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/xiaomi_auth.dart';

void main() {
  const validHex =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  group('OwnerDataParser', () {
    test('parses askbluetoothkey JSON with encrypt_type 0 (no PIN needed)', () {
      final scooters = OwnerDataParser.parse(
        '{"code":0,"result":{"key":"$validHex","encrypt_type":0}}',
      );
      expect(scooters, hasLength(1));
      final s = scooters.single;
      expect(s.keyFormat, KeyFormat.plain);
      expect(s.requiresPin, false);
      expect(s.needsExplicitFormat, false);
      expect(s.toOwnerKey().open(), hexBytes(validHex));
      expect(s.toString(), isNot(contains(validHex)));
    });

    test('parses askbluetoothkey JSON with encrypt_type 1 (PIN required)', () {
      final scooters = OwnerDataParser.parse(
        '{"code":0,"result":{"key":"${'aa' * 32}","encrypt_type":1,"mac":"2c:19:5c:11:22:33","name":"Garage 4 Pro"}}',
      );
      final s = scooters.single;
      expect(s.keyFormat, KeyFormat.pinEncrypted);
      expect(s.requiresPin, true);
      expect(s.mac, '2C:19:5C:11:22:33');
      expect(s.name, 'Garage 4 Pro');
      expect(() => s.toOwnerKey(), throwsA(isA<XiaomiAuthException>()));
      expect(
        s.toOwnerKey(pin: '123456').open(),
        hexBytes(
          'bf30282d49bcb24ba98e25188ac551286f3e440bba1b58d0baa45639616dc382',
        ),
      );
    });

    test('rejects missing or unknown encrypt_type and non-zero cloud code', () {
      expect(
        () => OwnerDataParser.parse('{"key":"$validHex"}'),
        throwsA(
          isA<XiaomiAuthException>().having(
            (e) => e.kind,
            'kind',
            XiaomiAuthErrorKind.invalidData,
          ),
        ),
      );
      expect(
        () => OwnerDataParser.parse('{"key":"$validHex","encrypt_type":2}'),
        throwsA(
          isA<XiaomiAuthException>().having(
            (e) => e.kind,
            'kind',
            XiaomiAuthErrorKind.invalidData,
          ),
        ),
      );
      expect(
        () => OwnerDataParser.parse('{"code":-1,"message":"denied"}'),
        throwsA(
          isA<XiaomiAuthException>().having(
            (e) => e.kind,
            'kind',
            XiaomiAuthErrorKind.accessDenied,
          ),
        ),
      );
    });

    test('filters multi-device list to compatible xiaomi.scooter.t2336', () {
      final list = OwnerDataParser.parse('''
        {
          "devices": [
            {"did":"1","name":"Desk Lamp","model":"yeelink.light.lamp4"},
            {"did":"2","name":"Daily 4 Pro","model":"xiaomi.scooter.t2336","mac":"AA:BB:CC:00:11:22","key":"$validHex","encrypt_type":0}
          ]
        }
      ''');
      expect(list, hasLength(1));
      expect(list.single.name, 'Daily 4 Pro');
      expect(list.single.mac, 'AA:BB:CC:00:11:22');

      expect(
        () => OwnerDataParser.parse(
          '{"devices":[{"did":"1","name":"Lamp","model":"yeelink.light.lamp4"}]}',
        ),
        throwsA(
          isA<XiaomiAuthException>().having(
            (e) => e.kind,
            'kind',
            XiaomiAuthErrorKind.noCompatibleScooters,
          ),
        ),
      );
    });

    test('scooter.env without SCOOTER_ENCRYPT_TYPE requires explicit format confirmation', () {
      final parsed = OwnerDataParser.parse('''
          SCOOTER_PSK_LOCAL=$validHex
          SCOOTER_BLE_ADDRESS=2C:19:5C:44:55:66
        ''');
      final s = parsed.single;
      expect(s.needsExplicitFormat, true);
      expect(s.mac, '2C:19:5C:44:55:66');
      expect(() => s.toOwnerKey(), throwsA(isA<XiaomiAuthException>()));
      expect(s.withFormat(KeyFormat.plain).toOwnerKey().valid, true);
    });
  });

  group('MiCloudCrypto', () {
    test('RC4 1024-byte drop round-trips and builds signed params', () {
      final ssecurity = base64Encode(List<int>.generate(16, (i) => i + 1));
      final nonce = MiCloudCrypto.generateNonce(
        1700000000000,
        random8: const [1, 2, 3, 4, 5, 6, 7, 8],
      );
      final sn = MiCloudCrypto.signedNonce(nonce, ssecurity);
      const plain = '{"type":"own","did":"123456","keyid":0}';
      final enc = MiCloudCrypto.encryptRc4(sn, plain);
      expect(enc, isNot(plain));
      expect(MiCloudCrypto.decryptRc4(sn, enc), plain);

      final params = MiCloudCrypto.buildEncryptedParams(
        url: 'https://de.api.io.mi.com/app/share/askbluetoothkey',
        method: 'POST',
        ssecurityB64: ssecurity,
        nonceB64: nonce,
        params: {'data': plain},
      );
      expect(params['ssecurity'], ssecurity);
      expect(params['_nonce'], nonce);
      expect(params['signature'], isNotEmpty);
      expect(MiCloudCrypto.decryptRc4(sn, params['data']!), plain);
    });
  });

  group('XiaomiCloudSignIn', () {
    test('reports network failure when offline', () async {
      final auth = XiaomiCloudSignIn(
        httpClientFactory: () =>
            _ThrowingHttpClient(const SocketException('Offline')),
      );
      await expectLater(
        auth.signInWithBrowser(),
        throwsA(
          isA<XiaomiAuthException>().having(
            (e) => e.kind,
            'kind',
            XiaomiAuthErrorKind.network,
          ),
        ),
      );
    });

    test('completes long-poll + sts (ignoring EXPIRED cookie) + encrypted scooter discovery', () async {
      final ssecurity = base64Encode(List<int>.generate(16, (i) => i + 9));
      late HttpServer server;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://${server.address.host}:${server.port}';

      server.listen((req) async {
        final path = req.uri.path;
        if (path == '/longPolling/loginUrl') {
          req.response
            ..statusCode = 200
            ..write(
              '&&&START&&&${jsonEncode({'code': 0, 'loginUrl': '$base/confirm', 'lp': '$base/lp', 'timeout': 30})}',
            );
        } else if (path == '/lp') {
          await Future<void>.delayed(const Duration(milliseconds: 80));
          req.response
            ..statusCode = 200
            ..write(
              '&&&START&&&${jsonEncode({'userId': '998877', 'ssecurity': ssecurity, 'location': '$base/sts'})}',
            );
        } else if (path == '/sts') {
          req.response.headers.add(
            HttpHeaders.setCookieHeader,
            'serviceToken=tok_synth_valid; Path=/',
          );
          req.response.headers.add(
            HttpHeaders.setCookieHeader,
            'serviceToken=EXPIRED; Domain=.example.invalid; Path=/',
          );
          req.response
            ..statusCode = 200
            ..write('ok');
        } else if (path == '/app/home/device_list') {
          final nonce = req.uri.queryParameters['_nonce']!;
          final sn = MiCloudCrypto.signedNonce(nonce, ssecurity);
          final body = jsonEncode({
            'code': 0,
            'result': {
              'list': [
                {
                  'did': 'blt.3.synthetic1',
                  'name': 'My 4 Pro 2nd Gen',
                  'model': 'xiaomi.scooter.t2336',
                  'mac': '2C:19:5C:AA:BB:CC',
                },
              ],
            },
          });
          req.response
            ..statusCode = 200
            ..write(MiCloudCrypto.encryptRc4(sn, body));
        } else if (path == '/app/v2/homeroom/gethome') {
          final nonce = req.uri.queryParameters['_nonce']!;
          final sn = MiCloudCrypto.signedNonce(nonce, ssecurity);
          req.response
            ..statusCode = 200
            ..write(
              MiCloudCrypto.encryptRc4(
                sn,
                jsonEncode({
                  'code': 0,
                  'result': {'homelist': []},
                }),
              ),
            );
        } else if (path == '/app/share/askbluetoothkey') {
          final nonce = req.uri.queryParameters['_nonce']!;
          final sn = MiCloudCrypto.signedNonce(nonce, ssecurity);
          req.response
            ..statusCode = 200
            ..write(
              MiCloudCrypto.encryptRc4(
                sn,
                jsonEncode({
                  'code': 0,
                  'result': {'key': validHex, 'encrypt_type': 0},
                }),
              ),
            );
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      var launchedBrowser = false;
      final auth = XiaomiCloudSignIn(
        launchBrowser: (uri) async {
          launchedBrowser = uri.toString() == '$base/confirm';
          return true;
        },
        httpClientFactory: () => _LoopbackRewritingClient(server.port),
      );

      final scooters = await auth.signInWithBrowser(
        timeout: const Duration(seconds: 5),
      );
      expect(launchedBrowser, isTrue);
      expect(scooters, hasLength(1));
      expect(scooters.single.name, 'My 4 Pro 2nd Gen');
      expect(scooters.single.mac, '2C:19:5C:AA:BB:CC');
      expect(scooters.single.keyFormat, KeyFormat.plain);
      expect(scooters.single.requiresPin, isFalse);
      expect(scooters.single.toOwnerKey().open(), hexBytes(validHex));
    });
  });
}

class _LoopbackRewritingClient implements HttpClient {
  final HttpClient _inner = HttpClient();
  final int port;
  _LoopbackRewritingClient(this.port);

  Uri _rewrite(Uri url) => Uri(
    scheme: 'http',
    host: InternetAddress.loopbackIPv4.address,
    port: port,
    path: url.path,
    query: url.query.isEmpty ? null : url.query,
  );

  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _inner.getUrl(_rewrite(url));

  @override
  Future<HttpClientRequest> postUrl(Uri url) {
    // Only simulate 'de' shard succeeding; other shards return 404 cleanly.
    if (url.host.endsWith('api.io.mi.com') && !url.host.startsWith('de.')) {
      return _inner.postUrl(
        Uri(
          scheme: 'http',
          host: InternetAddress.loopbackIPv4.address,
          port: port,
          path: '/unused-shard',
        ),
      );
    }
    return _inner.postUrl(_rewrite(url));
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingHttpClient implements HttpClient {
  final Object error;
  _ThrowingHttpClient(this.error);

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => Future.error(error);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
