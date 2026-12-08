import 'package:flutter/material.dart';
import 'models.dart';
import 'quick_report_screen.dart';
import 'store.dart';
import 'widgets.dart';

/// Technician mode home: your saved quick reports. Each report holds many snags.
class QuickSnagScreen extends StatelessWidget {
  const QuickSnagScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final reports = Store.i.quickReports;
        return Scaffold(
          appBar: AppBar(title: const Text('Quick snag')),
          body: reports.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No quick reports yet.\nTap "New report", then add snags:\nphoto + issue + tower, area, location.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: reports.length,
                  itemBuilder: (_, i) {
                    final r = reports[i];
                    return ListTile(
                      leading: const Icon(Icons.bolt, size: 30),
                      title: Text(r.title),
                      subtitle: Text(
                          '${r.snags.length} snags  •  ${r.snags.where((e) => !e.closed).length} open  •  ${fmtDate(r.created)}'),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) async {
                          if (v == 'rename') {
                            final n = await askText(context, 'Rename report', initial: r.title);
                            if (n != null && n.isNotEmpty) {
                              r.title = n;
                              await Store.i.save();
                            }
                          } else if (v == 'delete') {
                            final ok = await confirm(context, 'Delete "${r.title}"?',
                                body: 'All ${r.snags.length} snags and their photos will be removed.');
                            if (ok) {
                              for (final s in r.snags) {
                                Store.i.deletePhotoFile(s.photo);
                              }
                              Store.i.quickReports.remove(r);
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
                        MaterialPageRoute(builder: (_) => QuickReportScreen(report: r)),
                      ),
                    );
                  },
                ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('New report'),
            onPressed: () async {
              final v = await askText(context, 'Report name',
                  initial: 'Snags ${fmtDate(DateTime.now())}', hint: 'e.g. Tower B walk');
              if (v != null && v.isNotEmpty) {
                final r = QuickReport(id: Store.i.newId(), title: v, created: DateTime.now());
                Store.i.quickReports.insert(0, r);
                await Store.i.save();
                if (context.mounted) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => QuickReportScreen(report: r)),
                  );
                }
              }
            },
          ),
        );
      },
    );
  }
}
