import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'art.dart';
import 'brand.dart';
import 'readings.dart';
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
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );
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
      if (ModalRoute.of(context)?.isCurrent == true) {
        setState(() => brandReplay++);
      }
      if (d.paired &&
          !d.busy &&
          (_settingsOpen || ModalRoute.of(context)?.isCurrent == true)) {
        unawaited(d.checkOnResume());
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
    if (mounted) setState(() => brandReplay++);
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

  int brandReplay = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          if (d.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final connected = d.paired || d.demo;
          final locked = d.data?.locked;
          final accent = locked == false ? const Color(0xffbcd6ff) : lime;
          final inset = MediaQuery.viewPaddingOf(context).bottom;
          final bottom = inset + 12;
          final height = d.preferences.glass ? glassHeight : 64.0;
          return Column(
            children: [
              _width(
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 6),
                  child: Row(
                    children: [
                      Expanded(child: ScooterBrand(replay: brandReplay)),
                      if (d.demo)
                        TextButton(
                          onPressed: Tactile.button(d.preview),
                          child: const Text('Exit demo'),
                        ),
                      IconButton.filledTonal(
                        tooltip: 'Settings',
                        onPressed: d.busy ? null : Tactile.button(openSettings),
                        style: IconButton.styleFrom(backgroundColor: panel),
                        icon: const Icon(Icons.tune_rounded, color: paper),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final reserved = connected
                        ? height + bottom + 16
                        : inset + 12;
                    final available = (box.maxHeight - reserved).clamp(
                      0.0,
                      double.infinity,
                    );
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        SingleChildScrollView(
                          padding: EdgeInsets.only(bottom: reserved),
                          child: _width(
                            ConstrainedBox(
                              constraints: BoxConstraints(minHeight: available),
                              child: _contents(
                                context,
                                available,
                                connected,
                                locked,
                                accent,
                              ),
                            ),
                          ),
                        ),
                        if (connected) _footer(bottom, height, locked, accent),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _footer(double bottom, double height, bool? locked, Color accent) =>
      Align(
        alignment: Alignment.bottomCenter,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x00101412),
                ink,
                Color(0xee101412),
                Color(0x99101412),
              ],
              stops: [0, .22, .7, 1],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.only(top: 24, bottom: bottom),
            child: _width(
              SizedBox(height: height, child: primaryControl(locked, accent)),
            ),
          ),
        ),
      );

  Widget _contents(
    BuildContext context,
    double available,
    bool connected,
    bool? locked,
    Color accent,
  ) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _graphic(available),
      if (connected) ...[
        _motor(context, locked, accent),
        if (d.chargeReached && d.data != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: const Text(
                '90% reached. Unplug to stop charging.',
                textAlign: TextAlign.center,
                style: TextStyle(color: lime, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        if (d.stats.charging == true &&
            !d.demo &&
            d.preferences.alerts &&
            !d.chargeReached)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              d.monitoring
                  ? '90% alert active'
                  : 'Keep the app open for the 90% alert',
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ),
        if (d.preferences.showBattery) ...[
          const SizedBox(height: 14),
          BatteryDetails(d.stats),
        ],
      ] else if (!d.busy)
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
                style: TextStyle(color: muted, fontSize: 16, height: 1.45),
              ),
            ),
          ],
        )
      else
        Center(
          child: Text(d.progress!, style: const TextStyle(color: lime)),
        ),
      if (d.error != null)
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xff3a2821),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Semantics(
            liveRegion: true,
            child: Text(
              d.error!,
              style: const TextStyle(color: Color(0xffffc2a7), height: 1.4),
            ),
          ),
        ),
      if (!connected) ...[
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: d.busy ? null : Tactile.button(openXiaomiSignIn),
          icon: const Icon(Icons.login_rounded),
          label: Text(d.busy ? 'Connecting…' : 'Sign in with Xiaomi'),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton(
              onPressed: d.busy ? null : Tactile.button(openAdvancedSetup),
              child: const Text(
                'Advanced setup',
                style: TextStyle(color: paper),
              ),
            ),
            TextButton(
              onPressed: d.busy ? null : Tactile.button(d.preview),
              child: const Text(
                'Try demo mode',
                style: TextStyle(color: muted),
              ),
            ),
          ],
        ),
      ],
    ],
  );

  Widget _width(Widget child) => Center(
    heightFactor: 1,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );

  Widget _graphic(double available) {
    final data = d.data;
    final ready =
        data?.battery != null || d.range != null || data?.total != null;
    final charging = d.stats.charging == true;
    final height = (available - (d.preferences.showBattery ? 310 : 122)).clamp(
      170.0,
      260.0,
    );
    return Semantics(
      image: true,
      label: [
        if (data?.battery != null) 'Battery ${data!.battery}%',
        if (charging) 'Charging',
        if (d.range != null) 'Range ${d.range!.toStringAsFixed(1)} km',
        if (data?.total != null)
          'Odometer ${data!.total!.toStringAsFixed(1)} km',
      ].join(', '),
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: ready ? 1 : 0),
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 720,
          ),
          curve: Curves.easeOutCubic,
          builder: (_, value, _) => CustomPaint(
            size: Size(double.infinity, height),
            painter: ScooterArt(
              active: data?.locked != false,
              battery: data?.battery,
              range: d.range,
              total: data?.total,
              charging: charging,
              reveal: value,
            ),
          ),
        ),
      ),
    );
  }

  Widget _motor(BuildContext context, bool? locked, Color accent) {
    final time = d.updated == null
        ? ''
        : TimeOfDay.fromDateTime(d.updated!).format(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Only a verified change replaces the title. Keep each
                  // title anchored to the same left edge, without overlapping
                  // outgoing letters while a request changes stage.
                  TweenAnimationBuilder<double>(
                    key: ValueKey(locked),
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(
                      milliseconds: MediaQuery.disableAnimationsOf(context)
                          ? 0
                          : 180,
                    ),
                    builder: (_, opacity, child) =>
                        Opacity(opacity: opacity, child: child),
                    child: Text(
                      locked == null
                          ? (d.busy ? 'Connecting' : 'Unknown')
                          : locked
                          ? 'Locked'
                          : 'Unlocked',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.7,
                      ),
                    ),
                  ),
                  Text(
                    d.progress ??
                        (d.demo
                            ? 'Simulated motor'
                            : locked == null
                            ? 'Tap Reconnect'
                            : 'Last checked $time'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: d.busy ? null : Tactile.button(d.reconnect),
            tooltip: 'Reconnect',
            icon: d.busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget primaryControl(bool? locked, Color accent) {
    final button = locked == true && !d.readingStatus
        ? UnlockSlider(
            glass: d.preferences.glass,
            busy: d.busy,
            onConfirm: d.busy ? null : () => d.run(desired: false),
          )
        : mainButton(
            reconnect: locked == null || d.readingStatus,
            accent: accent,
          );
    if (!d.preferences.glass) return button;
    return GlassConfirmation(
      verified: locked,
      busy: d.busy,
      succeeded: d.verified || d.demo,
      light: d.readingStatus
          ? null
          : switch (locked) {
              false when d.preferences.lockLight => lockBlue,
              true when d.preferences.unlockLight => unlockGreen,
              _ => null,
            },
      child: button,
    );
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
            reconnect ? d.reconnect : () => d.run(desired: true),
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
          'Locking motor…' => .88,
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
