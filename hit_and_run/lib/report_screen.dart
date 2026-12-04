import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'store.dart';
import 'item_screen.dart';
import 'export.dart';

class ReportScreen extends StatefulWidget {
  final Report report;
  const ReportScreen({super.key, required this.report});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  String filter = 'All';
  bool busy = false;

  Future<void> _export(Future<void> Function(Report) fn) async {
    setState(() => busy = true);
    try {
      await fn(widget.report);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _newFolder() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('New folder'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Plot E')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('Create')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    if (name == kUngrouped || widget.report.folders.contains(name)) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('That folder already exists.')));
      }
      return;
    }
    widget.report.folders.add(name);
    await Store.i.save();
  }

  Future<void> _deleteFolder(String f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Delete folder "$f"?'),
        content: const Text('Snags inside it are kept and moved to Ungrouped Items.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      for (final it in widget.report.items) {
        if (it.folder == f) it.folder = '';
      }
      widget.report.folders.remove(f);
      await Store.i.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        bool pass(Item e) {
          if (filter == 'Open') return !e.closed;
          if (filter == 'Closed') return e.closed;
          return true;
        }

        final ordered = r.ordered;
        final closed = r.items.where((e) => e.closed).length;
        final children = <Widget>[];
        for (final g in r.groups(includeEmpty: true)) {
          final shown = g.value.where(pass).toList();
          if (filter != 'All' && shown.isEmpty) continue;
          final isFolder = g.key != kUngrouped;
          children.add(Container(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            padding: const EdgeInsets.only(left: 16, right: 4),
            height: 44,
            child: Row(
              children: [
                Icon(isFolder ? Icons.folder : Icons.folder_off_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${g.key}  (${g.value.length})',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                if (isFolder)
                  PopupMenuButton<String>(
                    onSelected: (_) => _deleteFolder(g.key),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'delete', child: Text('Delete folder')),
                    ],
                  ),
              ],
            ),
          ));
          for (final it in shown) {
            final sr = ordered.indexOf(it) + 1;
            children.add(ListTile(
              leading: SizedBox(
                width: 56,
                height: 56,
                child: it.photos.isEmpty
                    ? const Icon(Icons.image_not_supported)
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.file(
                          File(Store.i.photoPath(it.photos.first)),
                          fit: BoxFit.cover,
                          cacheWidth: 200,
                          errorBuilder: (_, __, ___) => const Icon(Icons.broken_image),
                        ),
                      ),
              ),
              title: Text('$sr. ${it.description.isEmpty ? '(no description)' : it.description}',
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                it.trade,
                if (it.location.isNotEmpty) it.location,
                if (it.priority.isNotEmpty) it.priority,
                fmtDate(it.date),
              ].join('  •  ')),
              trailing: Chip(
                label: Text(it.closed ? 'Closed' : 'Open'),
                backgroundColor: it.closed ? Colors.green.shade100 : Colors.orange.shade100,
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ItemScreen(report: r, item: it)),
              ),
            ));
          }
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(r.title),
            actions: [
              IconButton(
                tooltip: 'New folder',
                icon: const Icon(Icons.create_new_folder),
                onPressed: _newFolder,
              ),
              IconButton(
                tooltip: 'Export Excel',
                icon: const Icon(Icons.table_chart),
                onPressed: busy ? null : () => _export(exportExcel),
              ),
              IconButton(
                tooltip: 'Export PDF',
                icon: const Icon(Icons.picture_as_pdf),
                onPressed: busy ? null : () => _export(exportPdf),
              ),
            ],
            bottom: busy
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(4),
                    child: LinearProgressIndicator(),
                  )
                : null,
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        segments: ['All', 'Open', 'Closed']
                            .map((e) => ButtonSegment(value: e, label: Text(e)))
                            .toList(),
                        selected: {filter},
                        onSelectionChanged: (s) => setState(() => filter = s.first),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('$closed/${r.items.length} closed'),
                  ],
                ),
              ),
              Expanded(
                child: children.isEmpty
                    ? const Center(child: Text('No snags here.'))
                    : ListView(children: children),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add_a_photo),
            label: const Text('Add snag'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ItemScreen(report: r)),
            ),
          ),
        );
      },
    );
  }
}
