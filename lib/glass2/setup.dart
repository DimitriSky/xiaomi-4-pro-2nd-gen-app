import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../appearance.dart';
import '../bluetooth.dart' show maskIdentifier, normalizeMac;
import '../feedback.dart';
import '../protocol.dart';
import '../scooter.dart';
import 'latch.dart';
import 'look.dart';
import 'slab.dart';
import 'stage.dart';

/// Key settings and advanced setup for Glass v2. The saved key is shown as a
/// card holding your scooter. Replacing it is one short form below.
class KeySetup extends StatelessWidget {
  const KeySetup({
    super.key,
    required this.dashboard,
    required this.format,
    required this.keyField,
    required this.pin,
    required this.mac,
    required this.error,
    required this.onFormat,
    required this.onGuide,
    required this.onConnect,
    required this.onForget,
    required this.onPermissions,
  });
  final Dashboard dashboard;
  final KeyFormat format;
  final TextEditingController keyField, pin, mac;
  final String? error;
  final ValueChanged<KeyFormat> onFormat;
  final VoidCallback onGuide, onConnect, onForget, onPermissions;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final d = dashboard;
    final still = MediaQuery.disableAnimationsOf(context);
    final protected = format == KeyFormat.pinEncrypted;
    Widget heading(String title, String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: mona(21, weight: 560, width: 112, color: f.text)),
          const SizedBox(height: 6),
          Text(
            text,
            style: mona(14.5, weight: 430, height: 1.45, color: f.secondary),
          ),
        ],
      ),
    );
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            children: [
              if (d.paired) ...[
                _KeyCard(d),
                const SizedBox(height: 28),
                heading(
                  'Replace key',
                  'Only needed after you change the passcode or pair the scooter with another account.',
                ),
              ] else
                heading(
                  'Your scooter key',
                  'Copy it once from your own Xiaomi account. It never leaves this phone.',
                ),
              Slab(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _FieldLabel('Scooter passcode in Xiaomi Home'),
                    const SizedBox(height: 10),
                    Choice(
                      options: const [
                        (
                          KeyFormat.plain,
                          'No passcode',
                          Icons.lock_open_rounded,
                        ),
                        (
                          KeyFormat.pinEncrypted,
                          'With passcode',
                          Icons.pin_outlined,
                        ),
                      ],
                      value: format,
                      onChanged: onFormat,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 18),
                      child: Text(
                        'Find it under Security settings → Passcode.',
                        style: mona(13, weight: 430, color: f.secondary),
                      ),
                    ),
                    _KeyField(keyField, encrypted: protected),
                    AnimatedSize(
                      duration: Duration(milliseconds: still ? 0 : 260),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: !protected
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 18),
                              child: _Field(
                                label: 'Scooter PIN',
                                hint: 'Passcode set in Xiaomi Home',
                                controller: pin,
                                secret: true,
                                keyboard: TextInputType.number,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                              ),
                            ),
                    ),
                    const SizedBox(height: 18),
                    _Field(
                      label: 'Bluetooth address',
                      note: 'optional',
                      hint: 'AA:BB:CC:DD:EE:FF',
                      controller: mac,
                      valid: (text) => normalizeMac(text.trim()) != null,
                    ),
                  ],
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Slab(
                    radius: 22,
                    tint: Glow.alarm,
                    energy: 1.4,
                    lamp: const Offset(.05, 20),
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error!,
                        style: mona(
                          14,
                          weight: 480,
                          height: 1.4,
                          color: f.danger,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              SlabAction(
                icon: Icons.bluetooth_searching_rounded,
                label: 'Verify & connect',
                onPressed: Tactile.button(onConnect),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 22),
                child: Text(
                  'Park next to the scooter, switch it on and close Xiaomi Home. Checking the key does not lock or unlock anything.',
                  textAlign: TextAlign.center,
                  style: mona(
                    13.5,
                    weight: 430,
                    height: 1.45,
                    color: f.secondary,
                  ),
                ),
              ),
              Slab(
                child: Column(
                  children: [
                    _LinkRow(
                      icon: Icons.menu_book_rounded,
                      label: 'How to get my BLE key',
                      trailing: Icons.open_in_new_rounded,
                      onTap: onGuide,
                    ),
                    Divider(height: 1, indent: 54, color: f.rule),
                    _LinkRow(
                      icon: Icons.shield_outlined,
                      label: 'App permissions',
                      onTap: onPermissions,
                    ),
                    if (d.paired) ...[
                      Divider(height: 1, indent: 54, color: f.rule),
                      _LinkRow(
                        icon: Icons.delete_outline_rounded,
                        label: 'Forget scooter',
                        danger: true,
                        onTap: onForget,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The saved key as an object: your scooter, cast in glass, in its last state.
class _KeyCard extends StatelessWidget {
  const _KeyCard(this.d);
  final Dashboard d;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final unlocked = d.data?.locked == false;
    return Slab(
      radius: 30,
      tint: Glow.of(d.data?.locked, f.day),
      energy: 1.2,
      lamp: const Offset(.8, 40),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 200),
          child: Stack(
            children: [
              Positioned(
                right: -2,
                top: 2,
                width: 166,
                height: 166 * 480 / 390,
                child: ExcludeSemantics(
                  child: StagePicture(
                    day: f.day,
                    unlocked: unlocked,
                    battery: d.data?.battery,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                child: FractionallySizedBox(
                  widthFactor: .54,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.scooterName ?? 'Xiaomi 4 Pro (2nd Gen)',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: mona(
                          21,
                          weight: 560,
                          width: 110,
                          height: 1.2,
                          color: f.text,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Icon(
                            Icons.verified_user_rounded,
                            size: 17,
                            color: f.accent,
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              'Saved on this phone',
                              style: mona(13.5, weight: 540, color: f.text),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          maskIdentifier(d.scooterMac ?? d.device!),
                          style: mona(
                            13.5,
                            weight: 440,
                            color: f.secondary,
                            tabular: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text, {this.note, this.end});
  final String text;
  final String? note;
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: text,
                children: [
                  if (note != null)
                    TextSpan(
                      text: '  $note',
                      style: mona(13, weight: 430, color: f.secondary),
                    ),
                ],
              ),
              style: mona(14, weight: 560, color: f.text),
            ),
          ),
          ?end,
        ],
      ),
    );
  }
}

/// The 64-character key. It counts as you type and pastes in one tap.
class _KeyField extends StatelessWidget {
  const _KeyField(this.controller, {required this.encrypted});
  final TextEditingController controller;
  final bool encrypted;

  static String clean(String text) => text.replaceAll(RegExp(r'\s'), '');

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clean(data?.text ?? '');
    if (text.isNotEmpty) controller.text = text;
  }

  @override
  Widget build(BuildContext context) => _Field(
    label: encrypted ? 'Encrypted BLE key' : 'Direct BLE key (LTMK)',
    hint: '64 hexadecimal characters',
    controller: controller,
    secret: true,
    action: TextInputAction.next,
    length: 64,
    count: (text) => clean(text).length,
    valid: (text) => RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(clean(text)),
    onPaste: _paste,
  );
}

/// A field carved into the slab, with its label outside so it never jumps.
class _Field extends StatefulWidget {
  const _Field({
    required this.label,
    required this.hint,
    required this.controller,
    this.note,
    this.secret = false,
    this.keyboard,
    this.action,
    this.formatters,
    this.length,
    this.count,
    this.valid,
    this.onPaste,
  });
  final String label, hint;
  final String? note;
  final TextEditingController controller;
  final bool secret;
  final TextInputType? keyboard;
  final TextInputAction? action;
  final List<TextInputFormatter>? formatters;
  final int? length;
  final int Function(String)? count;
  final bool Function(String)? valid;
  final VoidCallback? onPaste;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return ValueListenableBuilder(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final ok = widget.valid?.call(value.text) ?? false;
        final n = widget.count?.call(value.text) ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _FieldLabel(
              widget.label,
              note: widget.note,
              end: ok
                  ? Icon(
                      Icons.check_circle_rounded,
                      size: 18,
                      color: f.accent,
                      semanticLabel: 'Complete',
                    )
                  : widget.length == null || n == 0
                  ? null
                  : Text(
                      '$n of ${widget.length}',
                      style: mona(
                        13,
                        weight: 500,
                        tabular: true,
                        color: n > widget.length! ? f.danger : f.secondary,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            Semantics(
              label: widget.label,
              child: TextField(
                onTap: Pulse.tap.play,
                onTapAlwaysCalled: true,
                controller: widget.controller,
                obscureText: widget.secret && !_shown,
                enableSuggestions: false,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                keyboardType: widget.keyboard,
                textInputAction: widget.action,
                inputFormatters: widget.formatters,
                style: mona(16, weight: 480, color: f.text, tabular: true),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: mona(15, weight: 420, color: f.secondary),
                  contentPadding: const EdgeInsets.fromLTRB(18, 17, 8, 17),
                  suffixIcon: !widget.secret && widget.onPaste == null
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.secret && value.text.isNotEmpty)
                                IconButton(
                                  tooltip: _shown ? 'Hide' : 'Show',
                                  onPressed: Tactile.button(
                                    () => setState(() => _shown = !_shown),
                                  ),
                                  icon: Icon(
                                    _shown
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 20,
                                    color: f.secondary,
                                  ),
                                )
                              else if (widget.onPaste != null)
                                TextButton(
                                  onPressed: Tactile.button(widget.onPaste),
                                  child: const Text('Paste'),
                                ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing = Icons.chevron_right_rounded,
    this.danger = false,
  });
  final IconData icon, trailing;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return ListTile(
      minTileHeight: 58,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
      horizontalTitleGap: 14,
      leading: Icon(icon, size: 22, color: danger ? f.danger : f.secondary),
      title: Text(
        label,
        style: mona(15.5, weight: 520, color: danger ? f.danger : f.text),
      ),
      trailing: Icon(trailing, size: 20, color: f.secondary),
      onTap: Tactile.button(onTap),
    );
  }
}
