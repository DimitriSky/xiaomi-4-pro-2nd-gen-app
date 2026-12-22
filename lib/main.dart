import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'art.dart';
import 'bluetooth.dart';
import 'feedback.dart';
import 'glass.dart';
import 'settings.dart';
import 'protocol.dart';
import 'scooter.dart';
import 'unlock_slider.dart';
import 'xiaomi_auth.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadGlass();
  runApp(ScooterApp(Dashboard()));
}

typedef SetupRequest = ({OwnerKey key, String? mac, String? name});

class ScooterApp extends StatelessWidget {
  final Dashboard controller;
  final XiaomiSignInDriver? authDriver;
  const ScooterApp(this.controller, {this.authDriver, super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ScooterKey',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: ink,
      colorScheme: ColorScheme.fromSeed(
        seedColor: lime,
        brightness: Brightness.dark,
        primary: lime,
        onPrimary: ink,
        surface: panel,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: panel,
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 64),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(21),
          ),
        ),
      ),
    ),
    home: Home(controller, authDriver: authDriver),
  );
}

class Home extends StatefulWidget {
  final Dashboard controller;
  final XiaomiSignInDriver? authDriver;
  const Home(this.controller, {this.authDriver, super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  Dashboard get d => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    d.select = (ids) => _showCandidatePicker([
      for (final id in ids) DiscoveredScooter(id: id, mac: normalizeMac(id)),
    ]);
    d.selectScooter = _showCandidatePicker;
    unawaited(d.start());
  }

  Future<String?> _showCandidatePicker(List<DiscoveredScooter> scooters) =>
      showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('Choose your 4 Pro'),
                subtitle: Text(
                  'Several matching scooters nearby. Select only your own scooter, or cancel and move away from others.',
                ),
              ),
              for (final s in scooters)
                ListTile(
                  leading: const Icon(Icons.electric_scooter),
                  title: Text(s.displayTitle),
                  subtitle: Text(s.signalLabel),
                  onTap: () => Navigator.pop(ctx, s.id),
                ),
            ],
          ),
        ),
      );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(d.release());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      d.background();
    }
    if (state == AppLifecycleState.resumed && !d.foreground) {
      d.resume();
      if (d.paired &&
          !d.busy &&
          (_settingsOpen || ModalRoute.of(context)?.isCurrent == true)) {
        unawaited(d.refresh(silent: true));
      }
    }
  }

  Future<void> openXiaomiSignIn() async {
    if (d.busy) return;
    await d.release();
    if (!mounted) return;
    final result = await Navigator.push<SetupRequest>(
      context,
      MaterialPageRoute(
        builder: (_) => XiaomiSignInScreen(
          d,
          driver: widget.authDriver ?? XiaomiCloudSignIn(),
        ),
      ),
    );
    if (result != null && mounted) {
      await d.run(
        setup: result.key,
        setupMac: result.mac,
        setupName: result.name,
      );
    }
  }

  bool _settingsOpen = false;
  Future<void> openSettings() async {
    _settingsOpen = true;
    final editKey = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => DashboardSettings(d)),
    );
    _settingsOpen = false;
    if (editKey == true && mounted) await openAdvancedSetup();
  }

  Future<void> openAdvancedSetup() async {
    if (d.busy) return;
    await d.release();
    if (!mounted) return;
    final result = await Navigator.push<SetupRequest>(
      context,
      MaterialPageRoute(builder: (_) => Setup(d)),
    );
    if (result != null && mounted) {
      await d.run(
        setup: result.key,
        setupMac: result.mac,
        setupName: result.name,
      );
    } else if (mounted && d.paired && d.foreground) {
      await d.run();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          if (d.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final connected = d.paired || d.demo;
          final data = d.data;
          final locked = data?.locked;
          final accent = locked == false ? const Color(0xffbcd6ff) : lime;
          final time = d.updated == null
              ? ''
              : TimeOfDay.fromDateTime(d.updated!).format(context);
          return LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxHeight < 700;
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 460,
                      minHeight: (box.maxHeight - 24).clamp(0, double.infinity),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const CustomPaint(
                              size: Size.square(36),
                              painter: Emblem(),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'ScooterKey',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 21,
                                  letterSpacing: -.9,
                                ),
                              ),
                            ),
                            if (d.demo)
                              TextButton(
                                onPressed: Tactile.button(d.preview),
                                child: const Text('Exit demo'),
                              ),
                            IconButton.filledTonal(
                              tooltip: 'Settings',
                              onPressed: d.busy
                                  ? null
                                  : Tactile.button(openSettings),
                              style: IconButton.styleFrom(
                                backgroundColor: panel,
                              ),
                              icon: const Icon(
                                Icons.tune_rounded,
                                color: paper,
                              ),
                            ),
                          ],
                        ),
                        Column(
                          children: [
                            SizedBox(height: compact ? 12 : 24),
                            Text(
                              d.demo
                                  ? 'DEMO   /   SIMULATED'
                                  : 'XIAOMI ELECTRIC SCOOTER',
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 2,
                                fontWeight: FontWeight.w700,
                                color: d.demo ? lime : muted,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              !d.demo && d.scooterName != null
                                  ? d.scooterName!
                                  : '4 Pro (2nd Gen)',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 30,
                                letterSpacing: -1.2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            RepaintBoundary(
                              child: CustomPaint(
                                size: Size(
                                  double.infinity,
                                  compact ? 160 : 220,
                                ),
                                painter: ScooterArt(
                                  active: locked != false,
                                  battery: data?.battery,
                                  range: d.range,
                                  charging: d.stats.charging == true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (connected) ...[
                          Container(
                            padding: const EdgeInsets.fromLTRB(18, 18, 12, 20),
                            decoration: BoxDecoration(
                              color: panel,
                              borderRadius: BorderRadius.circular(26),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: .11),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        locked == null
                                            ? Icons.bluetooth_searching_rounded
                                            : locked
                                            ? Icons.lock_rounded
                                            : Icons.lock_open_rounded,
                                        color: accent,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Semantics(
                                        liveRegion: true,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              d.busy
                                                  ? 'Working…'
                                                  : locked == null
                                                  ? 'Unknown'
                                                  : locked
                                                  ? 'Locked'
                                                  : 'Unlocked',
                                              style: const TextStyle(
                                                fontSize: 24,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -.7,
                                              ),
                                            ),
                                            Text(
                                              d.progress ??
                                                  (d.demo
                                                      ? 'Simulated motor'
                                                      : locked == null
                                                      ? 'Refresh to reconnect'
                                                      : 'Last checked $time'),
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: d.busy || d.refreshing
                                          ? null
                                          : Tactile.button(() => d.refresh()),
                                      tooltip: 'Refresh status',
                                      icon: d.busy || d.refreshing
                                          ? const SizedBox.square(
                                              dimension: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(Icons.refresh_rounded),
                                    ),
                                  ],
                                ),
                                const Divider(
                                  height: 34,
                                  color: Color(0xff303933),
                                ),
                                Row(
                                  children: [
                                    Icon(
                                      d.stats.charging == true
                                          ? Icons.bolt_rounded
                                          : Icons.battery_5_bar_rounded,
                                      size: 19,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        switch (d.stats.charging) {
                                          true => 'Charging',
                                          false => 'Not charging',
                                          null => 'Charging unknown',
                                        },
                                        style: TextStyle(
                                          color: accent,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (data?.battery != null ||
                                        d.range != null)
                                      Text(
                                        '${data?.battery ?? '—'}%  ·  ${km(d.range)}',
                                        style: const TextStyle(color: paper),
                                      ),
                                  ],
                                ),
                                if (d.chargeReached && data != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: const Text(
                                        '90% reached. Unplug to stop charging.',
                                        style: TextStyle(
                                          color: lime,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  )
                                else if (d.stats.charging == true &&
                                    !d.demo &&
                                    d.preferences.alerts)
                                  Text(
                                    d.monitoring
                                        ? '90% alert active'
                                        : 'Keep the app open for the 90% alert',
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    metric(
                                      'Voltage',
                                      reading(d.stats.voltage, 'V'),
                                    ),
                                    metric(
                                      'Current',
                                      reading(d.stats.current, 'A'),
                                    ),
                                    metric(
                                      'Power',
                                      reading(d.stats.watts, 'W'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    metric(
                                      'Health',
                                      d.stats.health == null
                                          ? '—'
                                          : '${d.stats.health}%',
                                    ),
                                    metric(
                                      'Cycles',
                                      d.stats.cycles?.toString() ?? '—',
                                    ),
                                    metric('Odometer', km(data?.total)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ] else if (!d.busy) ...[
                          const Column(
                            children: [
                              Text(
                                'Your phone is the key.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 25,
                                  letterSpacing: -.8,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Padding(
                                padding: EdgeInsets.fromLTRB(12, 10, 12, 14),
                                child: Text(
                                  'Lock and unlock your parked scooter over Bluetooth. Set up once, then use it offline.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 16,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ] else
                          Center(
                            child: Text(
                              d.progress!,
                              style: const TextStyle(color: lime),
                            ),
                          ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 16),
                            if (d.error != null)
                              Container(
                                margin: const EdgeInsets.only(bottom: 14),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xff3a2821),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    d.error!,
                                    style: const TextStyle(
                                      color: Color(0xffffc2a7),
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                            if (!connected) ...[
                              FilledButton.icon(
                                onPressed: d.busy
                                    ? null
                                    : Tactile.button(openXiaomiSignIn),
                                icon: const Icon(Icons.login_rounded),
                                label: Text(
                                  d.busy
                                      ? 'Connecting…'
                                      : 'Sign in with Xiaomi',
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 8,
                                children: [
                                  TextButton(
                                    onPressed: d.busy
                                        ? null
                                        : Tactile.button(openAdvancedSetup),
                                    child: const Text(
                                      'Advanced setup',
                                      style: TextStyle(color: paper),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: d.busy
                                        ? null
                                        : Tactile.button(d.preview),
                                    child: const Text(
                                      'Try demo mode',
                                      style: TextStyle(color: muted),
                                    ),
                                  ),
                                ],
                              ),
                            ] else ...[
                              primaryControl(locked, accent),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                child: Text(
                                  d.demo ? 'Demo only · No Bluetooth commands' : 'Use only while parked. Carry a physical lock.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );

  String km(double? n) =>
      n == null ? '—' : '${n.toStringAsFixed(n >= 1000 ? 0 : 1)} km';

  Widget primaryControl(bool? locked, Color accent) {
    final button = locked == true
        ? UnlockSlider(
            glass: d.preferences.glass,
            busy: d.busy,
            onConfirm: d.busy ? null : () => d.run(desired: false),
          )
        : mainButton(reconnect: locked == null, accent: accent);
    if (!d.preferences.glass) return button;
    return GlassConfirmation(verified: locked, busy: d.busy, child: button);
  }

  Widget mainButton({required bool reconnect, required Color accent}) {
    final label = reconnect
        ? (d.busy ? 'Reading status…' : 'Reconnect')
        : (d.busy ? 'Please wait…' : 'Lock motor');
    final icon = reconnect
        ? Icons.bluetooth_rounded
        : Icons.lock_outline_rounded;
    final action = d.busy
        ? null
        : Tactile.button(
            () => d.run(desired: reconnect ? null : true),
            pulse: reconnect ? Pulse.tap : Pulse.firm,
          );
    if (d.preferences.glass) {
      return GlassButton(
        onPressed: action,
        label: label,
        icon: icon,
        progress: switch (d.progress) {
          null => 0,
          'Looking for your scooter…' => .15,
          'Connecting…' => .32,
          'Verifying your key…' => .52,
          'Checking motor…' => .68,
          'Locking motor…' || 'Reading battery & range…' => .88,
          _ => .12,
        },
      );
    }
    return FilledButton.icon(
      onPressed: action,
      icon: Icon(icon),
      label: Text(label),
      style: FilledButton.styleFrom(backgroundColor: accent),
    );
  }

  String reading(double? n, String unit) =>
      n == null ? '—' : '${n.toStringAsFixed(2)} $unit';

  Widget metric(String label, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: muted, fontSize: 13)),
      ],
    ),
  );
}

class XiaomiSignInScreen extends StatefulWidget {
  final Dashboard dashboard;
  final XiaomiSignInDriver driver;
  const XiaomiSignInScreen(this.dashboard, {required this.driver, super.key});

  @override
  State<XiaomiSignInScreen> createState() => _XiaomiSignInScreenState();
}

class _XiaomiSignInScreenState extends State<XiaomiSignInScreen> {
  final _importController = TextEditingController();
  final _pinController = TextEditingController();
  final _attachKeyController = TextEditingController();

  bool _signingIn = false;
  String _stage = 'Contacting Xiaomi…';
  QrLoginSession? _qrSession;
  String? _statusNote;
  String? _error;
  List<OwnedScooter> _scooters = const [];
  int _selectedIndex = 0;
  KeyFormat? _explicitFormat;

  OwnedScooter? get _selected =>
      (_selectedIndex >= 0 && _selectedIndex < _scooters.length)
      ? _scooters[_selectedIndex]
      : null;

  @override
  void dispose() {
    if (_signingIn) {
      unawaited(widget.driver.cancel());
    }
    _importController.dispose();
    _pinController.dispose();
    _attachKeyController.dispose();
    super.dispose();
  }

  Future<void> _startBrowserSignIn() async {
    setState(() {
      _signingIn = true;
      _stage = 'Contacting Xiaomi…';
      _qrSession = null;
      _error = null;
      _statusNote = null;
    });
    try {
      final devices = await widget.driver.signInWithBrowser(
        onSessionReady: (session) {
          if (mounted) setState(() => _qrSession = session);
        },
        onStage: (msg) {
          if (mounted) setState(() => _stage = msg);
        },
      );
      if (!mounted) return;
      setState(() {
        _scooters = devices;
        _selectedIndex = 0;
        _explicitFormat = devices.first.keyFormat;
        _qrSession = null;
        _pinController.clear();
      });
    } on XiaomiAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _qrSession = null;
        if (e.kind == XiaomiAuthErrorKind.bleKeyUnavailable) {
          _statusNote = e.message;
          if (e.partialScooters.isNotEmpty) {
            _scooters = e.partialScooters;
            _selectedIndex = 0;
            _explicitFormat = null;
          }
        } else {
          _error = e.message;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _qrSession = null;
        _error = 'Sign-in could not be completed. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _signingIn = false);
      }
    }
  }

  Future<void> _reopenBrowser() async {
    final uri = _qrSession?.loginUrl;
    if (uri == null) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return;
    } catch (_) {}
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _cancelSignIn() async {
    await widget.driver.cancel();
    if (!mounted) return;
    setState(() {
      _signingIn = false;
      _qrSession = null;
      _error = 'Xiaomi sign-in was cancelled.';
    });
  }

  void _loadImportedData() {
    setState(() {
      _error = null;
    });
    try {
      final parsed = OwnerDataParser.parse(_importController.text);
      setState(() {
        _scooters = parsed;
        _selectedIndex = 0;
        _explicitFormat = parsed.first.keyFormat;
        _pinController.clear();
      });
    } on XiaomiAuthException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _error = 'Clipboard is empty.');
      return;
    }
    _importController.text = text;
    _loadImportedData();
  }

  void _connectSelected() {
    final current = _selected;
    if (current == null) return;
    setState(() => _error = null);
    try {
      var target = current;
      if (!target.hasKeyMaterial) {
        final rawKey = _attachKeyController.text.replaceAll(RegExp(r'\s'), '');
        target = OwnedScooter(
          did: target.did,
          name: target.name,
          model: target.model,
          mac: target.mac,
          keyHex: rawKey,
          keyFormat: _explicitFormat,
          needsExplicitFormat: _explicitFormat == null,
        );
      } else if (target.needsExplicitFormat && _explicitFormat != null) {
        target = target.withFormat(_explicitFormat!);
      }
      final ownerKey = target.toOwnerKey(pin: _pinController.text.trim());
      Navigator.pop<SetupRequest>(context, (
        key: ownerKey,
        mac: target.mac,
        name: target.name,
      ));
    } on XiaomiAuthException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _switchToAdvanced() async {
    final res = await Navigator.pushReplacement<SetupRequest, SetupRequest>(
      context,
      MaterialPageRoute(builder: (_) => Setup(widget.dashboard)),
    );
    if (res != null && mounted) {
      Navigator.pop(context, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final effectiveFormat = selected == null
        ? null
        : (selected.hasKeyMaterial && !selected.needsExplicitFormat
              ? selected.keyFormat
              : _explicitFormat);
    final needsPin = effectiveFormat == KeyFormat.pinEncrypted;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ink,
        title: const Text('Sign in with Xiaomi'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Connect your 4 Pro (2nd Gen)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 24),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Confirm sign-in on Xiaomi’s page in your browser (or scan the QR code from another phone). ScooterKey never asks for your Xiaomi password. After one-time setup, everything works offline over Bluetooth.',
                    style: TextStyle(color: muted, height: 1.45),
                  ),
                  const SizedBox(height: 18),
                  if (_signingIn)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: panel,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          if (_qrSession?.qrPng != null) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                color: Colors.white,
                                padding: const EdgeInsets.all(8),
                                child: Image.memory(
                                  _qrSession!.qrPng!,
                                  width: 176,
                                  height: 176,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                          ] else ...[
                            const CircularProgressIndicator(),
                            const SizedBox(height: 14),
                          ],
                          Text(
                            _stage,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (_qrSession != null) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: Tactile.button(_reopenBrowser),
                              icon: const Icon(Icons.open_in_browser_rounded),
                              label: const Text('Open Xiaomi sign-in page'),
                            ),
                          ],
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: Tactile.button(_cancelSignIn),
                            child: const Text('Cancel sign-in'),
                          ),
                        ],
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: Tactile.button(_startBrowserSignIn),
                      icon: const Icon(Icons.open_in_browser_rounded),
                      label: const Text('Continue in browser'),
                    ),
                  if (_statusNote != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: panel,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        _statusNote!,
                        style: const TextStyle(color: muted, height: 1.4),
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xff3a2821),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: Color(0xffffc2a7),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_scooters.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    const Text(
                      'Compatible scooters',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 19,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < _scooters.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => setState(() {
                            _selectedIndex = i;
                            _explicitFormat = _scooters[i].keyFormat;
                            _pinController.clear();
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: panel,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: i == _selectedIndex
                                    ? lime
                                    : Colors.transparent,
                                width: 1.6,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  i == _selectedIndex
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: i == _selectedIndex ? lime : muted,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _scooters[i].name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        [
                                          '4 Pro (2nd Gen)',
                                          if (_scooters[i].mac != null)
                                            maskIdentifier(_scooters[i].mac!),
                                          if (!_scooters[i].hasKeyMaterial)
                                            'Key required'
                                          else if (_scooters[i]
                                              .needsExplicitFormat)
                                            'Confirm passcode mode'
                                          else if (_scooters[i].requiresPin)
                                            'Passcode required'
                                          else
                                            'No passcode',
                                        ].join(' · '),
                                        style: const TextStyle(
                                          color: muted,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (selected != null && !selected.hasKeyMaterial) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _attachKeyController,
                        obscureText: true,
                        enableSuggestions: false,
                        autocorrect: false,
                        enableIMEPersonalizedLearning: false,
                        decoration: const InputDecoration(
                          labelText: '64-character BLE key',
                          hintText: '64 hexadecimal characters',
                          prefixIcon: Icon(Icons.key_rounded),
                        ),
                      ),
                    ],
                    if (selected != null &&
                        (!selected.hasKeyMaterial ||
                            selected.needsExplicitFormat)) ...[
                      const SizedBox(height: 14),
                      const Text(
                        'Xiaomi Home scooter passcode setting',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<KeyFormat>(
                        emptySelectionAllowed: true,
                        segments: const [
                          ButtonSegment(
                            value: KeyFormat.plain,
                            label: Text('Off (type 0)'),
                            icon: Icon(Icons.lock_open_rounded),
                          ),
                          ButtonSegment(
                            value: KeyFormat.pinEncrypted,
                            label: Text('On (type 1)'),
                            icon: Icon(Icons.pin_outlined),
                          ),
                        ],
                        selected: {?_explicitFormat},
                        onSelectionChanged: (s) => setState(() {
                          _explicitFormat = s.isEmpty ? null : s.first;
                        }),
                      ),
                    ],
                    if (needsPin) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pinController,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        enableSuggestions: false,
                        autocorrect: false,
                        enableIMEPersonalizedLearning: false,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Scooter PIN',
                          hintText: 'Passcode set in Xiaomi Home',
                          prefixIcon: Icon(Icons.pin_outlined),
                        ),
                      ),
                    ] else if (effectiveFormat == KeyFormat.plain) ...[
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          'No scooter PIN required (unencrypted owner LTMK, encrypt_type 0).',
                          style: TextStyle(color: lime, fontSize: 13),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: Tactile.button(_connectSelected),
                      icon: const Icon(Icons.bluetooth_searching_rounded),
                      label: const Text('Verify & connect'),
                    ),
                  ],
                  const SizedBox(height: 22),
                  const Divider(color: Color(0xff303933)),
                  const SizedBox(height: 12),
                  const Text(
                    'Import owner key data',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Paste your owner askbluetoothkey JSON (with encrypt_type 0 or 1) or scooter.env export.',
                    style: TextStyle(color: muted, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _importController,
                    minLines: 2,
                    maxLines: 4,
                    enableSuggestions: false,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    decoration: const InputDecoration(
                      labelText: 'Owner key JSON or .env',
                      hintText: '{"key":"…","encrypt_type":0}',
                      prefixIcon: Icon(Icons.data_object_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: Tactile.button(_loadImportedData),
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: const Text('Load scooter data'),
                      ),
                      TextButton.icon(
                        onPressed: Tactile.button(_pasteClipboard),
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: const Text('Paste clipboard'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextButton.icon(
                    onPressed: Tactile.button(_switchToAdvanced),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Advanced setup (manual BLE key)'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Setup extends StatefulWidget {
  final Dashboard dashboard;
  const Setup(this.dashboard, {super.key});
  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  final pin = TextEditingController(),
      key = TextEditingController(),
      mac = TextEditingController();
  late KeyFormat format;
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    format = widget.dashboard.savedFormat ?? KeyFormat.plain;
    if (widget.dashboard.scooterMac != null) {
      mac.text = widget.dashboard.scooterMac!;
    }
  }

  @override
  void dispose() {
    pin.dispose();
    key.dispose();
    mac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dashboard;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ink,
        title: Text(d.paired ? 'Key settings' : 'Advanced setup'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (d.paired) ...[
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 44,
                      color: lime,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      d.scooterName ?? 'Xiaomi 4 Pro (2nd Gen)',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Saved on this phone · ${maskIdentifier(d.scooterMac ?? d.device!)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: muted),
                    ),
                    const Divider(height: 42),
                  ],
                  Text(
                    d.paired ? 'Replace key' : 'Owner credentials',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 24,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Select whether a scooter passcode is enabled in Xiaomi Home (Security settings → Passcode), then enter your 64-character BLE key. Never enter your Xiaomi account password.',
                    style: TextStyle(color: muted, height: 1.45),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      const guide =
                          'https://github.com/mehesbalazs/xiaomi-scooter-4-pro-2/blob/main/docs/getting-the-key.md';
                      try {
                        if (await launchUrl(
                          Uri.parse(guide),
                          mode: LaunchMode.externalApplication,
                        )) {
                          return;
                        }
                      } catch (_) {
                        /* Offer a clipboard fallback */
                      }
                      await Clipboard.setData(const ClipboardData(text: guide));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Setup guide link copied. Paste it in your browser.',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('How to get my BLE key'),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<KeyFormat>(
                    segments: const [
                      ButtonSegment(
                        value: KeyFormat.plain,
                        label: Text('No passcode (type 0)'),
                        icon: Icon(Icons.lock_open_rounded),
                      ),
                      ButtonSegment(
                        value: KeyFormat.pinEncrypted,
                        label: Text('With passcode (type 1)'),
                        icon: Icon(Icons.pin_outlined),
                      ),
                    ],
                    selected: {format},
                    onSelectionChanged: (s) => setState(() {
                      format = s.first;
                      errorMessage = null;
                      if (format == KeyFormat.plain) pin.clear();
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: key,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: format == KeyFormat.plain
                          ? 'Direct BLE key (LTMK)'
                          : 'Encrypted BLE key',
                      hintText: '64 hexadecimal characters',
                      prefixIcon: const Icon(Icons.key_rounded),
                    ),
                  ),
                  if (format == KeyFormat.pinEncrypted) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: pin,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      enableIMEPersonalizedLearning: false,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Scooter PIN',
                        hintText: 'Passcode set in Xiaomi Home',
                        prefixIcon: Icon(Icons.pin_outlined),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: mac,
                    enableSuggestions: false,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    decoration: const InputDecoration(
                      labelText: 'Scooter Bluetooth MAC (optional)',
                      hintText: 'AA:BB:CC:DD:EE:FF',
                      prefixIcon: Icon(Icons.bluetooth_rounded),
                    ),
                  ),
                  if (errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        errorMessage!,
                        style: const TextStyle(color: Color(0xffffb69b)),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const Text(
                    'Park beside your powered-on scooter and close Xiaomi Home. Only one Bluetooth connection works at a time. Verification reads status without changing the lock.',
                    style: TextStyle(height: 1.45, color: muted),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    icon: const Icon(Icons.bluetooth_searching),
                    label: const Text('Verify & connect'),
                    onPressed: Tactile.button(() {
                      final cleanKey = key.text.replaceAll(RegExp(r'\s'), '');
                      final rawMac = mac.text.trim();
                      final parsedMac = rawMac.isEmpty
                          ? null
                          : normalizeMac(rawMac);
                      if (rawMac.isNotEmpty && parsedMac == null) {
                        setState(() {
                          errorMessage = 'Enter a valid Bluetooth MAC (AA:BB:CC:DD:EE:FF) or leave it empty.';
                        });
                        return;
                      }
                      final owner = format == KeyFormat.plain
                          ? OwnerKey.plain(cleanKey)
                          : OwnerKey.pinProtected(cleanKey, pin.text.trim());
                      if (!owner.valid) {
                        setState(() {
                          errorMessage = format == KeyFormat.plain
                              ? 'Check your 64-character hexadecimal BLE key.'
                              : 'Check your 64-character hexadecimal key and numeric scooter PIN.';
                        });
                        return;
                      }
                      Navigator.pop<SetupRequest>(context, (
                        key: owner,
                        mac: parsedMac,
                        name: d.scooterName,
                      ));
                    }),
                  ),
                  TextButton(
                    onPressed: Tactile.button(openAppSettings),
                    child: const Text('Open app permissions'),
                  ),
                  if (d.paired)
                    TextButton(
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Forget scooter?'),
                            content: const Text(
                              'This erases the saved key from this phone. It does not unlock the scooter. Make sure you can still unlock it in Xiaomi Home.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('Cancel'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Forget'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true && context.mounted) {
                          await d.forget();
                          if (context.mounted) Navigator.pop(context);
                        }
                      },
                      child: const Text(
                        'Forget scooter',
                        style: TextStyle(color: Color(0xffffad94)),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
