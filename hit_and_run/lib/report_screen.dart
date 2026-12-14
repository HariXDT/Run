import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'store.dart';
import 'item_screen.dart';
import 'export.dart';
import 'photo_tools.dart';
import 'quick_settings.dart';
import 'widgets.dart';

class ReportScreen extends StatefulWidget {
  final Report report;
  final bool fitout; // true = Fitout report (BEFORE / AFTER) instead of a snag list
  const ReportScreen({super.key, required this.report, this.fitout = false});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  String filter = 'All';
  bool busy = false;
  final Set<String> _collapsed = {}; // areas folded shut

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Excel / PDF of the whole report, or of one area. Asks for the photo quality first.
  Future<void> _exportWith({required bool pdf, String? area}) async {
    if (busy) return; // one export at a time
    final what = pdf ? 'PDF' : 'Excel';
    final o = await askExportOptions(context,
        title: area == null ? 'Export $what' : 'Export area as $what',
        subtitle: area == null ? widget.report.title : 'Area: $area');
    if (o == null || !mounted) return;
    QuickSettings.i.exportQuality = o.quality.name;
    QuickSettings.i.save();
    setState(() => busy = true);
    try {
      final ok = pdf
          ? await exportPdf(widget.report, o, area: area, fitout: widget.fitout)
          : await exportExcel(widget.report, o, area: area, fitout: widget.fitout);
      if (mounted && ok && o.saveAs) _toast('Saved');
    } catch (e) {
      if (mounted) _toast('Export failed: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _renameReport() async {
    final n = await askText(context, 'Rename report', initial: widget.report.title);
    if (n != null && n.trim().isNotEmpty && n.trim() != widget.report.title) {
      widget.report.title = n.trim();
      await Store.i.save();
    }
  }

  // ---------- managing snags ----------
  Future<void> _toggleClosed(Item it) async {
    if (!it.closed) {
      it.desnagDate ??= DateTime.now();
      await Store.i.save();
      return;
    }
    final ok = await confirm(
        context, widget.fitout ? 'Mark this item as pending?' : 'Reopen this snag?',
        body: widget.fitout
            ? 'The AFTER photo and date will be cleared.'
            : 'The de-snagging photo and date will be cleared.');
    if (!ok) return;
    final p = it.desnagPhoto;
    it.desnagPhoto = null;
    it.desnagDate = null;
    Store.i.deletePhotoFile(p);
    await Store.i.save();
  }

  Future<void> _deleteItem(Item it) async {
    final list = widget.report.items;
    final idx = list.indexOf(it);
    if (idx < 0) return;
    list.removeAt(idx);
    await Store.i.save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(widget.fitout ? 'Item deleted' : 'Snag deleted'),
      action: SnackBarAction(
        label: 'UNDO',
        onPressed: () {
          list.insert(idx.clamp(0, list.length), it);
          Store.i.save();
        },
      ),
    ));
  }

