import 'dart:async';
import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/bluetooth.dart';
import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/scooter.dart';

// Hermetic peripheral fixture. Only accepts the configured owner. Never scans
// or contacts a real device. Verifies the full round trip through the controller.
final fixtureOwner = OwnerKey('ab' * 32, '003311');
final fixturePlainOwner = OwnerKey.plain('cd' * 32);

class Peripheral implements Link {
  Peripheral({OwnerKey? owner, this.dmtu = 18})
    : expectedOwner = owner ?? fixtureOwner;

  final OwnerKey expectedOwner;
  final int dmtu;
  final exchange = Exchange.create();
  final queues = <int, Queue<List<int>>>{};
  final pub = <int>[];
  late SessionKeys keys;
  bool closed = false,
      locked = false,
      riding = false,
      reject = false,
      injectUnsolicitedPush = false,
      dropFirstReadReply = false,
      dropWriteReply = false;
  int rejectCode = 0x22;
  int battery = 82;
  bool charging = true;
  int writes = 0, requests = 0, readTransfers = 0;

  final inbox = SpecInbox();
  final acks = <List<int>>[];
  void push(int ch, List<int> data) {
    final value = ch == Session.rx ? inbox.accept(data, acks.add) : data;
    if (value != null) queues.putIfAbsent(ch, Queue.new).add(value);
  }

  @override
  void drain(int ch) => queues[ch]?.clear();

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  Future<List<int>> receive(int ch, Duration timeout) async {
    if (queues[ch]?.isNotEmpty != true) {
      throw TimeoutException('No fixture reply');
    }
    return queues[ch]!.removeFirst();
  }

  SessionKeys _deviceSideKeys() {
    final m = Exchange.derive([
      ...Exchange.agree(exchange.privateKey, pub),
      ...expectedOwner.open(),
    ]);
    return SessionKeys(
      bytes([
        ...m.sublist(16, 32),
        ...m.sublist(0, 16),
        ...m.sublist(36, 40),
        ...m.sublist(32, 36),
      ]),
    );
  }

  void _enqueueSpecEncrypted(SessionKeys reversed, List<int> frame) {
    final response = reversed.seal(requests++, frame);
    final n = (response.length + 17) ~/ 18;
    push(Session.rx, [0, 0, 0, 0, n, 0]);
    // Deliver split messages out of order to test reassembly.
    for (int i = n - 1; i >= 0; i--) {
      push(Session.rx, [i + 1, 0, ...response.skip(i * 18).take(18)]);
    }
  }

  @override
  Future<void> send(int ch, List<int> data) async {
    if (closed) throw const LinkLost();
    if (ch == Session.control) {
      if (data.first == 164) {
        push(Session.login, [0, 0, 4, 0, 8, dmtu]);
      } else {
        expectSync(data, [32, 0, 0, 0]);
        push(Session.login, [0, 0, 4, 1, 8, dmtu]); // late management frame
      }
    } else if (ch == Session.login) {
      final seq = word(data);
      final chunk = dmtu > 20 ? dmtu - 2 : 18;
      final pubParts = (64 + chunk - 1) ~/ chunk;
      if (seq == 0) {
        if (data[2] == 0) {
          push(ch, Session.ready);
        } else if (data[2] == 1 && data[3] == 1) {
          for (int i = 0; i < pubParts; i++) {
            push(ch, [
              i + 1,
              0,
              ...exchange.publicKey.skip(i * chunk).take(chunk),
            ]);
          }
        }
      } else if (pub.length < 64) {
        pub.addAll(data.skip(2));
        if (pub.length == 64) {
          push(ch, Session.done);
          push(ch, [0, 0, 0, 3, pubParts, 0]);
          keys = exchange.finish(pub, expectedOwner);
        }
      } else {
        final okProof =
            !reject &&
            data.sublist(2).toString() ==
                keys.proof(exchange.publicKey).toString();
        push(ch, Session.done);
        push(Session.control, [okProof ? 0x21 : rejectCode]);
      }
    } else if (ch == Session.mcu) {
      push(ch, data);
    } else if (ch == Session.tx) {
      if (word(data) == 0) {
        expectSync(data, [0, 0, 0, 0, 1, 0]);
        push(Session.rx, Session.ready);
        return;
      }
      final reversed = _deviceSideKeys();
      final request = reversed.unseal(data.sublist(2));
      final tidBytes = request.sublist(2, 4);
      final write = request[4] == 0;
      final desc = request.sublist(6, 9);
      if (write) {
        expectSync(desc, Field.lock.descriptor);
        locked = request.last == 1;
        writes++;
        if (dropWriteReply) {
          return;
        }
      } else {
        readTransfers++;
        if (dropFirstReadReply) {
          dropFirstReadReply = false;
          return;
        }
      }
      if (injectUnsolicitedPush) {
        injectUnsolicitedPush = false;
        // Inject an unrelated push frame (stale tid=999, battery property)
        // ahead of the expected response to ensure the client ignores it.
        _enqueueSpecEncrypted(reversed, [
          14,
          32,
          231,
          3,
          3,
          1,
          1,
          2,
          0,
          0,
          0,
          1,
          0,
          99,
        ]);
      }
      final value = switch ((desc.first, desc[1])) {
        (2, 2) => [locked ? 1 : 0],
        (2, 7) => [riding ? 1 : 0],
        (1, 2) => [battery],
        (1, 4) => hexBytes('00409c45'),
        (1, 5) => hexBytes('0000c8c2'),
        (1, 6) => hexBytes('00007ac5'),
        (3, 10) => [charging ? 1 : 0],
        (3, 11) => [42],
        (3, 12) => [97],
        (1, 7) || (2, 6) => hexBytes('0010bd45'),
        _ => throw StateError('unexpected request'),
      };
      final frame = [
        write ? 11 : 13 + value.length,
        32,
        ...tidBytes,
        write ? 1 : 3,
        1,
        ...desc,
        0,
        0,
        if (!write) ...[value.length, 0, ...value],
      ];
      _enqueueSpecEncrypted(reversed, frame);
    }
  }
}

