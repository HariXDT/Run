import 'package:flutter/material.dart';
import 'models.dart';
import 'store.dart';
import 'widgets.dart';
import 'report_screen.dart';

/// Inside a folder: its reports.
class FolderScreen extends StatelessWidget {
  final Folder folder;
  const FolderScreen({super.key, required this.folder});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final reports = folder.reports;
        return Scaffold(
          appBar: AppBar(title: Text(folder.name)),
          body: reports.isEmpty
              ? const Center(
                  child: Text('No reports in this folder.\nTap "New report" to add one.',
                      textAlign: TextAlign.center))
              : ListView.builder(
                  itemCount: reports.length,
                  itemBuilder: (_, i) {
                    final r = reports[i];
                    final closed = r.items.where((e) => e.closed).length;
                    return ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(r.title),
                      subtitle: Text(
                          '${fmtDate(r.created)}  •  ${r.items.length} snags, $closed closed'),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) async {
                          if (v == 'rename') {
                            final n = await askText(context, 'Rename report', initial: r.title);
                            if (n != null && n.trim().isNotEmpty) {
                              r.title = n.trim();
                              await Store.i.save();
                            }
                          } else if (v == 'delete') {
                            final ok = await confirm(context, 'Delete report?',
                                body: '"${r.title}" and all its snags will be removed.');
                            if (ok) {
                              folder.reports.remove(r);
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
                        MaterialPageRoute(builder: (_) => ReportScreen(report: r)),
                      ),
                    );
                  },
                ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('New report'),
            onPressed: () async {
              final v = await askText(context, 'Report title', hint: 'e.g. Plot E inspection');
              if (v != null && v.isNotEmpty) {
                folder.reports.insert(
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
