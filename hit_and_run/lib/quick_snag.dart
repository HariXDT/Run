import 'package:flutter/material.dart';
import 'models.dart';
import 'quick_report_screen.dart';
import 'store.dart';
import 'widgets.dart';

/// Which folder should this report be in? Returns the folder id ('' = no folder),
/// or null if the person cancelled.
Future<String?> _pickFolder(BuildContext context, {String current = ''}) async {
  final pick = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Move to folder'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, ''),
          child: const Row(children: [
            Icon(Icons.folder_off_outlined),
            SizedBox(width: 12),
            Text('No folder'),
          ]),
        ),
        for (final f in Store.i.quickFolders)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, f.id),
            child: Row(children: [
              Icon(Icons.folder, color: f.id == current ? Colors.orange : null),
              const SizedBox(width: 12),
              Flexible(child: Text(f.name)),
            ]),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, '__new__'),
          child: const Row(children: [
            Icon(Icons.create_new_folder_outlined),
            SizedBox(width: 12),
            Text('New folder...'),
          ]),
        ),
      ],
    ),
  );
  if (pick != '__new__') return pick;
  if (!context.mounted) return null;
  final f = await _newFolder(context);
  return f?.id;
}

Future<QuickFolder?> _newFolder(BuildContext context) async {
  final n = await askText(context, 'Folder name', hint: 'e.g. Tower B');
  if (n == null || n.trim().isEmpty) return null;
  final f = QuickFolder(id: Store.i.newId(), name: n.trim(), created: DateTime.now());
  Store.i.quickFolders.add(f);
  await Store.i.save();
  return f;
}

Future<void> _newReport(BuildContext context, {String folderId = ''}) async {
  final v = await askText(context, 'Report name',
      initial: 'Snags ${fmtDate(DateTime.now())}', hint: 'e.g. Tower B walk');
  if (v == null || v.trim().isEmpty) return;
  final r = QuickReport(
      id: Store.i.newId(), title: v.trim(), created: DateTime.now(), folderId: folderId);
  Store.i.quickReports.insert(0, r);
  await Store.i.save();
  if (context.mounted) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => QuickReportScreen(report: r)));
  }
}

Future<void> _renameFolder(BuildContext context, QuickFolder f) async {
  final n = await askText(context, 'Rename folder', initial: f.name);
  if (n != null && n.trim().isNotEmpty) {
    f.name = n.trim();
    await Store.i.save();
  }
}

/// Deleting a folder never deletes its reports - they go back to the main list.
Future<bool> _deleteFolder(BuildContext context, QuickFolder f) async {
  final inside = Store.i.quickReports.where((r) => r.folderId == f.id).length;
  final ok = await confirm(context, 'Delete folder "${f.name}"?',
      body: inside == 0
          ? 'The folder is empty.'
          : 'Its $inside reports are NOT deleted. They move back to the main list.');
  if (!ok) return false;
  for (final r in Store.i.quickReports) {
    if (r.folderId == f.id) r.folderId = '';
  }
  Store.i.quickFolders.remove(f);
  await Store.i.save();
  return true;
}

Widget _reportTile(BuildContext context, QuickReport r) {
  final open = r.snags.where((e) => !e.closed).length;
  return ListTile(
    leading: const Icon(Icons.bolt, size: 30),
    title: Text(r.title),
    subtitle: Text('${r.snags.length} snags  •  $open open  •  ${fmtDate(r.created)}'),
    trailing: PopupMenuButton<String>(
      onSelected: (v) async {
        if (v == 'rename') {
          final n = await askText(context, 'Rename report', initial: r.title);
          if (n != null && n.trim().isNotEmpty) {
            r.title = n.trim();
            await Store.i.save();
          }
        } else if (v == 'move') {
          final id = await _pickFolder(context, current: r.folderId);
          if (id != null) {
            r.folderId = id;
            await Store.i.save();
          }
        } else if (v == 'delete') {
          if (!context.mounted) return;
          final ok = await confirm(context, 'Delete "${r.title}"?',
              body: 'All ${r.snags.length} snags and their photos will be removed.');
          if (ok) {
            for (final s in r.snags) {
              Store.i.deletePhotoFile(s.photo);
              Store.i.deletePhotoFile(s.closePhoto);
            }
            Store.i.quickReports.remove(r);
            await Store.i.save();
          }
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'rename', child: Text('Rename')),
        PopupMenuItem(
            value: 'move',
            child: Text(r.folderId.isEmpty ? 'Move to folder' : 'Move to another folder')),
        const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    ),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => QuickReportScreen(report: r)),
    ),
  );
}

/// Technician mode home: folders on top, then the reports that are not in a folder.
class QuickSnagScreen extends StatelessWidget {
  const QuickSnagScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final folders = Store.i.quickFolders;
        final ids = folders.map((f) => f.id).toSet();
        // a report whose folder no longer exists is shown as "not in a folder"
        final loose = Store.i.quickReports.where((r) => !ids.contains(r.folderId)).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Quick snag')),
          body: (folders.isEmpty && loose.isEmpty)
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No quick reports yet.\nTap "New report", then add snags.\nUse the folder button to keep reports tidy.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 140),
                  children: [
                    for (final f in folders) _folderTile(context, f),
                    if (folders.isNotEmpty && loose.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                        child: Text('REPORTS',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                      ),
                    for (final r in loose) _reportTile(context, r),
                  ],
                ),
          floatingActionButton: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FloatingActionButton.small(
                heroTag: 'quick_new_folder',
                tooltip: 'New folder',
                onPressed: () => _newFolder(context),
                child: const Icon(Icons.create_new_folder),
              ),
              const SizedBox(height: 12),
              FloatingActionButton.extended(
                heroTag: 'quick_new_report',
                icon: const Icon(Icons.add),
                label: const Text('New report'),
                onPressed: () => _newReport(context),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _folderTile(BuildContext context, QuickFolder f) {
    final inside = Store.i.quickReports.where((r) => r.folderId == f.id).toList();
    final open = inside.fold<int>(0, (a, r) => a + r.snags.where((e) => !e.closed).length);
    return ListTile(
      leading: const Icon(Icons.folder, size: 34, color: Colors.amber),
      title: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('${inside.length} reports  •  $open open snags'),
      trailing: PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'rename') _renameFolder(context, f);
          if (v == 'delete') _deleteFolder(context, f);
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'rename', child: Text('Rename folder')),
          PopupMenuItem(value: 'delete', child: Text('Delete folder')),
        ],
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => QuickFolderScreen(folder: f)),
      ),
    );
  }
}

/// The reports inside one folder.
class QuickFolderScreen extends StatelessWidget {
  final QuickFolder folder;
  const QuickFolderScreen({super.key, required this.folder});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final reports = Store.i.quickReports.where((r) => r.folderId == folder.id).toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(folder.name),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'rename') _renameFolder(context, folder);
                  if (v == 'delete') {
                    if (await _deleteFolder(context, folder) && context.mounted) {
                      Navigator.pop(context);
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename folder')),
                  PopupMenuItem(value: 'delete', child: Text('Delete folder')),
                ],
              ),
            ],
          ),
          body: reports.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'This folder is empty.\nTap "New report", or use "Move to folder" on a report.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [for (final r in reports) _reportTile(context, r)],
                ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('New report'),
            onPressed: () => _newReport(context, folderId: folder.id),
          ),
        );
      },
    );
  }
}
