import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:pointycastle/digests/sha1.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bluetooth.dart';
import 'protocol.dart';

const supportedScooterModel = 'xiaomi.scooter.t2336';

enum XiaomiAuthErrorKind {
  cancelled,
  expired,
  network,
  accessDenied,
  noCompatibleScooters,
  bleKeyUnavailable,
  invalidData,
}

class XiaomiAuthException implements Exception {
  final XiaomiAuthErrorKind kind;
  final String message;
  final List<OwnedScooter> partialScooters;

  const XiaomiAuthException(
    this.kind,
    this.message, {
    this.partialScooters = const [],
  });

  @override
  String toString() => message;
}

class QrLoginSession {
  final Uri loginUrl;
  final Uint8List? qrPng;
  const QrLoginSession({required this.loginUrl, this.qrPng});

  @override
  String toString() => 'QrLoginSession(hasQr=${qrPng != null})';
}

class OwnedScooter {
  final String did;
  final String name;
  final String model;
  final String? mac;
  final String? keyHex;
  final KeyFormat? keyFormat;
  final bool needsExplicitFormat;

  const OwnedScooter({
    required this.did,
    required this.name,
    this.model = supportedScooterModel,
    this.mac,
    this.keyHex,
    this.keyFormat,
    this.needsExplicitFormat = false,
  });

  bool get isCompatible => model == supportedScooterModel;
  bool get hasKeyMaterial =>
      keyHex != null && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(keyHex!);
  bool get hasCompleteBleKey => hasKeyMaterial && keyFormat != null;
  bool get requiresPin => keyFormat == KeyFormat.pinEncrypted;

  OwnedScooter withFormat(KeyFormat format) => OwnedScooter(
    did: did,
    name: name,
    model: model,
    mac: mac,
    keyHex: keyHex,
    keyFormat: format,
    needsExplicitFormat: false,
  );

  OwnerKey toOwnerKey({String pin = ''}) {
    final hex = keyHex;
    final fmt = keyFormat;
    if (hex == null || !hasKeyMaterial) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.bleKeyUnavailable,
        'No 64-character Bluetooth key is available for this scooter yet.',
      );
    }
    if (fmt == null || needsExplicitFormat) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Select whether your Xiaomi Home scooter passcode is off (type 0) or on (type 1).',
      );
    }
    final key = switch (fmt) {
      KeyFormat.plain => OwnerKey.plain(hex),
      KeyFormat.pinEncrypted => OwnerKey.pinProtected(hex, pin),
    };
    if (!key.valid) {
      throw XiaomiAuthException(XiaomiAuthErrorKind.invalidData, switch (fmt) {
        KeyFormat.plain => 'Unencrypted BLE keys (type 0) must be 64 hex characters without a PIN.',
        KeyFormat.pinEncrypted =>
          'Enter the numeric scooter passcode configured in Xiaomi Home.',
      });
    }
    return key;
  }

  @override
  String toString() =>
      'OwnedScooter(model=$model, hasKey=$hasKeyMaterial, format=${keyFormat?.encryptType})';
}

