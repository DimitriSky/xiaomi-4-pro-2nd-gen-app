import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'art.dart';
import 'glass.dart';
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
  late double divider = initial.divider;
  late final field = TextEditingController(
    text: initial.divider.toString().replaceFirst(RegExp(r'\.0$'), ''),
  );
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  late bool glass = initial.glass,
      alerts = initial.alerts,
      lockLight = initial.lockLight,
      unlockLight = initial.unlockLight,
      showBattery = initial.showBattery;
  String? error;
  int revision = 0;

  void editDivider(String text) {
    final value = double.tryParse(text.trim().replaceAll(',', '.'));
    if (value == null ||
        !value.isFinite ||
        value <= 0 ||
        !(1000 / value).isFinite) {
      setState(() => error = 'Enter a number greater than zero.');
      return;
    }
    change(() {
      divider = value;
      error = null;
    });
  }

  Future<void> change(VoidCallback edit) async {
    setState(edit);
    final current = ++revision;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.dashboard.savePreferences(
        Preferences(
          divider: divider,
          glass: glass,
          alerts: alerts,
          showBattery: showBattery,
          lockLight: lockLight,
          unlockLight: unlockLight,
        ),
      );
    } catch (_) {
      if (current == revision && messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save settings. Unlock your phone and try again.',
            ),
          ),
        );
      }
    }
  }

  Widget section(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 4),
    child: Text(
      text,
      style: const TextStyle(
        color: lime,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget toggle(
    String title,
    bool value,
    ValueChanged<bool> update, {
    String? hint,
    Color? color,
    bool enabled = true,
  }) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: hint == null ? null : Text(hint),
    value: value,
    activeTrackColor: color,
    onChanged: enabled ? (v) => change(() => update(v)) : null,
  );

  @override
  Widget build(BuildContext context) {
    final d = widget.dashboard;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings'), backgroundColor: ink),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                22,
                22,
                22,
                MediaQuery.paddingOf(context).bottom + 24,
              ),
              children: [
                TextField(
                  controller: field,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: editDivider,
                  decoration: InputDecoration(
                    labelText: 'Range divider',
                    prefixText: '÷ ',
                    errorText: error,
                    helperText: 'Default 2 halves the scooter estimate. Use 1 for the original range.',
                    helperMaxLines: 3,
                    errorMaxLines: 3,
                  ),
                ),
                section('Appearance'),
                toggle('Glass controls', glass, (v) => glass = v),
                toggle(
                  'Blue light on Lock',
                  lockLight,
                  (v) => lockLight = v,
                  color: lockBlue,
                  enabled: glass,
                ),
                toggle(
                  'Green light on Unlock',
                  unlockLight,
                  (v) => unlockLight = v,
                  color: unlockGreen,
                  enabled: glass,
                ),
                toggle(
                  'Show battery details on dashboard',
                  showBattery,
                  (v) => showBattery = v,
                ),
                const SizedBox(height: 14),
                ListenableBuilder(
                  listenable: d,
                  builder: (_, _) => BatteryDetails(d.stats),
                ),
                section('Notifications'),
                toggle(
                  '90% charge alert',
                  alerts,
                  (v) => alerts = v,
                  hint: Platform.isAndroid
                      ? 'Open ScooterKey while charging. Allow notifications and stay in Bluetooth range for screen-off alerts.'
                      : 'Keep ScooterKey open and stay in Bluetooth range while charging.',
                ),
                if (Platform.isAndroid && alerts)
                  TextButton(
                    onPressed: openAppSettings,
                    child: const Text('Notification permissions'),
                  ),
                if (!d.demo) ...[
                  const Divider(height: 36),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.key_rounded),
                    title: const Text('Key settings'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.pop(context, true),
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
