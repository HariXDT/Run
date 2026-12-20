import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'notes_screen.dart';
import 'quick_snag.dart';
import 'settings_screen.dart';

/// Slide-in menu: Home, Quick snag, Settings, App version, About us.
class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Image.asset('assets/logo.png', height: 64),
                  const SizedBox(height: 12),
                  const Text('Run Snag',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const Text('Snag & de-snagging photo reports'),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('Home'),
              onTap: () => Navigator.pop(context),
            ),
            ListTile(
              leading: const Icon(Icons.bolt),
              title: const Text('Quick snag (technician)'),
              subtitle: const Text('Photo + details, send to WhatsApp'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                    context, MaterialPageRoute(builder: (_) => const QuickSnagScreen()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.sticky_note_2_outlined),
              title: const Text('Notes'),
              subtitle: const Text('A simple notepad and to-do list'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                    context, MaterialPageRoute(builder: (_) => const NotesScreen()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Settings'),
              subtitle: const Text('Backup, storage, auto-save, export'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                    context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
              },
            ),
            FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (_, snap) {
                final p = snap.data;
                return ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('App version'),
                  subtitle: Text(p == null
                      ? '...'
                      : 'Version ${p.version} (build ${p.buildNumber})'),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.groups_outlined),
              title: const Text('About us'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                    context, MaterialPageRoute(builder: (_) => const AboutScreen()));
              },
            ),
            const Spacer(),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Made with care by HariXD',
                  style: TextStyle(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  // Edit this text any time.
  static const String aboutText =
      'Run Snag is a simple, fast snag and de-snagging report app built for '
      'site engineers and supervisors.\n\n'
      'Walk the site, snap photos, mark them up with a finger, note the trade '
      '(MEP or Civil), priority and description, then come back later and add '
      'the de-snagging photo, date and remark. When you are done, export a '
      'clean Excel sheet or a photo PDF and send it to your team in seconds.\n\n'
      'Why we built it\n'
      'Snag lists are usually messy: photos in the gallery, notes in chat, '
      'details in spreadsheets. Run Snag keeps everything for a snag in one '
      'place, organised by folder, report and area.\n\n'
      'Your data stays yours\n'
      'No account, no ads and no cloud upload. Your reports and photos are '
      'stored on your phone, with a second copy in the HitAndRun folder, so they '
      'are still there after an app update.\n\n'
      'Built by HariXD. Feedback and ideas are always welcome.';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About us')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(child: Image.asset('assets/logo.png', height: 110)),
          const SizedBox(height: 12),
          const Center(
            child: Text('Run Snag',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 20),
          const Text(aboutText, style: TextStyle(fontSize: 16, height: 1.45)),
        ],
      ),
    );
  }
}