/// Parses legitimately provided owner authorization payloads (JSON responses
/// containing explicit `encrypt_type` 0 or 1, multi-device lists, or `.env`
/// owner exports) without ever guessing key protection from an empty PIN.
class OwnerDataParser {
  static final _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  static List<OwnedScooter> parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Paste or choose your owner scooter key data first.',
      );
    }
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return _parseJson(trimmed);
    }
    if (trimmed.contains('=')) {
      return _parseEnv(trimmed);
    }
    throw const XiaomiAuthException(
      XiaomiAuthErrorKind.invalidData,
      'Unrecognized format. Provide owner JSON (with encrypt_type 0 or 1) or use Advanced setup.',
    );
  }

  static List<OwnedScooter> _parseJson(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Malformed JSON. Check that the entire response was copied.',
      );
    }
    if (decoded is List) {
      return _filterDeviceList(decoded);
    }
    if (decoded is! Map) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Unsupported JSON structure.',
      );
    }
    final map = Map<String, Object?>.from(decoded);
    if (map.containsKey('code') && map['code'] != 0 && map['code'] != null) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.accessDenied,
        'The Xiaomi response indicates an authorization or request error.',
      );
    }
    final devices =
        map['devices'] ??
        map['list'] ??
        map['device_info'] ??
        (map['result'] is Map
            ? ((map['result'] as Map)['devices'] ??
                  (map['result'] as Map)['list'] ??
                  (map['result'] as Map)['device_info'])
            : null);
    if (devices is List) {
      return _filterDeviceList(devices);
    }

    final payload = map['result'] is Map
        ? <String, Object?>{
            ...map,
            ...Map<String, Object?>.from(map['result'] as Map),
          }
        : map;
    final scooter = _parseSingleEntry(payload, requireKey: true, index: 1);
    if (!scooter.isCompatible) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.noCompatibleScooters,
        'This data is for a different Xiaomi model, not the Scooter 4 Pro (2nd Gen).',
      );
    }
    return [scooter];
  }

  static List<OwnedScooter> _filterDeviceList(List<Object?> items) {
    if (items.isEmpty) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.noCompatibleScooters,
        'No compatible Xiaomi Electric Scooter 4 Pro (2nd Gen) found.',
      );
    }
    final compatible = <OwnedScooter>[];
    var sawEntry = false;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      sawEntry = true;
      final entry = _parseSingleEntry(
        Map<String, Object?>.from(item),
        requireKey: false,
        index: i + 1,
      );
      if (entry.isCompatible) {
        compatible.add(entry);
      }
    }
    if (!sawEntry) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Device list contains no valid scooter records.',
      );
    }
    if (compatible.isEmpty) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.noCompatibleScooters,
        'No compatible Xiaomi Electric Scooter 4 Pro (2nd Gen) found on this account.',
      );
    }
    return compatible;
  }

  static OwnedScooter _parseSingleEntry(
    Map<String, Object?> map, {
    required bool requireKey,
    required int index,
  }) {
    final modelRaw = map['model']?.toString().trim();
    final pidRaw = map['pid'] ?? map['product_id'];
    final pid = pidRaw is int
        ? pidRaw
        : (pidRaw is String ? int.tryParse(pidRaw) : null);
    final model = (modelRaw != null && modelRaw.isNotEmpty)
        ? modelRaw
        : (pid == scooterProductId || requireKey
              ? supportedScooterModel
              : 'unknown');

    final rawKey = (map['key'] ?? map['ltmk'] ?? map['ble_key'])
        ?.toString()
        .replaceAll(RegExp(r'\s'), '');
    KeyFormat? format;
    if (rawKey != null && rawKey.isNotEmpty) {
      if (!_hex64.hasMatch(rawKey)) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.invalidData,
          'BLE key must be exactly 64 hexadecimal characters (32 bytes).',
        );
      }
      if (!map.containsKey('encrypt_type')) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.invalidData,
          'JSON key data must include explicit encrypt_type (0 for no passcode, 1 for passcode-protected).',
        );
      }
      final rawEnc = map['encrypt_type'];
      final encInt = rawEnc is int
          ? rawEnc
          : (rawEnc is String ? int.tryParse(rawEnc.trim()) : null);
      format = KeyFormat.fromEncryptType(encInt);
      if (format == null) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.invalidData,
          'Unsupported encrypt_type. Only 0 (direct LTMK) and 1 (passcode-encrypted) are supported.',
        );
      }
    } else if (requireKey) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'No 64-character BLE key ("key") found in the provided JSON.',
      );
    }

    final rawMac =
        (map['mac'] ??
                map['bt_mac'] ??
                map['bleMac'] ??
                map['bt_mac_str'] ??
                map['address'])
            ?.toString();
    final mac = normalizeMac(rawMac);
    if (rawMac != null && rawMac.trim().isNotEmpty && mac == null) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Invalid Bluetooth MAC address format.',
      );
    }
    final did = map['did']?.toString().trim();
    final name = map['name']?.toString().trim();
    return OwnedScooter(
      did: (did != null && did.isNotEmpty) ? did : 'scooter-$index',
      name: (name != null && name.isNotEmpty)
          ? name
          : 'Xiaomi Scooter 4 Pro (2nd Gen)',
      model: model,
      mac: mac,
      keyHex: (rawKey != null && rawKey.isNotEmpty) ? rawKey : null,
      keyFormat: format,
    );
  }

  static List<OwnedScooter> _parseEnv(String text) {
    final values = <String, String>{};
    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final k = line.substring(0, eq).trim();
      var v = line.substring(eq + 1).trim();
      if (v.length >= 2 &&
          ((v.startsWith('"') && v.endsWith('"')) ||
              (v.startsWith("'") && v.endsWith("'")))) {
        v = v.substring(1, v.length - 1).trim();
      }
      values[k] = v;
    }
    final keyHex = (values['SCOOTER_PSK_LOCAL'] ?? values['SCOOTER_BLE_KEY'])
        ?.replaceAll(RegExp(r'\s'), '');
    if (keyHex == null || !_hex64.hasMatch(keyHex)) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Expected SCOOTER_PSK_LOCAL with 64 hexadecimal characters.',
      );
    }
    KeyFormat? format;
    var needsExplicit = true;
    final rawEnc = values['SCOOTER_ENCRYPT_TYPE'] ?? values['ENCRYPT_TYPE'];
    if (rawEnc != null && rawEnc.isNotEmpty) {
      format = KeyFormat.fromEncryptType(int.tryParse(rawEnc));
      if (format == null) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.invalidData,
          'Unsupported SCOOTER_ENCRYPT_TYPE. Expected 0 or 1.',
        );
      }
      needsExplicit = false;
    }
    final rawAddr = values['SCOOTER_BLE_ADDRESS'] ?? values['SCOOTER_MAC'];
    final mac = (rawAddr != null && rawAddr.isNotEmpty)
        ? normalizeMac(rawAddr)
        : null;
    if (rawAddr != null && rawAddr.isNotEmpty && mac == null) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.invalidData,
        'Invalid SCOOTER_BLE_ADDRESS MAC format.',
      );
    }
    final name = values['SCOOTER_NAME'];
    return [
      OwnedScooter(
        did: 'env-scooter',
        name: (name != null && name.isNotEmpty)
            ? name
            : 'Xiaomi Scooter 4 Pro (2nd Gen)',
        model: supportedScooterModel,
        mac: mac,
        keyHex: keyHex,
        keyFormat: format,
        needsExplicitFormat: needsExplicit,
      ),
    ];
  }
}

