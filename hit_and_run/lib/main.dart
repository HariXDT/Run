import 'package:flutter/material.dart';
import 'models.dart';
import 'store.dart';
import 'report_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.i.init();
  runApp(const HitAndRunApp());
}

class HitAndRunApp extends StatelessWidget {
  const HitAndRunApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hit and Run',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFD84315),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<String?> _ask(BuildContext context, String title, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final reports = Store.i.reports;
        return Scaffold(
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/logo.png', height: 32),
                const SizedBox(width: 10),
                const Text('Hit and Run'),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Company name (shown in PDF)',
                icon: const Icon(Icons.business),
                onPressed: () async {
                  final v = await _ask(context, 'Company name', Store.i.company);
                  if (v != null) {
                    Store.i.company = v;
                    await Store.i.save();
                  }
                },
              ),
            ],
          ),
          body: reports.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset('assets/logo.png', height: 120),
                      const SizedBox(height: 12),
                      const Text('No reports yet.\nTap + to start one.', textAlign: TextAlign.center),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: reports.length,
                  itemBuilder: (_, i) {
                    final r = reports[i];
                    final closed = r.items.where((e) => e.closed).length;
                    return ListTile(
                      leading: const Icon(Icons.folder_open),
                      title: Text(r.title),
                      subtitle: Text('${fmtDate(r.created)}  •  ${r.items.length} snags, $closed closed'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: const Text('Delete report?'),
                              content: Text('"${r.title}" and all its snags will be removed.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            Store.i.reports.remove(r);
                            await Store.i.save();
                          }
                        },
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => ReportScreen(report: r)),
                      ),
                    );
                  },
                ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('New report'),
            onPressed: () async {
              final v = await _ask(context, 'Report title', '');
              if (v != null && v.isNotEmpty) {
                Store.i.reports.insert(
                    0, Report(id: Store.i.newId(), title: v, created: DateTime.now()));
                await Store.i.save();
              }
            },
          ),
        );
      },
    );
  }
}