class FakeRadio extends Radio {
  FakeRadio({Peripheral? peripheral}) : peripheral = peripheral ?? Peripheral();

  final Peripheral peripheral;
  int scans = 0;
  String? lastExpectedId;
  String? lastTargetMac;

  @override
  Future<DiscoveredScooter> findScooter(ScanRequest request) async {
    scans++;
    lastExpectedId = request.expectedId;
    lastTargetMac = request.expectedMac;
    return const DiscoveredScooter(id: 'local-test-1234');
  }

  @override
  Future<Link> connect(String id) async => peripheral;
}

class MemoryVault extends Vault {
  String settings = '{}';
  @override
  Future<Preferences> preferences() async => Preferences.decode(settings);
  @override
  Future<void> savePreferences(Preferences value) async {
    settings = value.encode();
  }

  Profile? saved;
  @override
  Future<Profile?> read() async => saved;
  @override
  Future<void> save(Profile p) async {
    saved = p;
  }

  @override
  Future<void> delete() async {
    saved = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ACK an idle push even when a new transaction drains the queue mid-message',
    () {
      final p = Peripheral();
      p.push(Session.rx, [0, 0, 0, 0, 2, 0]);
      expect(p.acks, [Session.ready]);
      p.push(Session.rx, [2, 0, 8]);
      p.drain(Session.rx);
      p.push(Session.rx, [1, 0, 7]);
      expect(p.acks, [Session.ready, Session.done]);
      expect(p.queues[Session.rx]!.single, [1, 0, 7, 8]);
      p.drain(Session.rx);
      p.push(Session.rx, [0, 0, 0, 0, 1]);
      p.push(Session.rx, [1, 0, 9]);
      expect(p.acks, [
        Session.ready,
        Session.done,
        Session.ready,
        Session.done,
      ]);
      expect(p.queues[Session.rx]!.single, [1, 0, 9]);
      expect(
        () => p.push(Session.rx, [0, 0, 0, 0, 33, 0]),
        throwsA(isA<Trouble>()),
      );
    },
  );

  test(
    'two verified changes with idle pushes in between never need another scan',
    () async {
      final radio = FakeRadio();
      final d = Dashboard(radio: radio, vault: MemoryVault())
        ..select = (_) async => null;
      await d.start();
      await d.run(setup: fixtureOwner);
      final p = radio.peripheral;
      for (final desired in [true, false]) {
        await d.run(desired: desired);
        expect(d.data?.locked, desired);
        final acks = p.acks.length;
        p._enqueueSpecEncrypted(p._deviceSideKeys(), [
          14,
          32,
          0,
          0,
          3,
          1,
          1,
          2,
          0,
          0,
          0,
          1,
          0,
          82,
        ]);
        expect(p.acks.skip(acks), [Session.ready, Session.done]);
      }
      expect(radio.scans, 1);
      expect(p.writes, 2);
      await d.release();
    },
  );

  test('pairing is read only, consecutive lock/unlock reuse same foreground session, blocks duplicate taps and closes on background', () async {
    final radio = FakeRadio(), vault = MemoryVault();
    final d = Dashboard(radio: radio, vault: vault)..select = (_) async => null;
    await d.start();
    await d.run(setup: fixtureOwner);
    expect(d.error, isNull);
    expect(d.data, (locked: false, battery: 82, range: 60.5, total: 60.5));
    expect(vault.saved?.id, 'local-test-1234');
    expect(radio.peripheral.writes, 0);

    // First action + duplicate tap while busy: only one write, same BLE session.
    await Future.wait([d.run(desired: true), d.run(desired: false)]);
    expect(d.error, isNull);
    expect(d.data?.locked, true);
    expect(radio.scans, 1);
    expect(radio.peripheral.writes, 1);
    expect(radio.peripheral.closed, false);

    // Follow-up unlock reuses the warm session without re-scanning.
    await d.run(desired: false);
    expect(d.error, isNull);
    expect(d.data?.locked, false);
    expect(radio.scans, 1);
    expect(radio.peripheral.writes, 2);
    expect(radio.peripheral.closed, false);

    // Explicit release also cancels the pending background timer.
    d.background();
    await d.release();
    expect(radio.peripheral.closed, true);

    await d.forget();
    expect(vault.saved, isNull);
    expect(d.data, isNull);
  });

