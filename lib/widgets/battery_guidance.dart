import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

const _shownKey = 'citycalls_battery_guidance_shown';

/// Many Android phones (Xiaomi, Oppo, Vivo, Realme, Samsung) stop even a
/// foreground location service under their battery savers, which freezes
/// the customer's live map mid-trip. Shown once, at the first Start Travel:
/// explains the one setting to change and opens the app's settings page.
Future<void> maybeShowBatteryGuidance(BuildContext context) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  const storage = FlutterSecureStorage();
  try {
    if (await storage.read(key: _shownKey) == 'yes') return;
    await storage.write(key: _shownKey, value: 'yes');
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.battery_charging_full_rounded, size: 32),
      title: const Text('Keep live location running'),
      content: const Text(
        'So the customer can track you even when your screen is off, allow '
        'CityCalls Field to run in the background:\n\n'
        'App settings → Battery → choose "Unrestricted" (or "No restrictions" '
        '/ turn off battery optimisation).',
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            Geolocator.openAppSettings();
          },
          child: const Text('Open settings'),
        ),
      ],
    ),
  );
}
