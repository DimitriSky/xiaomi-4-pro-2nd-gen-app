import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'art.dart';
import 'readings.dart';
import 'scooter.dart';

class DashboardSettings extends StatefulWidget {
  final Dashboard dashboard;
  const DashboardSettings(this.dashboard, {super.key});

  @override
  State<DashboardSettings> createState() => _DashboardSettingsState();
}

class _DashboardSettingsState extends State<DashboardSettings> {
  late final initial = widget.dashboard.preferences;
  late final divider = TextEditingController(
    text: initial.divider.toString().replaceFirst(RegExp(r'\.0$'), ''),
  );
  late bool glass = initial.glass,
      alerts = initial.alerts,
      showBattery = initial.showBattery;
  bool saving = false;
  String? error;

  @override
  void dispose() {
    divider.dispose();
    super.dispose();
  }

  Future<void> save({bool openKey = false}) async {
    final value = double.tryParse(divider.text.trim().replaceAll(',', '.'));
    if (value == null ||
        !value.isFinite ||
        value <= 0 ||
        !(1000 / value).isFinite) {
      setState(() => error = 'Enter a number greater than zero.');
      return;
    }
    setState(() => saving = true);
    try {
      await widget.dashboard.savePreferences(
        Preferences(
          divider: value,
          glass: glass,
          alerts: alerts,
          showBattery: showBattery,
        ),
      );
      if (mounted) Navigator.pop(context, openKey);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Could not save settings. Unlock your phone and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dashboard;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings'), backgroundColor: ink),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00101412), ink, ink, Color(0x99101412)],
            stops: [0, .22, .75, 1],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 12),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 476),
                child: FilledButton(
                  onPressed: saving ? null : save,
                  child: const Text('Save settings'),
                ),
              ),
            ),
          ),
        ),
      ),
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                22,
                22,
                22,
                MediaQuery.paddingOf(context).bottom + 116,
              ),
              children: [
                TextField(
                  controller: divider,
                  enabled: !saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() => error = null),
                  decoration: InputDecoration(
                    labelText: 'Range divider',
                    prefixText: '÷ ',
                    errorText: error,
                    helperText: 'Default 2 halves the scooter estimate. Use 1 for the original range.',
                    helperMaxLines: 3,
                    errorMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 16),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Glass controls'),
                  subtitle: const Text(
                    'Turn off to use the original buttons and slider.',
                  ),
                  value: glass,
                  onChanged: saving ? null : (v) => setState(() => glass = v),
                ),
                const Divider(height: 28),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('90% charge alert'),
                  subtitle: Text(
                    Platform.isAndroid
                        ? 'Open ScooterKey while charging. Allow notifications and stay in Bluetooth range for screen-off alerts.'
                        : 'Keep ScooterKey open and stay in Bluetooth range while charging.',
                  ),
                  value: alerts,
                  onChanged: saving ? null : (v) => setState(() => alerts = v),
                ),
                if (Platform.isAndroid && alerts)
                  TextButton(
                    onPressed: openAppSettings,
                    child: const Text('Notification permissions'),
                  ),
                const Divider(height: 28),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show battery details on dashboard'),
                  value: showBattery,
                  onChanged: saving
                      ? null
                      : (v) => setState(() => showBattery = v),
                ),
                const SizedBox(height: 10),
                ListenableBuilder(
                  listenable: d,
                  builder: (_, _) => BatteryDetails(d.stats),
                ),
                if (!d.demo) ...[
                  const Divider(height: 44),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.key_rounded),
                    title: const Text('Key settings'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: saving ? null : () => save(openKey: true),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
