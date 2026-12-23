// Owner-authenticated client for xiaomi.scooter.t2336.
// Adapted from mehesbalazs/xiaomi-scooter-4-pro-2 (see docs/REFERENCE-LICENSE.txt).
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, debugPrint;
import 'package:pointycastle/export.dart';

// Opt-in diagnostic builds record timings and scan counts, never identifiers or frames.
void bleTiming(String event) {
  if (const bool.fromEnvironment('BLE_TIMINGS')) debugPrint('SKtiming $event');
}

class Trouble implements Exception {
  final String message;
  const Trouble(this.message);
  @override
  String toString() => message;
}

class LinkLost extends Trouble {
  const LinkLost() : super('Connection lost. Move closer and refresh.');
}

class AuthRejectedTrouble extends Trouble {
  const AuthRejectedTrouble(super.message);
}

void require(bool condition) {
  if (!condition) {
    throw const Trouble('Unexpected reply. Check the scooter model and retry.');
  }
}

Uint8List bytes(List<int> data) => Uint8List.fromList(data);
Uint8List hexBytes(String s) => bytes([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);
int word(List<int> v, [int at = 0]) {
  require(at >= 0 && v.length >= at + 2);
  return v[at] | (v[at + 1] << 8);
}

List<int> le(int n) => [n & 255, (n >> 8) & 255];

/// Explicit protection format of the 32-byte owner BLE key (`encrypt_type`).
///
/// - [plain] (`encrypt_type == 0`): raw 32-byte LTMK issued when no device
///   passcode is set in Xiaomi Home. No PIN decryption is performed.
/// - [pinEncrypted] (`encrypt_type == 1`): AES-128-CBC-encrypted LTMK protected
///   by `MD5(pin)` when a device passcode is enabled in Xiaomi Home.
enum KeyFormat {
  plain(0),
  pinEncrypted(1);

  final int encryptType;
  const KeyFormat(this.encryptType);

  static KeyFormat? fromEncryptType(Object? value) => switch (value) {
    0 => KeyFormat.plain,
    1 => KeyFormat.pinEncrypted,
    _ => null,
  };
}

class OwnerKey {
  static final _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');
  static final _digits = RegExp(r'^[0-9]{1,16}$');

  final String encrypted, pin;
  final KeyFormat format;

  const OwnerKey(
    this.encrypted,
    this.pin, {
    this.format = KeyFormat.pinEncrypted,
  });

  const OwnerKey.plain(String keyHex)
    : encrypted = keyHex,
      pin = '',
      format = KeyFormat.plain;

  const OwnerKey.pinProtected(String encryptedHex, this.pin)
    : encrypted = encryptedHex,
      format = KeyFormat.pinEncrypted;

  bool get valid =>
      _hex64.hasMatch(encrypted) &&
      switch (format) {
        KeyFormat.plain => pin.isEmpty,
        KeyFormat.pinEncrypted => _digits.hasMatch(pin),
      };

  // These parameters are fixed by the scooter's on-device protocol.
  Uint8List open() {
    if (!valid) {
      throw Trouble(switch (format) {
        KeyFormat.plain =>
          'Enter a 64-character BLE key without a PIN for unencrypted keys.',
        KeyFormat.pinEncrypted =>
          'Enter the scooter PIN and a 64-character encrypted BLE key.',
      });
    }
    final input = hexBytes(encrypted);
    if (format == KeyFormat.plain) {
      return input;
    }
    final aes = CBCBlockCipher(AESEngine())
      ..init(
        false,
        ParametersWithIV(
          KeyParameter(MD5Digest().process(utf8.encode(pin))),
          hexBytes('7aa4c68c590d4031b980d98b41023800'),
        ),
      );
    final output = Uint8List(32);
    for (final i in [0, 16]) {
      aes.processBlock(input, i, output, i);
    }
    return output;
  }

  @override
  String toString() => 'OwnerKey(encryptType=${format.encryptType}, redacted)';
}

Uint8List crcLe(List<int> data) {
  var n = 0xffffffff;
  for (final b in data) {
    n ^= b;
    for (int i = 0; i < 8; i++) {
      n = (n >> 1) ^ ((n & 1) == 1 ? 0xedb88320 : 0);
    }
  }
  n ^= 0xffffffff;
  return bytes([...le(n), ...le(n >> 16)]);
}

Uint8List ccm(bool encrypt, Uint8List key, List<int> nonce, List<int> input) {
  final cipher = CCMBlockCipher(AESEngine())
    ..init(
      encrypt,
      AEADParameters(KeyParameter(key), 32, bytes(nonce), Uint8List(0)),
    );
  return cipher.process(bytes(input));
}

class Exchange {
  static final domain = ECDomainParameters('prime256v1');
  final ECPrivateKey privateKey;
  final Uint8List publicKey;
  Exchange._(this.privateKey, this.publicKey);
  factory Exchange.create() {
    final rng = Random.secure();
    final random = FortunaRandom()
      ..seed(KeyParameter(bytes(List.generate(32, (_) => rng.nextInt(256)))));
    final generator = ECKeyGenerator()
      ..init(ParametersWithRandom(ECKeyGeneratorParameters(domain), random));
    final pair = generator.generateKeyPair();
    return Exchange._(
      pair.privateKey,
      pair.publicKey.Q!.getEncoded(false).sublist(1),
    );
  }

  static Uint8List agree(ECPrivateKey secret, List<int> remote) {
    require(remote.length == 64);
    final curve = domain.curve;
    final p = curve.decodePoint([4, ...remote]);
    require(
      p != null &&
          !p.isInfinity &&
          listEquals(p.getEncoded(false), [4, ...remote]),
    );
    final x = p!.x!, y = p.y!;
    require(y.square() == (x.square() + curve.a!) * x + curve.b!);
    final agreement = ECDHBasicAgreement()..init(secret);
    final shared = agreement.calculateAgreement(ECPublicKey(p, domain));
    return hexBytes(shared.toRadixString(16).padLeft(64, '0'));
  }

  static Uint8List derive(List<int> ikm) {
    final kdf = HKDFKeyDerivator(SHA256Digest())
      ..init(
        HkdfParameters(
          bytes(ikm),
          64,
          utf8.encode('smartcfg-login-salt'),
          utf8.encode('smartcfg-login-info'),
        ),
      );
    final out = Uint8List(64);
    kdf.deriveKey(null, 0, out, 0);
    return out;
  }

  SessionKeys finish(List<int> remote, OwnerKey owner) =>
      SessionKeys(derive([...agree(privateKey, remote), ...owner.open()]));
}

class SessionKeys {
  final Uint8List _material;
  SessionKeys(this._material);
  Uint8List proof(List<int> peer) => ccm(
    true,
    _material.sublist(16, 32),
    List.generate(12, (i) => 16 + i),
    crcLe(peer),
  );
  Uint8List seal(int counter, List<int> frame) {
    require(counter >= 0 && counter <= 65535);
    return bytes([
      ...le(counter),
      ...ccm(true, _material.sublist(16, 32), [
        ..._material.sublist(36, 40),
        0,
        0,
        0,
        0,
        ...le(counter),
        0,
        0,
      ], frame),
    ]);
  }

  Uint8List unseal(List<int> packet) {
    require(packet.length >= 6);
    return ccm(false, _material.sublist(0, 16), [
      ..._material.sublist(32, 36),
      0,
      0,
      0,
      0,
      ...packet.take(2),
      0,
      0,
    ], packet.sublist(2));
  }
}

enum Field {
  lock(2, 2),
  riding(2, 7),
  battery(1, 2),
  voltage(1, 4),
  current(1, 5),
  power(1, 6),
  range(1, 7),
  charging(3, 10),
  cycles(3, 11),
  health(3, 12),
  total(2, 6);

  final int service, property;
  const Field(this.service, this.property);
  List<int> get descriptor => [service, ...le(property)];
  List<int> get request => requestFor();
  List<int> requestFor({int tid = 1}) => [
    9,
    32,
    ...le(tid),
    2,
    1,
    ...descriptor,
  ];
  static List<int> setLock(bool on, {int tid = 1}) => [
    12,
    32,
    ...le(tid),
    0,
    1,
    ...lock.descriptor,
    1,
    0,
    on ? 1 : 0,
  ];

  bool matchesReply(List<int> f, {bool write = false, int? tid}) =>
      f.length >= 11 &&
      word(f) == (0x2000 | f.length) &&
      (tid == null || word(f, 2) == tid) &&
      f[4] == (write ? 1 : 3) &&
      f[5] == 1 &&
      f[6] == service &&
      word(f, 7) == property;

  List<int>? parse(List<int> f, {bool write = false, int? tid = 1}) {
    require(matchesReply(f, write: write, tid: tid));
    if (word(f, 9) != 0) {
      if (write) {
        throw const Trouble(
          'The scooter refused the change. Refresh its status.',
        );
      }
      return null;
    }
    if (write) return [];
    require(f.length >= 13 && (word(f, 11) & 4095) == f.length - 13);
    return f.sublist(13);
  }
}

/// Consume SPEC notifications as they arrive, even between transactions.
/// The scooter waits for ready/done on unsolicited changes as well as replies.
/// Only whole messages enter the read queue, so draining stale replies cannot
/// discard a partial frame or strand the sender waiting for an ACK.
class SpecInbox {
  final _parts = <int, List<int>>{};
  int _count = 0;

  List<int>? accept(List<int> packet, void Function(List<int>) acknowledge) {
    if (packet.length < 3) return null;
    final seq = word(packet);
    if (seq == 0) {
      if (packet[2] != 0) return packet;
      require(packet.length >= 5);
      final n = packet.length == 5 ? packet[4] : word(packet, 4);
      require(n > 0 && n <= 32);
      _count = n;
      _parts.clear();
      acknowledge(Session.ready);
      return null;
    }
    if (_count == 0) return null;
    require(seq <= _count && packet.length <= Session._maxPacketBytes);
    _parts[seq] = packet.sublist(2);
    if (_parts.length != _count) return null;
    final complete = [1, 0, for (int i = 1; i <= _count; i++) ..._parts[i]!];
    _count = 0;
    _parts.clear();
    acknowledge(Session.done);
    return complete;
  }
}

abstract interface class Link {
  Future<void> send(int channel, List<int> frame);

  /// SPEC receives control frames or complete messages from [SpecInbox].
  Future<List<int>> receive(int channel, Duration timeout);
  void drain(int channel);
  Future<void> close();
}

class Session {
  final Link link;
  final Future<void> Function(Duration) delay;
  Session(this.link, {this.delay = Future<void>.delayed});
  late SessionKeys _keys;
  int _counter = 0;
  int _tid = 0;
  static const control = 0x10, login = 0x16, tx = 0x1a, rx = 0x1b, mcu = 0x1c;
  static const ready = [0, 0, 1, 1], done = [0, 0, 1, 0];
  static const _specChunk = 18;
  static const _maxPacketBytes = 246;

  int _nextTid() {
    _tid = (_tid % 0xffff) + 1;
    return _tid;
  }

  Future<List<int>> _next() async {
    for (var i = 0; i < 6; i++) {
      final v = await link.receive(login, const Duration(seconds: 6));
      if (!(v.length >= 3 && word(v) == 0 && v[2] == 4)) return v;
    }
    throw const Trouble('Login timed out. Please try again.');
  }

  Future<void> _sendParcel(
    int type,
    List<int> data, {
    int chunkSize = _specChunk,
  }) async {
    require(chunkSize > 0 && chunkSize <= 242);
    final count = (data.length + chunkSize - 1) ~/ chunkSize;
    await link.send(login, [0, 0, 0, type, ...le(count)]);
    require(listEquals(await _next(), ready));
    for (var i = 0; i < count; i++) {
      await link.send(login, [
        ...le(i + 1),
        ...data.skip(chunkSize * i).take(chunkSize),
      ]);
      if (count > 1) await delay(const Duration(milliseconds: 20));
    }
    final deadline = Stopwatch()..start();
    while (deadline.elapsedMilliseconds < 6000) {
      final ack = await _next();
      if (listEquals(ack, done)) return;
      if (ack.length >= 6 &&
          word(ack) == 0 &&
          ack[2] == 1 &&
          ack[3] == 5 &&
          ack.length.isEven) {
        for (var j = 4; j < ack.length; j += 2) {
          final seq = word(ack, j);
          require(seq >= 1 && seq <= count);
          await link.send(login, [
            ...le(seq),
            ...data.skip(chunkSize * (seq - 1)).take(chunkSize),
          ]);
          await delay(const Duration(milliseconds: 20));
        }
        continue;
      }
      require(false);
    }
    throw const Trouble('Login timed out. Please try again.');
  }

  Future<void> authenticate(OwnerKey owner) async {
    if (!owner.valid) {
      owner.open();
    }
    await link.send(control, [0xa4]);
    final hello = await link.receive(login, const Duration(seconds: 5));
    require(hello.length >= 6 && word(hello) == 0 && hello[2] == 4);
    final loginChunk = hello[5] > 20 && hello[5] <= 244
        ? hello[5] - 2
        : _specChunk;
    await link.send(login, [0, 0, 5, ...hello.sublist(3, 6)]);
    await delay(const Duration(milliseconds: 600));
    link.drain(login);
    link.drain(control);
    final exchange = Exchange.create();
    await link.send(control, [32, 0, 0, 0]);
    await delay(const Duration(milliseconds: 200));
    await _sendParcel(3, exchange.publicKey, chunkSize: loginChunk);
    final h = await _next();
    require(h.length >= 6 && word(h) == 0 && h[2] == 0 && h[3] == 3);
    final expectedParts = word(h, 4);
    require(expectedParts >= 1 && expectedParts <= 16);
    await link.send(login, ready);
    final remoteParts = <int, List<int>>{};
    while (remoteParts.length < expectedParts) {
      final part = await _next();
      final seq = word(part);
      require(
        seq >= 1 &&
            seq <= expectedParts &&
            part.length > 2 &&
            part.length <= _maxPacketBytes,
      );
      remoteParts[seq] = part.sublist(2);
    }
    final remote = <int>[
      for (var seq = 1; seq <= expectedParts; seq++) ...remoteParts[seq]!,
    ];
    require(remote.length == 64);
    await link.send(login, done);
    _keys = exchange.finish(remote, owner);
    await _sendParcel(5, _keys.proof(remote), chunkSize: loginChunk);
    final reply = await link.receive(control, const Duration(seconds: 8));
    if (reply.isEmpty || reply.first != 0x21) {
      final rejected =
          reply.isNotEmpty && (reply.first == 0x22 || reply.first == 0x23);
      if (rejected) {
        throw AuthRejectedTrouble(switch (owner.format) {
          KeyFormat.plain => 'Login refused. Confirm that no scooter passcode is set in Xiaomi Home and that your BLE key is current.',
          KeyFormat.pinEncrypted => 'Login refused. Check your PIN, encrypted key and selected scooter.',
        });
      }
      throw const Trouble(
        'Login failed. Move closer, close Xiaomi Home and retry.',
      );
    }
    for (final i in [0, 1]) {
      await link.send(mcu, [i, 0]);
      try {
        await link.receive(mcu, const Duration(seconds: 3));
      } on TimeoutException {
        /* optional controller info */
      }
    }
    link.drain(rx);
  }

  Future<List<int>> _transfer(
    List<int> frame, {
    required bool Function(List<int>) accept,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final data = _keys.seal(_counter++, frame);
    final chunks = (data.length + _specChunk - 1) ~/ _specChunk;
    link.drain(rx);
    await link.send(tx, [0, 0, 0, 0, ...le(chunks)]);
    final timer = Stopwatch()..start();
    var sent = false;
    Future<void> sendChunk(int seq) async {
      require(seq > 0 && seq <= chunks);
      await link.send(tx, [
        ...le(seq),
        ...data.skip(_specChunk * (seq - 1)).take(_specChunk),
      ]);
      if (seq < chunks) await delay(const Duration(milliseconds: 30));
    }

    while (timer.elapsed < timeout) {
      final remaining = timeout - timer.elapsed;
      if (remaining <= Duration.zero) break;
      final msg = await link.receive(rx, remaining);
      if (msg.length < 3) continue;
      final seq = word(msg);
      if (seq == 0) {
        if (msg[2] == 1 && msg.length >= 4 && msg[3] == 1 && !sent) {
          sent = true;
          for (int i = 1; i <= chunks; i++) {
            await sendChunk(i);
          }
        } else if (msg[2] == 1 && msg.length >= 6 && msg[3] == 5 && sent) {
          require(msg.length.isEven && msg.length <= _maxPacketBytes);
          for (int i = 4; i < msg.length; i += 2) {
            await sendChunk(word(msg, i));
          }
        }
        continue;
      }
      if (!sent || seq != 1) continue;
      final plain = _keys.unseal(msg.sublist(2));
      if (accept(plain)) return plain;
      // Ignore unsolicited property reports and stale transaction IDs.
    }
    throw TimeoutException('No response');
  }

  /// Reads a single property with at most one retry on timeout.
  Future<List<int>?> read(Field f) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final tid = _nextTid();
      final elapsed = Stopwatch()..start();
      try {
        final reply = await _transfer(
          f.requestFor(tid: tid),
          timeout: const Duration(milliseconds: 1100),
          accept: (plain) => f.matchesReply(plain, tid: tid),
        );
        bleTiming('read ${f.name} ${elapsed.elapsedMilliseconds}ms');
        return f.parse(reply, tid: tid);
      } on TimeoutException {
        bleTiming('timeout ${f.name} ${elapsed.elapsedMilliseconds}ms');
        if (attempt == 1) rethrow;
        await delay(const Duration(milliseconds: 65));
      }
    }
    throw TimeoutException('No response');
  }

  /// Sends a motor lock command once. Never auto-retries state mutations.
  Future<void> setLocked(bool value) async {
    final tid = _nextTid();
    final reply = await _transfer(
      Field.setLock(value, tid: tid),
      accept: (plain) => Field.lock.matchesReply(plain, write: true, tid: tid),
    );
    Field.lock.parse(reply, write: true, tid: tid);
  }
}