/// RC4 stream cipher with 1024-byte initial keystream drop, matching the
/// MIT-licensed `Xiaomi-cloud-tokens-extractor` API transport.
class MiCloudCrypto {
  static Uint8List rc4(Uint8List key, Uint8List input) {
    final s = List<int>.generate(256, (i) => i);
    var j = 0;
    for (var i = 0; i < 256; i++) {
      j = (j + s[i] + key[i % key.length]) & 0xff;
      final t = s[i];
      s[i] = s[j];
      s[j] = t;
    }
    var i = 0;
    j = 0;
    // Drop first 1024 keystream bytes.
    for (var k = 0; k < 1024; k++) {
      i = (i + 1) & 0xff;
      j = (j + s[i]) & 0xff;
      final t = s[i];
      s[i] = s[j];
      s[j] = t;
    }
    final out = Uint8List(input.length);
    for (var k = 0; k < input.length; k++) {
      i = (i + 1) & 0xff;
      j = (j + s[i]) & 0xff;
      final t = s[i];
      s[i] = s[j];
      s[j] = t;
      out[k] = input[k] ^ s[(s[i] + s[j]) & 0xff];
    }
    return out;
  }

  static String signedNonce(String nonceB64, String ssecurityB64) {
    final input = Uint8List.fromList([
      ...base64Decode(ssecurityB64),
      ...base64Decode(nonceB64),
    ]);
    return base64Encode(SHA256Digest().process(input));
  }

  static String generateNonce(int millis, {List<int>? random8}) {
    final rng = Random.secure();
    final rand = random8 ?? List<int>.generate(8, (_) => rng.nextInt(256));
    final minute = millis ~/ 60000;
    final data = Uint8List.fromList([
      ...rand,
      (minute >> 24) & 0xff,
      (minute >> 16) & 0xff,
      (minute >> 8) & 0xff,
      minute & 0xff,
    ]);
    return base64Encode(data);
  }

  static String encSignature(
    String url,
    String method,
    String signedNonceB64,
    Map<String, String> params,
  ) {
    final path = Uri.parse(url).path.replaceFirst('/app/', '/');
    final parts = <String>[
      method.toUpperCase(),
      path,
      for (final e in params.entries) '${e.key}=${e.value}',
      signedNonceB64,
    ];
    final digest = SHA1Digest().process(
      Uint8List.fromList(utf8.encode(parts.join('&'))),
    );
    return base64Encode(digest);
  }

  static String encryptRc4(String signedNonceB64, String payload) =>
      base64Encode(
        rc4(
          base64Decode(signedNonceB64),
          Uint8List.fromList(utf8.encode(payload)),
        ),
      );

  static String decryptRc4(String signedNonceB64, String payloadB64) =>
      utf8.decode(
        rc4(base64Decode(signedNonceB64), base64Decode(payloadB64.trim())),
      );

  static Map<String, String> buildEncryptedParams({
    required String url,
    required String method,
    required String ssecurityB64,
    required String nonceB64,
    required Map<String, String> params,
  }) {
    final sn = signedNonce(nonceB64, ssecurityB64);
    final out = Map<String, String>.from(params);
    out['rc4_hash__'] = encSignature(url, method, sn, out);
    for (final k in out.keys.toList()) {
      out[k] = encryptRc4(sn, out[k]!);
    }
    out['signature'] = encSignature(url, method, sn, out);
    out['ssecurity'] = ssecurityB64;
    out['_nonce'] = nonceB64;
    return out;
  }
}

abstract interface class XiaomiSignInDriver {
  Future<List<OwnedScooter>> signInWithBrowser({
    void Function(QrLoginSession)? onSessionReady,
    void Function(String)? onStage,
    Duration? timeout,
  });
  Future<void> cancel();
}

/// Xiaomi Cloud QR / browser sign-in client based on the MIT-licensed
/// `QrCodeXiaomiCloudConnector` (`Xiaomi-cloud-tokens-extractor`) and
/// `mehesbalazs/xiaomi-scooter-4-pro-2/tokens/get_ltmk.py`.
///
/// Opens Xiaomi's own sign-in confirmation page in the system browser (no
/// password is ever entered in ScooterKey), discovers compatible
/// `xiaomi.scooter.t2336` scooters across Xiaomi Cloud shards, fetches the
/// owner BLE key (`/share/askbluetoothkey`) with explicit `encrypt_type`
/// (0 or 1), and clears cloud session tokens from memory immediately.
class XiaomiCloudSignIn implements XiaomiSignInDriver {
  static const _servers = ['de', 'ru', 'cn', 'us', 'sg', 'i2', 'tw', 'in'];
  static const _loginUrlEndpoint =
      'https://account.xiaomi.com/longPolling/loginUrl';
  static const _oauthChannel = MethodChannel('scooter/oauth');

