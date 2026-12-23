import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';
import 'package:scooter_key/bluetooth.dart';
import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/scooter.dart';

// Public interoperability fixtures from the reference ios/verify/main.swift.
void main() {
  test('reference owner key, ECDH, checksum & HKDF', () {
    expect(
      OwnerKey('aa' * 32, '123456').open(),
      hexBytes(
        'bf30282d49bcb24ba98e25188ac551286f3e440bba1b58d0baa45639616dc382',
      ),
    );
    final peer = hexBytes(
      'd65a93977caa3d1b081852ff57a79e465f1660577304baead505dd3a48589cf350185e895372df6221ea3a137557e473fddb6755f05bd507c3c533fce9c91285',
    );
    final key = ECPrivateKey(
      BigInt.parse('11' * 32, radix: 16),
      Exchange.domain,
    );
    expect(
      Exchange.agree(key, peer),
      hexBytes(
        'ccfc261f58193c98ca4ad4a53bbac6f0ee29bc4d48438090446908622ca79af6',
      ),
    );
    expect(crcLe(peer), hexBytes('cda01fd0'));
    expect(
      Exchange.derive(hexBytes('00' * 32 + 'aa' * 32)),
      hexBytes(
        '648723741680d75cbf8414a177ba9de752676e58524cc505b37b1e27754641c07215fcc962afb9827b357e7ba0e2265e01315cb049e98a6dcee19f4db554e93c',
      ),
    );
  });

  test('explicit owner key formats (encrypt_type 0 and 1) & redaction', () {
    final plain = OwnerKey.plain('cd' * 32);
    expect(plain.format, KeyFormat.plain);
    expect(plain.valid, true);
    expect(plain.open(), hexBytes('cd' * 32));
    expect(plain.toString(), isNot(contains('cdcd')));

    // Empty PIN does NOT turn an encrypted key into a plain key.
    final missingPin = OwnerKey('cd' * 32, '');
    expect(missingPin.format, KeyFormat.pinEncrypted);
    expect(missingPin.valid, false);
    expect(() => missingPin.open(), throwsA(isA<Trouble>()));

    // Plain format rejects non-empty PIN to avoid silent format confusion.
    final plainWithPin = OwnerKey('cd' * 32, '1234', format: KeyFormat.plain);
    expect(plainWithPin.valid, false);
    expect(() => plainWithPin.open(), throwsA(isA<Trouble>()));

    final protected = OwnerKey.pinProtected('aa' * 32, '123456');
    expect(protected.valid, true);
    expect(protected.toString(), isNot(contains('123456')));

    expect(KeyFormat.fromEncryptType(0), KeyFormat.plain);
    expect(KeyFormat.fromEncryptType(1), KeyFormat.pinEncrypted);
    expect(KeyFormat.fromEncryptType(2), isNull);
    expect(KeyFormat.fromEncryptType('0'), isNull);
    expect(KeyFormat.fromEncryptType(null), isNull);
  });

  test('legacy and new Vault profiles round-trip safely', () {
    final legacyJson =
        '{"id":"aa:bb:cc:dd:ee:ff","key":"${'ab' * 32}","pin":"003311"}';
    final legacy = Vault.decodeProfile(legacyJson);
    expect(legacy.id, 'aa:bb:cc:dd:ee:ff');
    expect(legacy.mac, 'AA:BB:CC:DD:EE:FF');
    expect(legacy.key.format, KeyFormat.pinEncrypted);
    expect(legacy.key.pin, '003311');
    expect(legacy.toString(), isNot(contains('003311')));

    // Legacy profile without encrypt_type still requires a valid numeric PIN.
    expect(
      () => Vault.decodeProfile(
        '{"id":"aa:bb:cc:dd:ee:ff","key":"${'ab' * 32}","pin":""}',
      ),
      throwsA(isA<Trouble>()),
    );

    final plainProfile = Profile(
      'ios-peripheral-uuid',
      OwnerKey.plain('ef' * 32),
      mac: '2C:19:5C:10:20:30',
      name: 'Commuter 4 Pro',
    );
    final encoded = Vault.encodeProfile(plainProfile);
    final decoded = Vault.decodeProfile(encoded);
    expect(decoded.id, 'ios-peripheral-uuid');
    expect(decoded.mac, '2C:19:5C:10:20:30');
    expect(decoded.name, 'Commuter 4 Pro');
    expect(decoded.key.format, KeyFormat.plain);
    expect(decoded.key.open(), hexBytes('ef' * 32));

    expect(
      () => Vault.decodeProfile(
        '{"id":"x","key":"${'ef' * 32}","pin":"","encrypt_type":7}',
      ),
      throwsA(isA<Trouble>()),
    );
  });

  test('generated sessions agree', () {
    final app = Exchange.create(), device = Exchange.create();
    expect(
      Exchange.agree(app.privateKey, device.publicKey),
      Exchange.agree(device.privateKey, app.publicKey),
    );
  });

  test('reference authenticated transport, rejects damaged reply', () {
    final keys = SessionKeys(
      hexBytes(
        '00000000000000000000000000000000111111111111111111111111111111112233445566778899aabbccdd',
      ),
    );
    expect(
      keys.seal(3, hexBytes('092001000201010400')),
      hexBytes('030014eb18be7c5f6a3d4ff4ed286c'),
    );
    final rx = hexBytes('0700cdd78969f43d87ec1d521b1324378dbdab27');
    expect(keys.unseal(rx), hexBytes('1120010003010104000000049000'));
    rx.last ^= 1;
    expect(() => keys.unseal(rx), throwsA(anything));
  });

  test('model filter and MiBeacon MAC extraction check product ID', () {
    final s = Uuid.parse('fe95');
    expect(
      matchesModel({
        s: [0, 0, 61, 64],
      }),
      true,
    );
    expect(
      matchesModel({
        s.expanded: [0, 0, 61, 64],
      }),
      true,
    );
    expect(
      matchesModel({
        s: [0, 0, 61, 65],
      }),
      false,
    );
    expect(
      matchesModel({
        s: [0],
      }),
      false,
    );

    // Frame control 0x5510 includes MAC bit (0x0010), PID 0x403d.
    // Synthetic locally administered address, in reverse order on the wire.
    const address = '02:11:22:33:44:AB';
    const reversedAddress = [0xab, 0x44, 0x33, 0x22, 0x11, 0x02];
    final beacon = [0x10, 0x55, 0x3d, 0x40, 0x07, ...reversedAddress];
    expect(extractMiBeaconMac({s: beacon}), address);
    expect(
      extractMiBeaconMac({
        s: [0x00, 0x55, 0x3d, 0x40, 0x07, ...reversedAddress],
      }),
      isNull,
    );
    expect(normalizeMac('02-11-22-33-44-ab'), address);
    expect(normalizeMac('not-a-mac-uuid'), isNull);
  });

  test('requests and typed replies distinguish transaction IDs', () {
    expect(Field.setLock(true), hexBytes('0c2001000001020200010001'));
    expect(Field.setLock(false), hexBytes('0c2001000001020200010000'));
    expect(Field.battery.request, hexBytes('092001000201010200'));
    expect(Field.battery.requestFor(tid: 2), hexBytes('092002000201010200'));
    final b = hexBytes('0e20010003010102000000012064');
    expect(Field.battery.parse(b), [100]);
    expect(Field.battery.matchesReply(b, tid: 1), true);
    expect(Field.battery.matchesReply(b, tid: 2), false);
    expect(() => Field.lock.parse(b), throwsA(isA<Trouble>()));
    expect(distance(hexBytes('0010bd45')), 60.5);
    expect(distance([]), null);
  });

  test('owner input rejects missing or malformed fields', () {
    expect(OwnerKey('ab' * 32, '012345').valid, true);
    expect(OwnerKey('xy' * 32, '1234').valid, false);
    expect(OwnerKey('00' * 32, '').valid, false);
  });

  for (final state in [null, 1, 2]) {
    test('no change if ride flag = $state', () async {
      final device = FakeSession()..riding = state;
      await expectLater(
        applyLock(
          device,
          true,
          foreground: () => true,
          writing: () => fail('unexpected write'),
        ),
        throwsA(isA<Trouble>()),
      );
      expect(device.writes, 0);
    });
  }

  test('lock, idempotent lock, unlock', () async {
    final f = FakeSession();
    Future<bool> change(bool v) =>
        applyLock(f, v, foreground: () => true, writing: () {});
    expect(await change(true), true);
    expect(await change(true), true);
    expect(await change(false), false);
    expect(f.writes, 2);
  });

  test('no action if backgrounded', () async {
    final f = FakeSession();
    await expectLater(
      applyLock(f, true, foreground: () => false, writing: () {}),
      throwsA(isA<Trouble>()),
    );
    expect(f.writes, 0);
  });

  test('positive ack without state change is not success', () async {
    final f = FakeSession()..stuck = true;
    await expectLater(
      applyLock(f, true, foreground: () => true, writing: () {}),
      throwsA(isA<Trouble>()),
    );
    expect(f.writes, 1);
  });
}

class FakeSession implements Session {
  int? riding = 0;
  bool locked = false, stuck = false;
  int writes = 0;
  @override
  Future<List<int>?> read(Field f) async => f == Field.lock
      ? [locked ? 1 : 0]
      : riding == null
      ? null
      : [riding!];
  @override
  Future<void> setLocked(bool value) async {
    writes++;
    if (!stuck) locked = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
