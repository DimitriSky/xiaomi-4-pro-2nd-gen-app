import 'package:flutter/material.dart';

import 'art.dart';
import 'charging.dart';

class Reading extends StatelessWidget {
  const Reading(this.value, {super.key, required this.style});
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 320,
    ),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .25),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    ),
    child: Text(value, key: ValueKey(value), style: style),
  );
}

class BatteryDetails extends StatelessWidget {
  const BatteryDetails(this.stats, {super.key});
  final ChargeStats stats;

  String reading(double? n, String unit) =>
      n == null ? '—' : '${n.toStringAsFixed(2)} $unit';

  Widget metric(String label, String value) => Expanded(
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Reading(
            value,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -.4,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: const TextStyle(color: muted, fontSize: 13)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 17, 14, 17),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(26),
    ),
    child: Column(
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 6, bottom: 17),
          child: Row(
            children: [
              Icon(Icons.battery_full_rounded, color: lime, size: 20),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Battery & charging',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            metric('Voltage', reading(stats.voltage, 'V')),
            metric('Current', reading(stats.current, 'A')),
            metric('Power', reading(stats.watts, 'W')),
          ],
        ),
        const Divider(
          indent: 6,
          endIndent: 6,
          height: 26,
          color: Color(0xff303933),
        ),
        Row(
          children: [
            metric('Health', stats.health == null ? '—' : '${stats.health}%'),
            metric('Cycles', stats.cycles?.toString() ?? '—'),
          ],
        ),
      ],
    ),
  );
}