  final Future<bool> Function(Uri) launchBrowser;
  final HttpClient Function() httpClientFactory;

  bool _cancelled = false;
  HttpClient? _activeClient;

  XiaomiCloudSignIn({
    Future<bool> Function(Uri)? launchBrowser,
    HttpClient Function()? httpClientFactory,
  }) : launchBrowser = launchBrowser ?? _defaultLaunchBrowser,
       httpClientFactory = httpClientFactory ?? HttpClient.new;

  static Future<bool> _defaultLaunchBrowser(Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.inAppBrowserView)) {
        return true;
      }
    } catch (_) {
      /* Fall back to external browser */
    }
    return launchUrl(url, mode: LaunchMode.externalApplication);
  }

  static String _clientAgent() => 'ScooterKey/0.3.4';

  static String _ephemeralDeviceId() {
    final rng = Random.secure();
    return String.fromCharCodes(List.generate(16, (_) => 97 + rng.nextInt(26)));
  }

  Future<void> _setNativeKeepAlive(bool active) async {
    if (!Platform.isAndroid) return;
    try {
      WidgetsBinding.instance;
      await _oauthChannel.invokeMethod<void>(
        active ? 'startKeepAlive' : 'stopKeepAlive',
      );
    } catch (_) {
      /* No-op in unit tests or platforms without the native service */
    }
  }

  Future<void> _returnToApp() async {
    if (Platform.isAndroid) {
      try {
        WidgetsBinding.instance;
        await _oauthChannel.invokeMethod<void>('bringToFront');
      } catch (_) {}
    } else if (Platform.isIOS) {
      try {
        await closeInAppWebView();
      } catch (_) {}
    }
  }

  @override
  Future<void> cancel() async {
    _cancelled = true;
    final c = _activeClient;
    _activeClient = null;
    try {
      c?.close(force: true);
    } catch (_) {}
  }

  Map<String, Object?> _parseXiaomiJson(String raw) {
    final clean = raw.replaceFirst('&&&START&&&', '').trim();
    final decoded = jsonDecode(clean);
    if (decoded is! Map) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.network,
        'Unexpected response from Xiaomi.',
      );
    }
    return Map<String, Object?>.from(decoded);
  }

  void _recordCookies(HttpClientResponse resp, Map<String, String> jar) {
    bool validValue(String v) =>
        v.isNotEmpty && v != 'EXPIRED' && v != '""' && v != "''";

    final rawHeaders = resp.headers[HttpHeaders.setCookieHeader];
    if (rawHeaders != null) {
      for (final header in rawHeaders) {
        final pair = header.split(';').first;
        final eq = pair.indexOf('=');
        if (eq > 0) {
          final name = pair.substring(0, eq).trim();
          final value = pair.substring(eq + 1).trim();
          if (name.isNotEmpty && validValue(value)) {
            jar[name] = value;
          }
        }
      }
    }
    try {
      for (final cookie in resp.cookies) {
        final value = cookie.value.trim();
        if (cookie.name.isNotEmpty && validValue(value)) {
          jar[cookie.name] = value;
        }
      }
    } catch (_) {
      /* Raw header parsing above already captured the cookies */
    }
  }

  bool get _isAppBackgrounded {
    try {
      final state = WidgetsBinding.instance.lifecycleState;
      return state != null && state != AppLifecycleState.resumed;
    } catch (_) {
      return false;
    }
  }

  HttpClient _newClient() {
    final c = httpClientFactory()
      ..connectionTimeout = const Duration(seconds: 15);
    _activeClient = c;
    return c;
  }

  /// Retries transient socket/HTTP failures caused by Android freezing
  /// background network sockets while the user is in the browser tab,
  /// waiting until ScooterKey returns to the foreground plus up to 12s.
  Future<T> _withNetworkRetry<T>(
    String step,
    Future<T> Function(HttpClient client) action,
  ) async {
    var client = _newClient();
    var foregroundAttempts = 0;
    final bgDeadline = DateTime.now().add(const Duration(minutes: 3));
    while (true) {
      if (_cancelled) {
        client.close(force: true);
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.cancelled,
          'Xiaomi sign-in was cancelled.',
        );
      }
      try {
        final res = await action(client);
        client.close(force: false);
        return res;
      } on XiaomiAuthException {
        client.close(force: true);
        rethrow;
      } on Object catch (e) {
        client.close(force: true);
        final transient =
            e is SocketException ||
            e is HttpException ||
            e is TimeoutException ||
            e is HandshakeException;
        if (!transient || _cancelled) {
          if (_cancelled) {
            throw const XiaomiAuthException(
              XiaomiAuthErrorKind.cancelled,
              'Xiaomi sign-in was cancelled.',
            );
          }
          rethrow;
        }
        if (_isAppBackgrounded && DateTime.now().isBefore(bgDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
          client = _newClient();
          continue;
        }
        foregroundAttempts++;
        if (foregroundAttempts >= 6) {
          throw XiaomiAuthException(
            XiaomiAuthErrorKind.network,
            'Network connection interrupted ($step). Check your internet and try again.',
          );
        }
        await Future<void>.delayed(
          Duration(milliseconds: 500 * foregroundAttempts),
        );
        client = _newClient();
      }
    }
  }

  String _cookieHeader(Map<String, String> jar) =>
      jar.entries.map((e) => '${e.key}=${e.value}').join('; ');

  Future<(int status, Uint8List body)> _getWithCookies(
    HttpClient client,
    Uri uri,
    Map<String, String> jar, {
    required Duration timeout,
    Map<String, String> headers = const {},
  }) async {
    var current = uri;
    for (var hops = 0; hops < 8; hops++) {
      if (_cancelled) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.cancelled,
          'Xiaomi sign-in was cancelled.',
        );
      }
      final req = await client.getUrl(current).timeout(timeout);
      req.followRedirects = false;
      headers.forEach(req.headers.set);
      if (jar.isNotEmpty) {
        req.headers.set(HttpHeaders.cookieHeader, _cookieHeader(jar));
      }
      final resp = await req.close().timeout(timeout);
      _recordCookies(resp, jar);
      if (resp.isRedirect) {
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        await resp.drain<void>();
        if (loc == null || loc.isEmpty) {
          return (resp.statusCode, Uint8List(0));
        }
        current = current.resolve(loc);
        continue;
      }
      final chunks = <int>[];
      await for (final part in resp.timeout(timeout)) {
        chunks.addAll(part);
      }
      return (resp.statusCode, Uint8List.fromList(chunks));
    }
    throw const XiaomiAuthException(
      XiaomiAuthErrorKind.network,
      'Too many redirects during Xiaomi sign-in.',
    );
  }

  @override
  Future<List<OwnedScooter>> signInWithBrowser({
    void Function(QrLoginSession)? onSessionReady,
    void Function(String)? onStage,
    Duration? timeout,
  }) async {
    _cancelled = false;
    final agent = _clientAgent();
    final clientDeviceId = _ephemeralDeviceId();
    final jar = <String, String>{
      'sdkVersion': 'accountsdk-18.8.15',
      'deviceId': clientDeviceId,
    };
    String? userId;
    String? ssecurity;
    String? serviceToken;

    await _setNativeKeepAlive(true);
    try {
      onStage?.call('Contacting Xiaomi…');
      final step1Uri = Uri.parse(_loginUrlEndpoint).replace(
        queryParameters: {
          '_qrsize': '480',
          'qs': '%3Fsid%3Dxiaomiio%26_json%3Dtrue',
          'callback': 'https://sts.api.io.mi.com/sts',
          '_hasLogo': 'false',
          'sid': 'xiaomiio',
          'serviceParam': '',
          '_locale': 'en_GB',
          '_dc': DateTime.now().millisecondsSinceEpoch.toString(),
        },
      );
      final (s1Status, s1Bytes) = await _withNetworkRetry(
        'init',
        (c) => _getWithCookies(
          c,
          step1Uri,
          jar,
          timeout: const Duration(seconds: 15),
          headers: {HttpHeaders.userAgentHeader: agent},
        ),
      );
      if (s1Status != 200) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.network,
          'Xiaomi sign-in service is temporarily unavailable.',
        );
      }
      final s1Json = _parseXiaomiJson(utf8.decode(s1Bytes));
      final loginUrlStr = s1Json['loginUrl']?.toString();
      final lpUrlStr = s1Json['lp']?.toString();
      final qrUrlStr = s1Json['qr']?.toString();
      final serverTimeoutSec = (s1Json['timeout'] is int)
          ? (s1Json['timeout'] as int)
          : 180;
      if (loginUrlStr == null ||
          loginUrlStr.isEmpty ||
          lpUrlStr == null ||
          lpUrlStr.isEmpty) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.network,
          'Xiaomi did not return a sign-in link.',
        );
      }

      Uint8List? qrPng;
      if (qrUrlStr != null && qrUrlStr.isNotEmpty) {
        try {
          final (qrStatus, qrBytes) = await _withNetworkRetry(
            'qr',
            (c) => _getWithCookies(
              c,
              Uri.parse(qrUrlStr),
              jar,
              timeout: const Duration(seconds: 10),
              headers: {HttpHeaders.userAgentHeader: agent},
            ),
          );
          if (qrStatus == 200 && qrBytes.isNotEmpty) qrPng = qrBytes;
        } catch (_) {
          /* QR preview is optional; browser loginUrl still works */
        }
      }

      final loginUri = Uri.parse(loginUrlStr);
      onSessionReady?.call(QrLoginSession(loginUrl: loginUri, qrPng: qrPng));
      onStage?.call('Confirm sign-in in your browser, then return here…');

      // Start the long-poll connection BEFORE launching the browser tab so
      // Xiaomi's lp server already sees an active listener while ScooterKey is
      // still in the foreground.
      final budget =
          timeout ?? Duration(seconds: serverTimeoutSec.clamp(30, 300));
      final deadline = DateTime.now().add(budget);
      Future<Map<String, Object?>?> pollForConfirmation() async {
        while (DateTime.now().isBefore(deadline)) {
          if (_cancelled) {
            throw const XiaomiAuthException(
              XiaomiAuthErrorKind.cancelled,
              'Xiaomi sign-in was cancelled.',
            );
          }
          final remaining = deadline.difference(DateTime.now());
          if (remaining <= Duration.zero) break;
          final pollTimeout = remaining < const Duration(seconds: 120)
              ? remaining
              : const Duration(seconds: 120);
          final pollClient = _newClient();
          try {
            final (lpStatus, lpBytes) = await _getWithCookies(
              pollClient,
              Uri.parse(lpUrlStr),
              jar,
              timeout: pollTimeout,
              headers: {HttpHeaders.userAgentHeader: agent},
            );
            if (lpStatus == 200 && lpBytes.isNotEmpty) {
              return _parseXiaomiJson(utf8.decode(lpBytes));
            }
            if (lpStatus == 401 || lpStatus == 403) {
              throw const XiaomiAuthException(
                XiaomiAuthErrorKind.accessDenied,
                'Xiaomi authorization was denied.',
              );
            }
          } on TimeoutException {
            continue;
          } on HttpException {
            if (_cancelled) {
              throw const XiaomiAuthException(
                XiaomiAuthErrorKind.cancelled,
                'Xiaomi sign-in was cancelled.',
              );
            }
            await Future<void>.delayed(const Duration(milliseconds: 400));
            continue;
          } on SocketException {
            if (_cancelled) {
              throw const XiaomiAuthException(
                XiaomiAuthErrorKind.cancelled,
                'Xiaomi sign-in was cancelled.',
              );
            }
            await Future<void>.delayed(const Duration(milliseconds: 600));
            continue;
          } finally {
            try {
              pollClient.close(force: true);
            } catch (_) {}
          }
        }
        return null;
      }

      final pollFuture = pollForConfirmation();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      try {
        await launchBrowser(loginUri);
      } catch (_) {
        _cancelled = true;
        try {
          await pollFuture;
        } catch (_) {}
        rethrow;
      }
      final lpJson = await pollFuture;
      if (_cancelled) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.cancelled,
          'Xiaomi sign-in was cancelled.',
        );
      }
      if (lpJson == null) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.expired,
          'Xiaomi sign-in timed out. Tap Continue in browser to try again.',
        );
      }

      userId = lpJson['userId']?.toString();
      ssecurity = lpJson['ssecurity']?.toString();
      final location = lpJson['location']?.toString();
      if (userId == null ||
          userId.isEmpty ||
          ssecurity == null ||
          ssecurity.isEmpty ||
          location == null ||
          location.isEmpty) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.accessDenied,
          'Xiaomi sign-in did not complete.',
        );
      }

      onStage?.call('Completing Xiaomi session…');
      unawaited(_returnToApp());
      final (stsStatus, _) = await _withNetworkRetry(
        'session',
        (c) => _getWithCookies(
          c,
          Uri.parse(location),
          jar,
          timeout: const Duration(seconds: 15),
          headers: {
            HttpHeaders.userAgentHeader: agent,
            HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
          },
        ),
      );
      serviceToken = jar['serviceToken'];
      if (stsStatus != 200 || serviceToken == null || serviceToken.isEmpty) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.accessDenied,
          'Could not obtain Xiaomi session token.',
        );
      }

      onStage?.call('Finding your Scooter 4 Pro (2nd Gen)…');
      final found = await _discoverCompatibleScooters(
        agent: agent,
        deviceId: clientDeviceId,
        userId: userId,
        ssecurity: ssecurity,
        serviceToken: serviceToken,
      );
      if (found.isEmpty) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.noCompatibleScooters,
          'No Xiaomi Electric Scooter 4 Pro (2nd Gen) found on this Xiaomi account.',
        );
      }
      return found;
    } on XiaomiAuthException {
      rethrow;
    } on SocketException {
      if (_cancelled) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.cancelled,
          'Xiaomi sign-in was cancelled.',
        );
      }
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.network,
        'No internet connection. Check your network and try again.',
      );
    } on HttpException {
      if (_cancelled) {
        throw const XiaomiAuthException(
          XiaomiAuthErrorKind.cancelled,
          'Xiaomi sign-in was cancelled.',
        );
      }
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.network,
        'Network error while contacting Xiaomi.',
      );
    } on TimeoutException {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.expired,
        'Xiaomi sign-in timed out. Please try again.',
      );
    } finally {
      userId = null;
      ssecurity = null;
      serviceToken = null;
      jar.clear();
      final active = _activeClient;
      _activeClient = null;
      try {
        active?.close(force: true);
      } catch (_) {}
      await _setNativeKeepAlive(false);
    }
  }

  String _apiBase(String country) =>
      'https://${country == 'cn' ? '' : '$country.'}api.io.mi.com/app';

  Future<Map<String, Object?>?> _postEncrypted(
    HttpClient client, {
    required String url,
    required String dataJson,
    required String agent,
    required String deviceId,
    required String userId,
    required String ssecurity,
    required String serviceToken,
  }) async {
    if (_cancelled) {
      throw const XiaomiAuthException(
        XiaomiAuthErrorKind.cancelled,
        'Xiaomi sign-in was cancelled.',
      );
    }
    final nonce = MiCloudCrypto.generateNonce(
      DateTime.now().millisecondsSinceEpoch,
    );
    final encParams = MiCloudCrypto.buildEncryptedParams(
      url: url,
      method: 'POST',
      ssecurityB64: ssecurity,
      nonceB64: nonce,
      params: {'data': dataJson},
    );
    final uri = Uri.parse(url).replace(queryParameters: encParams);
    final req = await client.postUrl(uri).timeout(const Duration(seconds: 15));
    req.headers
      ..set(HttpHeaders.acceptEncodingHeader, 'identity')
      ..set(HttpHeaders.userAgentHeader, agent)
      ..set(HttpHeaders.contentTypeHeader, 'application/x-www-form-urlencoded')
      ..set('x-xiaomi-protocal-flag-cli', 'PROTOCAL-HTTP2')
      ..set('MIOT-ENCRYPT-ALGORITHM', 'ENCRYPT-RC4')
      ..set(
        HttpHeaders.cookieHeader,
        'userId=$userId; yetAnotherServiceToken=$serviceToken; '
        'serviceToken=$serviceToken; sdkVersion=accountsdk-18.8.15; '
        'deviceId=$deviceId; locale=en_GB; timezone=GMT+02:00; '
        'is_daylight=1; dst_offset=3600000; channel=MI_APP_STORE',
      );
    req.contentLength = 0;
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final body = await resp
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200 || body.trim().isEmpty) return null;
    final sn = MiCloudCrypto.signedNonce(nonce, ssecurity);
    final decrypted = MiCloudCrypto.decryptRc4(sn, body);
    final decoded = jsonDecode(decrypted);
    return decoded is Map ? Map<String, Object?>.from(decoded) : null;
  }

  Future<OwnedScooter> _hydrateScooterKey({
    required String country,
    required String base,
    required Map<Object?, Object?> rawDev,
    required String agent,
    required String deviceId,
    required String userId,
    required String ssecurity,
    required String serviceToken,
  }) async {
    final did = rawDev['did']?.toString().trim() ?? '';
    final model = rawDev['model']?.toString().trim() ?? supportedScooterModel;
    final name = rawDev['name']?.toString().trim();
    final mac = normalizeMac(
      (rawDev['mac'] ??
              rawDev['bt_mac'] ??
              rawDev['bleMac'] ??
              rawDev['bt_mac_str'])
          ?.toString(),
    );
    String? keyHex;
    KeyFormat? keyFormat;

    // Some device_list payloads embed prop.s_auth_config or ble key metadata,
    // while /share/askbluetoothkey is the authoritative owner BLE key endpoint.
    final keyResp = await _withNetworkRetry(
      'key-$country',
      (c) => _postEncrypted(
        c,
        url: '$base/share/askbluetoothkey',
        dataJson: jsonEncode({'type': 'own', 'did': did, 'keyid': 0}),
        agent: agent,
        deviceId: deviceId,
        userId: userId,
        ssecurity: ssecurity,
        serviceToken: serviceToken,
      ),
    );
    if (keyResp != null && (keyResp['code'] ?? 0) == 0) {
      final kRes = keyResp['result'];
      if (kRes is Map) {
        final rawKey = kRes['key']?.toString().trim();
        final enc = kRes['encrypt_type'] is int
            ? kRes['encrypt_type'] as int
            : int.tryParse(kRes['encrypt_type']?.toString() ?? '0');
        if (rawKey != null && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(rawKey)) {
          keyHex = rawKey;
          keyFormat = KeyFormat.fromEncryptType(enc ?? 0);
        }
      }
    }
    return OwnedScooter(
      did: did,
      name: (name != null && name.isNotEmpty)
          ? name
          : 'Xiaomi Scooter 4 Pro (2nd Gen)',
      model: model,
      mac: mac,
      keyHex: keyHex,
      keyFormat: keyFormat,
    );
  }

  Future<List<OwnedScooter>> _discoverInRegion({
    required String country,
    required String agent,
    required String deviceId,
    required String userId,
    required String ssecurity,
    required String serviceToken,
  }) async {
    final base = _apiBase(country);
    final rawCandidates = <String, Map<Object?, Object?>>{};

    void collectDevices(Object? rawList) {
      if (rawList is! List) return;
      for (final item in rawList) {
        if (item is! Map) continue;
        final model = item['model']?.toString().trim() ?? '';
        final did = item['did']?.toString().trim() ?? '';
        if (model == supportedScooterModel && did.isNotEmpty) {
          rawCandidates.putIfAbsent(did, () => item);
        }
      }
    }

    // 1. Direct /home/device_list covers scooters bound via QR even when not
    // placed in a named Xiaomi Home room.
    try {
      final directResp = await _withNetworkRetry(
        'devlist-$country',
        (c) => _postEncrypted(
          c,
          url: '$base/home/device_list',
          dataJson: '{"getVirtualModel":true,"getHuamiDevices":1,"get_split_device":false,"support_smart_home":true}',
          agent: agent,
          deviceId: deviceId,
          userId: userId,
          ssecurity: ssecurity,
          serviceToken: serviceToken,
        ),
      );
      if (directResp != null && (directResp['code'] ?? 0) == 0) {
        final dRes = directResp['result'];
        if (dRes is Map) {
          collectDevices(
            dRes['list'] ?? dRes['device_info'] ?? dRes['devices'],
          );
        }
      }
    } catch (_) {
      /* Continue to homeroom query */
    }

    // 2. /v2/homeroom/gethome + /v2/home/home_device_list covers multi-home
    // and room-organized devices.
    try {
      final homesResp = await _withNetworkRetry(
        'homes-$country',
        (c) => _postEncrypted(
          c,
          url: '$base/v2/homeroom/gethome',
          dataJson: '{"fg":true,"fetch_share":true,"fetch_share_dev":true,"limit":300,"app_ver":7}',
          agent: agent,
          deviceId: deviceId,
          userId: userId,
          ssecurity: ssecurity,
          serviceToken: serviceToken,
        ),
      );
      if (homesResp != null && (homesResp['code'] ?? 0) == 0) {
        final hResult = homesResp['result'];
        final homelist = hResult is Map
            ? (hResult['homelist'] ?? hResult['homeList'])
            : null;
        if (homelist is List) {
          for (final rawHome in homelist) {
            if (rawHome is! Map) continue;
            final homeIdStr = (rawHome['id'] ?? rawHome['home_id'])?.toString();
            final homeIdInt = homeIdStr == null
                ? null
                : int.tryParse(homeIdStr);
            final ownerStr = (rawHome['uid']?.toString() ?? userId);
            final ownerInt = int.tryParse(ownerStr);
            if (homeIdInt == null || ownerInt == null) continue;

            final devResp = await _withNetworkRetry(
              'devices-$country',
              (c) => _postEncrypted(
                c,
                url: '$base/v2/home/home_device_list',
                dataJson: jsonEncode({
                  'home_owner': ownerInt,
                  'home_id': homeIdInt,
                  'limit': 200,
                  'get_split_device': true,
                  'support_smart_home': true,
                }),
                agent: agent,
                deviceId: deviceId,
                userId: userId,
                ssecurity: ssecurity,
                serviceToken: serviceToken,
              ),
            );
            if (devResp != null && (devResp['code'] ?? 0) == 0) {
              final dResult = devResp['result'];
              if (dResult is Map) {
                collectDevices(
                  dResult['device_info'] ??
                      dResult['list'] ??
                      dResult['devices'],
                );
              }
            }
          }
        }
      }
    } catch (_) {
      /* Region unavailable or empty */
    }

    final scooters = <OwnedScooter>[];
    for (final rawDev in rawCandidates.values) {
      scooters.add(
        await _hydrateScooterKey(
          country: country,
          base: base,
          rawDev: rawDev,
          agent: agent,
          deviceId: deviceId,
          userId: userId,
          ssecurity: ssecurity,
          serviceToken: serviceToken,
        ),
      );
    }
    return scooters;
  }

  Future<List<OwnedScooter>> _discoverCompatibleScooters({
    required String agent,
    required String deviceId,
    required String userId,
    required String ssecurity,
    required String serviceToken,
  }) async {
    final scooters = <OwnedScooter>[];
    final seenDid = <String>{};

    // Query primary shards concurrently in batches of 4 so regional lookup
    // completes within ~1-2 seconds instead of sequential timeouts.
    for (var offset = 0; offset < _servers.length; offset += 4) {
      final slice = _servers.sublist(offset, min(offset + 4, _servers.length));
      final results = await Future.wait([
        for (final country in slice)
          _discoverInRegion(
            country: country,
            agent: agent,
            deviceId: deviceId,
            userId: userId,
            ssecurity: ssecurity,
            serviceToken: serviceToken,
          ),
      ]);
      for (final regional in results) {
        for (final s in regional) {
          if (seenDid.add(s.did)) {
            scooters.add(s);
          }
        }
      }
      if (scooters.isNotEmpty) break;
    }
    return scooters;
  }
}