  testWidgets(
    'a lost BLE link on quick return reconnects exactly once with no writes',
    (tester) async {
      final first = Peripheral();
      final second = Peripheral()..locked = true;
      var connects = 0;
      final d = Dashboard(
        radio: _TwoStepRadio(onConnect: () => connects++ == 0 ? first : second),
        vault: MemoryVault(),
      )..select = (_) async => null;
      await d.start();
      final setup = d.run(setup: fixtureOwner);
      await tester.pump(const Duration(seconds: 5));
      await setup;
      d.background();
      await first.close();
      await tester.pump(const Duration(seconds: 1));
      d.resume();
      final check = d.checkOnResume();
      final manual = d.reconnect();
      await tester.pump(const Duration(seconds: 5));
      await Future.wait([check, manual]);
      expect(connects, 2);
      expect(d.error, isNull);
      expect(d.data?.locked, isTrue);
      expect(first.writes + second.writes, 0);
      await d.release();
    },
  );

  test(
    'reconnects automatically if warm session drops before motor write',
    () async {
      var first = Peripheral(owner: fixturePlainOwner);
      final second = Peripheral(owner: fixturePlainOwner);
      var connects = 0;
      final radio = _TwoStepRadio(
        onConnect: () => connects++ == 0 ? first : second,
      );
      final vault = MemoryVault();
      final d = Dashboard(radio: radio, vault: vault)
        ..select = (_) async => null;
      await d.start();
      await d.run(setup: fixturePlainOwner);
      expect(connects, 1);
      expect(first.closed, false);

      // Simulate scooter dropping the warm BLE link before the user taps Lock.
      await first.close();
      await d.run(desired: true);
      expect(d.error, isNull);
      expect(d.data?.locked, true);
      expect(connects, 2);
      expect(second.writes, 1);
      await d.release();
    },
  );

  test('plain LTMK (encrypt_type 0) authenticates without PIN, supports MTU 242 single-frame pubkey and saves MAC', () async {
    final peripheral = Peripheral(owner: fixturePlainOwner, dmtu: 242);
    final radio = FakeRadio(peripheral: peripheral), vault = MemoryVault();
    final d = Dashboard(radio: radio, vault: vault)..select = (_) async => null;
    await d.start();
    await d.run(
      setup: fixturePlainOwner,
      setupMac: '2c:19:5c:aa:bb:cc',
      setupName: 'My 4 Pro',
    );
    expect(d.error, isNull);
    expect(d.data?.locked, false);
    expect(radio.lastTargetMac, '2C:19:5C:AA:BB:CC');
    expect(vault.saved?.key.format, KeyFormat.plain);
    expect(vault.saved?.mac, '2C:19:5C:AA:BB:CC');
    expect(vault.saved?.name, 'My 4 Pro');
    expect(peripheral.writes, 0);
    await d.release();
    expect(peripheral.closed, true);
  });

  test('rejected login (0x22 / 0x23) never saves credentials or sends a motor command', () async {
    final radio = FakeRadio(), vault = MemoryVault();
    radio.peripheral
      ..reject = true
      ..rejectCode = 0x23;
    final d = Dashboard(radio: radio, vault: vault)..select = (_) async => null;
    await d.start();
    await d.run(setup: fixtureOwner);
    expect(d.error, contains('Login refused'));
    expect(vault.saved, isNull);
    expect(radio.peripheral.writes, 0);
    expect(radio.peripheral.closed, true);
  });

  test('session ignores unsolicited SPEC push frames, retries dropped read once, and never retries motor write', () async {
    final peripheral = Peripheral(owner: fixturePlainOwner)
      ..injectUnsolicitedPush = true
      ..dropFirstReadReply = true;
    final session = Session(peripheral, delay: (_) async {});
    await session.authenticate(fixturePlainOwner);

    // First read drops reply once, retries once, skips unsolicited push, and returns lock=0.
    final lockVal = await session.read(Field.lock);
    expect(lockVal, [0]);
    expect(peripheral.readTransfers, 2);

    // Motor write timeout must NEVER auto-retry.
    peripheral.dropWriteReply = true;
    await expectLater(
      session.setLocked(true),
      throwsA(isA<TimeoutException>()),
    );
    expect(peripheral.writes, 1);
  });
}

class _TwoStepRadio extends Radio {
  _TwoStepRadio({required this.onConnect});
  final Link Function() onConnect;

  @override
  Future<DiscoveredScooter> findScooter(ScanRequest request) async =>
      const DiscoveredScooter(id: 'local-test-1234');

  @override
  Future<Link> connect(String id) async => onConnect();
}