  Future<void> _moveItem(Item it) async {
    final r = widget.report;
    final pick = await showDialog<String>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Move to area'),
        children: [
          for (final f in r.folders)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, f),
              child: Text(f),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('No area (ungrouped)'),
          ),
        ],
      ),
    );
    if (pick == null) return;
    it.folder = pick;
    await Store.i.save();
  }

  /// Hold a snag: quick actions.
  Future<void> _itemActions(Item it) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(it.description.isEmpty ? '(no description)' : it.description,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit'),
                onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(
                leading: Icon(it.closed ? Icons.replay : Icons.check_circle_outline),
                title: Text(widget.fitout
                    ? (it.closed ? 'Mark as pending' : 'Mark as done')
                    : (it.closed ? 'Reopen (mark Open)' : 'Mark as Closed')),
                onTap: () => Navigator.pop(ctx, 'status')),
            if (widget.fitout)
              ListTile(
                  leading: const Icon(Icons.add_a_photo_outlined),
                  title: const Text('Add AFTER photo'),
                  onTap: () => Navigator.pop(ctx, 'after')),
            ListTile(
                leading: const Icon(Icons.drive_file_move_outline),
                title: const Text('Move to another area'),
                onTap: () => Navigator.pop(ctx, 'move')),
            ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Delete', style: TextStyle(color: Colors.red)),
                onTap: () => Navigator.pop(ctx, 'delete')),
          ],
        ),
      ),
    );
    if (act == null || !mounted) return;
    switch (act) {
      case 'edit':
        _openItem(it);
      case 'after':
        _openItem(it, tab: 1);
      case 'status':
        await _toggleClosed(it);
      case 'move':
        await _moveItem(it);
      case 'delete':
        if (await confirm(context, 'Delete this ${widget.fitout ? 'item' : 'snag'}?')) {
          await _deleteItem(it);
        }
    }
  }

  /// Hold an area and drag it to a new place. This is also the order in Excel and PDF.
  Future<void> _arrangeAreas() async {
    final r = widget.report;
    if (r.folders.length < 2) {
      _toast('Add at least two areas to arrange them');
      return;
    }
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Arrange areas',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Hold an area, then slide it up or down.',
                        style: TextStyle(color: Colors.grey)),
                  ),
                ),
                Flexible(
                  child: ReorderableListView(
                    shrinkWrap: true,
                    onReorder: (a, b) async {
                      if (b > a) b -= 1;
                      final f = r.folders.removeAt(a);
                      r.folders.insert(b, f);
                      setS(() {});
                      await Store.i.save();
                    },
                    children: [
                      for (final f in r.folders)
                        ListTile(
                          key: ValueKey('area_$f'),
                          leading: const Icon(Icons.drag_handle),
                          title: Text(f),
                          trailing: Text('${r.items.where((e) => e.folder == f).length}'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _swipeBg(Color color, IconData icon, String text, Alignment align) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
        alignment: align,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 8),
            Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
      );

  Future<void> _newFolder() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('New area'),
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
            .showSnackBar(const SnackBar(content: Text('That area already exists.')));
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
        title: Text('Delete area "$f"?'),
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

  Widget _photoOf(Item it, {double? size, int cache = 300}) {
    if (it.photos.isEmpty) {
      return Container(
        width: size,
        height: size,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Icon(Icons.image_not_supported_outlined),
      );
    }
    return Image.file(
      File(Store.i.photoPath(it.photos.first)),
      width: size,
      height: size,
      fit: BoxFit.cover,
      cacheWidth: cache,
      errorBuilder: (_, __, ___) => Container(
        width: size,
        height: size,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Icon(Icons.broken_image_outlined),
      ),
    );
  }

  void _openItem(Item it, {int tab = 0}) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ItemScreen(report: widget.report, item: it)),
      );

  /// Fitout preview: BEFORE photo on the left, AFTER photo on the right.
  Widget _prePost(Item it, {double? width, double? height}) {
    final scheme = Theme.of(context).colorScheme;
    Widget half(String? name, IconData empty, String tag) => Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              name == null
                  ? Container(
                      color: scheme.surfaceContainerHighest,
                      child: Icon(empty, size: 20),
                    )
                  : Image.file(
                      File(Store.i.photoPath(name)),
                      fit: BoxFit.cover,
                      cacheWidth: 400,
                      errorBuilder: (_, __, ___) => Container(
                        color: scheme.surfaceContainerHighest,
                        child: const Icon(Icons.broken_image_outlined),
                      ),
                    ),
              Positioned(
                left: 3,
                bottom: 3,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                      color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                  child: Text(tag,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
    final row = Row(
      children: [
        half(it.photos.isEmpty ? null : it.photos.first, Icons.photo_outlined, 'BEFORE'),
        const SizedBox(width: 2),
        half(it.desnagPhoto, Icons.hourglass_empty, 'AFTER'),
      ],
    );
    return width == null ? row : SizedBox(width: width, height: height, child: row);
  }

  /// Slide right = close / reopen, slide left = delete. Hold = more actions.
  Widget _listItem(Item it, int sr) {
    return Dismissible(
      key: ValueKey('snag_${it.id}'),
      background: it.closed
          ? _swipeBg(Colors.orange.shade700, Icons.replay, widget.fitout ? 'Pending' : 'Reopen',
              Alignment.centerLeft)
          : _swipeBg(Colors.green.shade700, Icons.check, widget.fitout ? 'Done' : 'Close',
              Alignment.centerLeft),
      secondaryBackground:
          _swipeBg(Colors.red.shade700, Icons.delete, 'Delete', Alignment.centerRight),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          await _toggleClosed(it);
          return false; // the snag stays in the list
        }
        return confirm(context, 'Delete this ${widget.fitout ? 'item' : 'snag'}?');
      },
      onDismissed: (_) => _deleteItem(it),
      child: _listCard(it, sr),
    );
  }

  Widget _listCard(Item it, int sr) {
    final sub = [
      it.trade,
      if (it.location.isNotEmpty) it.location,
      if (it.priority.isNotEmpty) it.priority,
      fmtDate(it.date),
    ].join('  •  ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openItem(it),
        onLongPress: () => _itemActions(it),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: widget.fitout
                      ? _prePost(it, width: 118, height: 78)
                      : _photoOf(it, size: 78)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$sr. ${it.description.isEmpty ? '(no description)' : it.description}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
                    const SizedBox(height: 6),
                    StatusBadge(closed: it.closed, fitout: widget.fitout),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gridItem(Item it, int sr) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        onTap: () => _openItem(it),
        onLongPress: () => _itemActions(it),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.fitout) _prePost(it) else _photoOf(it, cache: 500),
                  Positioned(
                      top: 6,
                      right: 6,
                      child: StatusBadge(closed: it.closed, fitout: widget.fitout)),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(
                          color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                      child: Text('$sr',
                          style: const TextStyle(color: Colors.white, fontSize: 11)),
                    ),
                  ),
                  if (it.location.isNotEmpty && !widget.fitout)
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                              color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                          child: Text(it.location,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 11)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(it.description.isEmpty ? '(no description)' : it.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(
                      widget.fitout && it.location.isNotEmpty
                          ? '${it.location}  •  ${fmtDate(it.date)}'
                          : '${it.trade}  •  ${fmtDate(it.date)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Theme.of(context).hintColor, fontSize: 11)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    return ListenableBuilder(
      listenable: Listenable.merge([Store.i, QuickSettings.i]),
      builder: (context, _) {
        final grid = QuickSettings.i.gridView;
        bool pass(Item e) {
          if (filter == 'Open') return !e.closed;
          if (filter == 'Closed') return e.closed;
          return true;
        }

        final ordered = r.ordered;
        final closed = r.items.where((e) => e.closed).length;
        final slivers = <Widget>[];
        for (final g in r.groups(includeEmpty: true)) {
          final shown = g.value.where(pass).toList();
          if (filter != 'All' && shown.isEmpty) continue;
          final isFolder = g.key != kUngrouped;
          final folded = _collapsed.contains(g.key);
          final hasItems = g.value.isNotEmpty;
          slivers.add(SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: InkWell(
                  onTap: () =>
                      setState(() => folded ? _collapsed.remove(g.key) : _collapsed.add(g.key)),
                  onLongPress: r.folders.length > 1 ? _arrangeAreas : null,
                  child: SizedBox(
                    height: 50,
                    child: Row(
                      children: [
                        const SizedBox(width: 6),
                        AnimatedRotation(
                          turns: folded ? -0.25 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: const Icon(Icons.expand_more),
                        ),
                        const SizedBox(width: 4),
                        Icon(isFolder ? Icons.folder : Icons.folder_off_outlined, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('${g.key}  (${g.value.length})',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        if (hasItems || isFolder || r.folders.length > 1)
                          PopupMenuButton<String>(
                            tooltip: 'Area options',
                            onSelected: (v) {
                              if (v == 'xlsx') _exportWith(pdf: false, area: g.key);
                              if (v == 'pdf') _exportWith(pdf: true, area: g.key);
                              if (v == 'arrange') _arrangeAreas();
                              if (v == 'delete') _deleteFolder(g.key);
                            },
                            itemBuilder: (_) => [
                              if (hasItems)
                                const PopupMenuItem(
                                    value: 'xlsx',
                                    child: ListTile(
                                        leading: Icon(Icons.table_chart),
                                        title: Text('Export this area (Excel)'))),
                              if (hasItems)
                                const PopupMenuItem(
                                    value: 'pdf',
                                    child: ListTile(
                                        leading: Icon(Icons.picture_as_pdf),
                                        title: Text('Export this area (PDF)'))),
                              if (r.folders.length > 1)
                                const PopupMenuItem(
                                    value: 'arrange',
                                    child: ListTile(
                                        leading: Icon(Icons.swap_vert),
                                        title: Text('Arrange areas'))),
                              if (isFolder)
                                const PopupMenuItem(
                                    value: 'delete',
                                    child: ListTile(
                                        leading: Icon(Icons.delete_outline),
                                        title: Text('Delete area'))),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ));
          if (shown.isEmpty || folded) continue;
          if (grid) {
            slivers.add(SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.76,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) => _gridItem(shown[i], ordered.indexOf(shown[i]) + 1),
                  childCount: shown.length,
                ),
              ),
            ));
          } else {
            slivers.add(SliverPadding(
              padding: const EdgeInsets.only(top: 4),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (_, i) => _listItem(shown[i], ordered.indexOf(shown[i]) + 1),
                  childCount: shown.length,
                ),
              ),
            ));
          }
        }
        slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 96)));

        return Scaffold(
          appBar: AppBar(
            title: Text(r.title),
            actions: [
              IconButton(
                tooltip: grid ? 'Show as list' : 'Show as boxes',
                icon: Icon(grid ? Icons.view_list : Icons.grid_view),
                onPressed: () {
                  QuickSettings.i.gridView = !QuickSettings.i.gridView;
                  QuickSettings.i.save();
                },
              ),
              IconButton(
                tooltip: 'New area',
                icon: const Icon(Icons.create_new_folder),
                onPressed: _newFolder,
              ),
              IconButton(
                tooltip: 'Export Excel',
                icon: const Icon(Icons.table_chart),
                onPressed: busy ? null : () => _exportWith(pdf: false),
              ),
              IconButton(
                tooltip: 'Export PDF',
                icon: const Icon(Icons.picture_as_pdf),
                onPressed: busy ? null : () => _exportWith(pdf: true),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) {
                  if (v == 'rename') _renameReport();
                  if (v == 'arrange') _arrangeAreas();
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                      value: 'rename',
                      child: ListTile(
                          leading: Icon(Icons.edit_outlined), title: Text('Rename report'))),
                  if (r.folders.length > 1)
                    const PopupMenuItem(
                        value: 'arrange',
                        child: ListTile(
                            leading: Icon(Icons.swap_vert), title: Text('Arrange areas'))),
                ],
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
                        showSelectedIcon: false,
                        segments: ['All', 'Open', 'Closed']
                            .map((e) => ButtonSegment(
                                value: e,
                                label: Text(widget.fitout
                                    ? (e == 'Open' ? 'Pending' : e == 'Closed' ? 'Done' : e)
                                    : e)))
                            .toList(),
                        selected: {filter},
                        onSelectionChanged: (s) => setState(() => filter = s.first),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('$closed/${r.items.length} ${widget.fitout ? 'done' : 'closed'}'),
                  ],
                ),
              ),
              Expanded(
                child: r.items.isEmpty || slivers.length <= 1
                    ? Center(child: Text(widget.fitout ? 'No items here.' : 'No snags here.'))
                    : CustomScrollView(slivers: slivers),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add_a_photo),
            label: Text(widget.fitout ? 'Add item' : 'Add snag'),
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
