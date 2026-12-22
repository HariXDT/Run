import 'package:flutter/material.dart';
import 'models.dart';
import 'store.dart';
import 'widgets.dart';
import 'folder_screen.dart';
import 'app_drawer.dart';
import 'quick_settings.dart';
import 'quick_snag.dart';
import 'tracker_screens.dart';
import 'permission_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.i.init();
  await QuickSettings.i.load();
  runApp(const HitAndRunApp());
  // tell the person once if the data file had to be repaired
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final note = Store.i.loadNote;
    if (note != null) {
      messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(note), duration: const Duration(seconds: 10)));
      Store.i.loadNote = null;
    }
  });
}

final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

class HitAndRunApp extends StatelessWidget {
  const HitAndRunApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Run Snag',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFD84315),
        useMaterial3: true,
      ),
      scaffoldMessengerKey: messengerKey,
      home: Store.i.blockedByPermission ? const PermissionGate() : const HomeScreen(),
    );
  }
}

/// Home: list of folders. Each folder holds reports.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final folders = Store.i.folders;
        return DefaultTabController(
          length: 2,
          child: Builder(builder: (context) {
        final tc = DefaultTabController.of(context);
        return Scaffold(
          drawer: const AppDrawer(),
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/logo.png', height: 32),
                const SizedBox(width: 10),
                const Text('Run Snag'),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Quick snag (technician)',
                icon: const Icon(Icons.bolt),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const QuickSnagScreen())),
              ),
              if (!Store.i.external)
                IconButton(
                  tooltip: 'Data is NOT safe from uninstall - tap to enable storage',
                  icon: const Icon(Icons.warning_amber, color: Colors.orange),
                  onPressed: () async {
                    final ok = await Store.i.enablePublicStorage();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(ok
                              ? 'Saving to HitAndRun folder on your phone'
                              : 'Permission not granted - still in app storage')));
                    }
                  },
                ),
              IconButton(
                tooltip: 'Company name (shown in PDF)',
                icon: const Icon(Icons.business),
                onPressed: () async {
                  final v = await askText(context, 'Company name', initial: Store.i.company);
                  if (v != null) {
                    Store.i.company = v;
                    await Store.i.save();
                  }
                },
              ),
            ],
            bottom: const TabBar(tabs: [
              Tab(icon: Icon(Icons.folder_outlined), text: 'Snags'),
              Tab(icon: Icon(Icons.table_chart_outlined), text: 'Fitout'),
            ]),
          ),
          body: TabBarView(children: [
            folders.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset('assets/logo.png', height: 120),
                      const SizedBox(height: 12),
                      const Text('No folders yet.\nTap "New folder" to start.',
                          textAlign: TextAlign.center),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: folders.length,
                  itemBuilder: (_, i) {
                    final f = folders[i];
                    final snags = f.reports.fold<int>(0, (a, r) => a + r.items.length);
                    return ListTile(
                      leading: const Icon(Icons.folder, size: 32),
                      title: Text(f.name),
                      subtitle: Text('${f.reports.length} reports  •  $snags snags'),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) async {
                          if (v == 'rename') {
                            final n = await askText(context, 'Rename folder', initial: f.name);
                            if (n != null && n.isNotEmpty) {
                              f.name = n;
                              await Store.i.save();
                            }
                          } else if (v == 'delete') {
                            final ok = await confirm(context, 'Delete folder "${f.name}"?',
                                body: 'All reports and snags inside it will be removed.');
                            if (ok) {
                              Store.i.folders.remove(f);
                              await Store.i.save();
                            }
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('Rename')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => FolderScreen(folder: f)),
                      ),
                    );
                  },
                ),
            const TrackerListBody(),
          ]),
          floatingActionButton: AnimatedBuilder(
            animation: tc,
            builder: (_, __) => tc.index == 1
                ? FloatingActionButton.extended(
                    icon: const Icon(Icons.add),
                    label: const Text('New tracker'),
                    onPressed: () => newTracker(context),
                  )
                : FloatingActionButton.extended(
            icon: const Icon(Icons.create_new_folder),
            label: const Text('New folder'),
            onPressed: () async {
              final v = await askText(context, 'Folder name', hint: 'e.g. Aria Township');
              if (v != null && v.isNotEmpty) {
                Store.i.folders.insert(
                    0, Folder(id: Store.i.newId(), name: v, created: DateTime.now()));
                await Store.i.save();
              }
            },
          ),
          ),
        );
          }),
        );
      },
    );
  }
}
