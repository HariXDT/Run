import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'main.dart' show HomeScreen;
import 'store.dart';

/// Shown instead of an empty app when your data is in the HitAndRun folder
/// but the phone's "All files access" is off. Nothing is deleted or overwritten.
class PermissionGate extends StatefulWidget {
  const PermissionGate({super.key});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate> with WidgetsBindingObserver {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // coming back from the phone's settings page: check again
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check(ask: false);
  }

  Future<void> _check({required bool ask}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await Store.i.enablePublicStorage(ask: ask);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const HomeScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.folder_special, size: 72),
                const SizedBox(height: 16),
                const Text('Your data is safe',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                const Text(
                  'Your snags and photos are in the HitAndRun folder on this phone. '
                  'Hit and Run needs "All files access" once, to bring them back into the app. '
                  'Nothing has been deleted.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _check(ask: true),
                    icon: const Icon(Icons.lock_open),
                    label: const Text('Allow access'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: openAppSettings,
                    icon: const Icon(Icons.settings),
                    label: const Text('Open phone settings'),
                  ),
                ),
                if (_busy)
                  const Padding(padding: EdgeInsets.only(top: 16), child: CircularProgressIndicator()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
