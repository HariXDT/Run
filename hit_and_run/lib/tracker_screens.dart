import 'package:flutter/material.dart';
import 'models.dart';
import 'photo_tools.dart';
import 'store.dart';
import 'tracker_export.dart';
import 'utils.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- helpers

String _typeLabel(String t) => switch (t) {
      'date' => 'Date',
      'text' => 'Text',
      'number' => 'Number',
      _ => 'Mark (you choose what it says)',
    };

String _show(TrackerColumn c, String v) {
  if (v.isEmpty) return '';
  if (c.type == 'date') {
    final d = DateTime.tryParse(v);
    return d == null ? v : fmtDate(d);
  }
  return v;
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void _setCell(TrackerRow row, TrackerColumn col, String v) {
  v = v.trim();
  if (v.isEmpty) {
    row.cells.remove(col.id);
  } else {
    row.cells[col.id] = v;
  }
}

/// The flat name used in titles (value of the first column).
String _rowName(Tracker t, TrackerRow r) {
  if (t.columns.isEmpty) return 'Flat';
  final v = t.cell(r, t.columns.first.id);
  return v.isEmpty ? 'Flat' : v;
}

/// Lets the person decide a cell's value. Returns the new value ('' = blank),
/// or null if cancelled.
Future<String?> pickCellValue(
    BuildContext context, TrackerColumn col, String title, String current) async {
  if (col.type == 'mark') return _pickMark(context, col, title, current);
  if (col.type == 'date') return _pickDateValue(context, title, current);
  return askText(context, title, initial: current, hint: col.name);
}

Future<String?> _pickMark(
    BuildContext context, TrackerColumn col, String title, String current) {
  final tc = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        Future<void> use(String v) async {
          v = v.trim();
          if (v.isEmpty) return;
          if (!col.choices.any((c) => c.toLowerCase() == v.toLowerCase())) {
            col.choices.add(v);
            await Store.i.save();
          }
          if (ctx.mounted) Navigator.pop(ctx, v);
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                if (col.choices.isEmpty)
                  Text(
                    'It is blank. Type what you want to mark it with, for example Yes, Done or In progress. '
                    'It is kept here so you can tap it next time.',
                    style: TextStyle(color: Theme.of(ctx).hintColor),
                  )
                else ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final ch in List.of(col.choices))
                        GestureDetector(
                          onLongPress: () async {
                            if (await confirm(ctx, 'Remove "$ch" from the quick choices?',
                                body: 'Flats already marked "$ch" keep it.')) {
                              col.choices.remove(ch);
                              await Store.i.save();
                              setS(() {});
                            }
                          },
                          child: ChoiceChip(
                            label: Text(ch),
                            selected: ch.toLowerCase() == current.toLowerCase(),
                            onSelected: (_) => Navigator.pop(ctx, ch),
                          ),
                        ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Long-press a choice to remove it from this list.',
                        style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: tc,
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: use,
                        decoration: const InputDecoration(
                            labelText: 'Mark it with...', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: () => use(tc.text), child: const Text('Use')),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => Navigator.pop(ctx, ''),
                    icon: const Icon(Icons.backspace_outlined),
                    label: const Text('Clear (leave blank)'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<String?> _pickDateValue(BuildContext context, String title, String current) async {
  final act = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(
              leading: const Icon(Icons.event),
              title: const Text('Pick a date'),
              onTap: () => Navigator.pop(ctx, 'pick')),
          ListTile(
              leading: const Icon(Icons.today),
              title: const Text('Today'),
              onTap: () => Navigator.pop(ctx, 'today')),
          ListTile(
              leading: const Icon(Icons.backspace_outlined),
              title: const Text('Clear (leave blank)'),
              onTap: () => Navigator.pop(ctx, 'clear')),
        ],
      ),
    ),
  );
  if (act == null) return null;
  if (act == 'clear') return '';
  if (act == 'today') return _iso(DateTime.now());
  if (!context.mounted) return null;
  final d = await showDatePicker(
    context: context,
    initialDate: DateTime.tryParse(current) ?? DateTime.now(),
    firstDate: DateTime(2020),
    lastDate: DateTime(2100),
  );
  return d == null ? null : _iso(d);
}

Future<ExportOptions?> _askShare(BuildContext context, String title) =>
    showDialog<ExportOptions>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: const Text('Share it, or save it to Google Drive or a folder.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(ctx, const ExportOptions(PhotoQuality.original, saveAs: true)),
            icon: const Icon(Icons.add_to_drive),
            label: const Text('Drive / folder'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, const ExportOptions(PhotoQuality.original)),
            icon: const Icon(Icons.share),
            label: const Text('Share'),
          ),
        ],
      ),
    );

/// New tracker: asks for a name, then how to start.
Future<void> newTracker(BuildContext context) async {
  final name = await askText(context, 'Wing / tracker name', hint: 'e.g. D - Wing');
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
                title: Text('Start with', style: TextStyle(fontWeight: FontWeight.bold))),
            ListTile(
              leading: const Icon(Icons.table_chart),
              title: const Text('Fitout status sheet'),
              subtitle: const Text(
                  'Flat No., Document, Carpentry, Civil, POP/Falls ceiling, Electrical, Painting, End Date, Remarks'),
              onTap: () => Navigator.pop(ctx, 'fitout'),
            ),
            ListTile(
              leading: const Icon(Icons.table_rows_outlined),
              title: const Text('Blank table'),
              subtitle: const Text('Only a Flat No. column. Add your own columns.'),
              onTap: () => Navigator.pop(ctx, 'blank'),
            ),
            for (final t in Store.i.trackers)
              ListTile(
                leading: const Icon(Icons.copy_all),
                title: Text('Same columns as ${t.title}'),
                subtitle: const Text('Empty flats'),
                onTap: () => Navigator.pop(ctx, 'copy:${t.id}'),
              ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final id = Store.i.newId();
  final title = name.trim();
  Tracker t;
  if (choice == 'fitout') {
    t = Tracker.fitoutTemplate(id, title, Store.i.newId);
  } else if (choice.startsWith('copy:')) {
    final src = Store.i.trackers.where((e) => e.id == choice.substring(5)).firstOrNull;
    t = src == null
        ? Tracker.fitoutTemplate(id, title, Store.i.newId)
        : Tracker.copyOf(src, id, title, Store.i.newId);
  } else {
    t = Tracker(
      id: id,
      title: title,
      created: DateTime.now(),
      columns: [TrackerColumn(id: Store.i.newId(), name: 'Flat No.', type: 'text')],
    );
  }
  Store.i.trackers.insert(0, t);
  await Store.i.save();
  if (context.mounted) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => TrackerScreen(tracker: t)));
  }
}

// ---------------------------------------------------------------- list (home tab)

class TrackerListBody extends StatelessWidget {
  const TrackerListBody({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final ts = Store.i.trackers;
        if (ts.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No fitout trackers yet.\nTap "New tracker" to make one,\nfor example one for each wing.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            if (ts.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final o = await _askShare(context, 'Export all wings (Excel)');
                    if (o == null) return;
                    try {
                      final ok = await exportTrackerExcel(
                          [for (final t in ts) TrackerSheet(t, t.sortedRows(t.rows))], o);
                      if (context.mounted && ok && o.saveAs) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text('Saved')));
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('Export failed: $e')));
                      }
                    }
                  },
                  icon: const Icon(Icons.table_view),
                  label: const Text('Export all wings (one Excel sheet each)'),
                ),
              ),
            for (final t in ts) _tile(context, t),
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, Tracker t) {
    final markCols = t.columns.where((c) => c.type == 'mark').toList();
    final total = t.rows.length * markCols.length;
    var filled = 0;
    for (final r in t.rows) {
      for (final c in markCols) {
        if (t.cell(r, c.id).isNotEmpty) filled++;
      }
    }
    return ListTile(
      leading: const Icon(Icons.table_chart, size: 32),
      title: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${t.rows.length} flats  •  ${t.columns.length} columns'
              '${total > 0 ? '  •  $filled of $total marked' : ''}'),
          if (total > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 12),
              child: LinearProgressIndicator(value: filled / total, minHeight: 5),
            ),
        ],
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (v) async {
          if (v == 'rename') {
            final n = await askText(context, 'Rename', initial: t.title);
            if (n != null && n.trim().isNotEmpty) {
              t.title = n.trim();
              await Store.i.save();
            }
          } else if (v == 'copy') {
            final n = await askText(context, 'Name of the copy', initial: '${t.title} (copy)');
            if (n != null && n.trim().isNotEmpty) {
              Store.i.trackers.insert(
                  0, Tracker.copyOf(t, Store.i.newId(), n.trim(), Store.i.newId));
              await Store.i.save();
            }
          } else if (v == 'delete') {
            if (await confirm(context, 'Delete "${t.title}"?',
                body: 'All ${t.rows.length} flats in it will be removed.')) {
              Store.i.trackers.remove(t);
              await Store.i.save();
            }
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'rename', child: Text('Rename')),
          PopupMenuItem(value: 'copy', child: Text('Copy columns to a new wing')),
          PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => TrackerScreen(tracker: t))),
    );
  }
}

// ---------------------------------------------------------------- the table

class _Filter {
  final String colId;
  final String op; // blank | filled | is | contains | date
  final String value;
  final DateFilter? date;
  _Filter(this.colId, this.op, {this.value = '', this.date});
}

class TrackerScreen extends StatefulWidget {
  final Tracker tracker;
  const TrackerScreen({super.key, required this.tracker});

  @override
  State<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends State<TrackerScreen> {
  final _search = TextEditingController();
  final _left = ScrollController();
  final _right = ScrollController();
  final List<_Filter> _filters = [];
  bool _syncing = false;
  bool _busy = false;

  Tracker get t => widget.tracker;

  @override
  void dispose() {
    _search.dispose();
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // ---------- filtering ----------
  bool _matches(TrackerRow r, _Filter f) {
    final v = t.cell(r, f.colId);
    switch (f.op) {
      case 'blank':
        return v.isEmpty;
      case 'filled':
        return v.isNotEmpty;
      case 'is':
        return v.toLowerCase() == f.value.toLowerCase();
      case 'contains':
        return v.toLowerCase().contains(f.value.toLowerCase());
      case 'date':
        final d = DateTime.tryParse(v);
        return d != null && (f.date?.matches(d) ?? true);
    }
    return true;
  }

  bool _visible(TrackerRow r) {
    final q = _search.text.trim().toLowerCase();
    if (q.isNotEmpty) {
      final hit = t.columns.any((c) => _show(c, t.cell(r, c.id)).toLowerCase().contains(q));
      if (!hit) return false;
    }
    return _filters.every((f) => _matches(r, f));
  }

  String _filterLabel(_Filter f) {
    final c = t.col(f.colId);
    final n = c?.name ?? 'Column';
    switch (f.op) {
      case 'blank':
        return '$n: blank';
      case 'filled':
        return '$n: marked';
      case 'is':
        return '$n: ${f.value}';
      case 'contains':
        return '$n has "${f.value}"';
      default:
        return '$n: ${f.date?.label ?? ''}';
    }
  }

  Future<String?> _option(String title, List<(String, String)> options) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
                for (final o in options)
                  ListTile(title: Text(o.$2), onTap: () => Navigator.pop(ctx, o.$1)),
              ],
            ),
          ),
        ),
      );

  Future<void> _addFilter([TrackerColumn? preset]) async {
    var col = preset;
    if (col == null) {
      final id = await _option('Filter by column', [for (final c in t.columns) (c.id, c.name)]);
      if (id == null) return;
      col = t.col(id);
    }
    if (col == null || !mounted) return;
    _Filter? f;
    if (col.type == 'mark') {
      final k = await _option('${col.name} is...', [
        ('blank', 'Blank (not marked yet)'),
        ('filled', 'Marked with anything'),
        for (var i = 0; i < col.choices.length; i++) ('is:$i', 'Marked: ${col.choices[i]}'),
      ]);
      if (k == null) return;
      f = k.startsWith('is:')
          ? _Filter(col.id, 'is', value: col.choices[int.parse(k.substring(3))])
          : _Filter(col.id, k);
    } else if (col.type == 'date') {
      final k = await _option('${col.name} is...', [
        ('blank', 'Blank (no date yet)'),
        ('filled', 'Has a date'),
        ('range', 'In a date range...'),
      ]);
      if (k == null) return;
      if (k == 'range') {
        if (!mounted) return;
        final d = await pickDateFilter(context, DateFilter.any);
        if (d == null || !d.active) return;
        f = _Filter(col.id, 'date', date: d);
      } else {
        f = _Filter(col.id, k);
      }
    } else {
      final k = await _option('${col.name} is...', [
        ('blank', 'Blank'),
        ('filled', 'Has something'),
        ('contains', 'Contains...'),
      ]);
      if (k == null) return;
      if (k == 'contains') {
        if (!mounted) return;
        final v = await askText(context, 'Contains', hint: col.name);
        if (v == null || v.trim().isEmpty) return;
        f = _Filter(col.id, 'contains', value: v.trim());
      } else {
        f = _Filter(col.id, k);
      }
    }
    setState(() => _filters.add(f!));
  }

  // ---------- editing ----------
  Future<void> _editCell(TrackerRow row, TrackerColumn col) async {
    final v = await pickCellValue(
        context, col, '${_rowName(t, row)}  -  ${col.name}', t.cell(row, col.id));
    if (v == null) return;
    _setCell(row, col, v);
    await Store.i.save();
  }

  Future<void> _addFlats() async {
    if (t.columns.isEmpty) {
      _toast('Add a column first (menu > Columns)');
      return;
    }
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add flats'),
        content: TextField(
          controller: c,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: '21, 32, 55, 74\nor one per line',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Add')),
        ],
      ),
    );
    if (text == null) return;
    final key = t.columns.first.id;
    final existing = {for (final r in t.rows) t.cell(r, key).toLowerCase()};
    var added = 0, skipped = 0;
    for (final raw in text.split(RegExp(r'[,\n;]+'))) {
      final v = raw.trim();
      if (v.isEmpty) continue;
      if (existing.contains(v.toLowerCase())) {
        skipped++;
        continue;
      }
      existing.add(v.toLowerCase());
      t.rows.add(TrackerRow(id: Store.i.newId(), cells: {key: v}));
      added++;
    }
    await Store.i.save();
    if (mounted) {
      _toast(added == 0 && skipped == 0
          ? 'Nothing added'
          : 'Added $added flat${added == 1 ? '' : 's'}${skipped > 0 ? ' ($skipped already there)' : ''}');
    }
  }

  Future<void> _rowMenu(TrackerRow row) async {
    final act = await _option(_rowName(t, row), [
      ('open', 'Open all details'),
      ('delete', 'Delete this flat'),
    ]);
    if (act == null || !mounted) return;
    if (act == 'open') {
      Navigator.push(context,
          MaterialPageRoute(builder: (_) => RowFormScreen(tracker: t, row: row)));
    } else if (await confirm(context, 'Delete "${_rowName(t, row)}"?')) {
      t.rows.remove(row);
      await Store.i.save();
    }
  }

  Future<void> _columnMenu(TrackerColumn col, List<TrackerRow> shown) async {
    final act = await _option(col.name, [
      ('asc', 'Sort rows by this column (1, 2, 3 ...)'),
      ('desc', 'Sort rows by this column (reverse)'),
      ('filter', 'Filter by this column'),
      ('fill', 'Set this column for all ${shown.length} flats shown'),
    ]);
    if (act == null || !mounted) return;
    if (act == 'asc' || act == 'desc') {
      t.sortColId = col.id;
      t.sortDesc = act == 'desc';
      await Store.i.save();
    } else if (act == 'filter') {
      await _addFilter(col);
    } else if (act == 'fill') {
      if (shown.isEmpty) return;
      final v = await pickCellValue(
          context, col, '${col.name}: set for ${shown.length} flats', '');
      if (v == null || !mounted) return;
      if (!await confirm(context, 'Set ${shown.length} flats?',
          body: v.isEmpty
              ? '"${col.name}" will be cleared for the flats shown.'
              : '"${col.name}" will become "${_show(col, v)}" for the flats shown.')) {
        return;
      }
      for (final r in shown) {
        _setCell(r, col, v);
      }
      await Store.i.save();
    }
  }

  // ---------- export ----------
  Future<void> _export(bool pdf, List<TrackerRow> shown) async {
    if (_busy) return;
    final o = await _askShare(context, pdf ? 'Export PDF' : 'Export Excel');
    if (o == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final sheets = [TrackerSheet(t, shown)];
      final ok = pdf ? await exportTrackerPdf(sheets, o) : await exportTrackerExcel(sheets, o);
      if (mounted && ok && o.saveAs) _toast('Saved');
    } catch (e) {
      if (mounted) _toast('Export failed: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ---------- the grid ----------
  double _w(TrackerColumn c) => switch (c.type) {
        'date' => 128.0,
        'text' => 230.0,
        'number' => 104.0,
        _ => 140.0,
      };

  bool _sync(ScrollNotification n, ScrollController other) {
    if (n is ScrollUpdateNotification && !_syncing && other.hasClients) {
      _syncing = true;
      final p = other.position;
      other.jumpTo(n.metrics.pixels.clamp(p.minScrollExtent, p.maxScrollExtent));
      _syncing = false;
    }
    return false;
  }

  Widget _box(Widget child, double w, double h,
      {Color? bg,
      VoidCallback? onTap,
      VoidCallback? onLong,
      Alignment align = Alignment.center}) {
    final line = Theme.of(context).colorScheme.outlineVariant;
    return InkWell(
      onTap: onTap,
      onLongPress: onLong,
      child: Container(
        width: w,
        height: h,
        alignment: align,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: bg,
          border: Border(right: BorderSide(color: line), bottom: BorderSide(color: line)),
        ),
        child: child,
      ),
    );
  }

  Widget _grid(List<TrackerRow> rows) {
    const headH = 54.0, rowH = 46.0, keyW = 104.0;
    final scheme = Theme.of(context).colorScheme;
    final srW = t.showSrNo ? 48.0 : 0.0;
    final cols = t.columns;
    if (cols.isEmpty) {
      return const Center(child: Text('No columns yet. Menu > Columns > Add column.'));
    }
    final key = cols.first;
    final rest = cols.skip(1).toList();
    final restW = rest.fold<double>(0, (a, c) => a + _w(c));
    final headBg = scheme.surfaceContainerHighest;

    Widget head(String text, double w, {VoidCallback? onTap}) => _box(
          Text(text,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          w,
          headH,
          bg: headBg,
          onTap: onTap,
        );

    Widget dataCell(TrackerRow r, TrackerColumn c) {
      final v = _show(c, t.cell(r, c.id));
      final marked = c.type == 'mark' && v.isNotEmpty;
      return _box(
        Text(v,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: c.type == 'text' ? TextAlign.left : TextAlign.center,
            style: TextStyle(fontSize: 13, fontWeight: marked ? FontWeight.w600 : null)),
        _w(c),
        rowH,
        bg: marked ? scheme.primaryContainer.withValues(alpha: 0.55) : null,
        align: c.type == 'text' ? Alignment.centerLeft : Alignment.center,
        onTap: () => _editCell(r, c),
        onLong: () => _rowMenu(r),
      );
    }

    return Row(
      children: [
        SizedBox(
          width: srW + keyW,
          child: Column(
            children: [
              Row(children: [
                if (t.showSrNo) head('Sr.\nNo.', srW),
                head(key.name, keyW, onTap: () => _columnMenu(key, rows)),
              ]),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) => _sync(n, _right),
                  child: ListView.builder(
                    controller: _left,
                    itemExtent: rowH,
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final r = rows[i];
                      final name = _show(key, t.cell(r, key.id));
                      return Row(children: [
                        if (t.showSrNo) _box(Text('${i + 1}'), srW, rowH),
                        _box(
                          Text(name.isEmpty ? '-' : name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                          keyW,
                          rowH,
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => RowFormScreen(tracker: t, row: r))),
                          onLong: () => _rowMenu(r),
                        ),
                      ]);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: restW,
              child: Column(
                children: [
                  Row(children: [
                    for (final c in rest) head(c.name, _w(c), onTap: () => _columnMenu(c, rows)),
                  ]),
                  Expanded(
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) => _sync(n, _left),
                      child: ListView.builder(
                        controller: _right,
                        itemExtent: rowH,
                        itemCount: rows.length,
                        itemBuilder: (_, i) =>
                            Row(children: [for (final c in rest) dataCell(rows[i], c)]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final rows = t.sortedRows(t.rows.where(_visible));
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.title),
                Text('${rows.length} of ${t.rows.length} flats',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Filter',
                icon: Badge(
                  isLabelVisible: _filters.isNotEmpty,
                  label: Text('${_filters.length}'),
                  child: const Icon(Icons.filter_alt_outlined),
                ),
                onPressed: () => _addFilter(),
              ),
              PopupMenuButton<String>(
                tooltip: 'Export',
                icon: const Icon(Icons.ios_share),
                enabled: !_busy,
                onSelected: (v) => _export(v == 'pdf', rows),
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'xlsx',
                      child: ListTile(
                          leading: const Icon(Icons.table_chart),
                          title: Text('Excel (${rows.length} flats)'))),
                  PopupMenuItem(
                      value: 'pdf',
                      child: ListTile(
                          leading: const Icon(Icons.picture_as_pdf),
                          title: Text('PDF (${rows.length} flats)'))),
                ],
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'cols') {
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => TrackerColumnsScreen(tracker: t)));
                    if (mounted) setState(() {});
                  } else if (v == 'rename') {
                    final n = await askText(context, 'Rename', initial: t.title);
                    if (n != null && n.trim().isNotEmpty) {
                      t.title = n.trim();
                      await Store.i.save();
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'cols',
                      child: ListTile(
                          leading: Icon(Icons.view_column_outlined),
                          title: Text('Columns and order'))),
                  PopupMenuItem(
                      value: 'rename',
                      child:
                          ListTile(leading: Icon(Icons.edit_outlined), title: Text('Rename'))),
                ],
              ),
            ],
            bottom: _busy
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(3), child: LinearProgressIndicator())
                : null,
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search flats and remarks',
                    border: const OutlineInputBorder(),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(_search.clear),
                          ),
                  ),
                ),
              ),
              if (_filters.isNotEmpty)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final f in List.of(_filters))
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InputChip(
                            label: Text(_filterLabel(f)),
                            onDeleted: () => setState(() => _filters.remove(f)),
                          ),
                        ),
                      TextButton(
                          onPressed: () => setState(_filters.clear),
                          child: const Text('Clear all')),
                    ],
                  ),
                ),
              Expanded(
                child: rows.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            t.rows.isEmpty
                                ? 'No flats yet.\nTap "Add flats".'
                                : 'No flats match the search or filters.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : _grid(rows),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('Add flats'),
            onPressed: _addFlats,
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- one flat

class RowFormScreen extends StatelessWidget {
  final Tracker tracker;
  final TrackerRow row;
  const RowFormScreen({super.key, required this.tracker, required this.row});

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(_rowName(t, row)),
          actions: [
            IconButton(
              tooltip: 'Delete this flat',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, 'Delete "${_rowName(t, row)}"?')) {
                  t.rows.remove(row);
                  await Store.i.save();
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          ],
        ),
        body: ListView(
          children: [
            for (final c in t.columns)
              ListTile(
                title: Text(c.name),
                subtitle: Text(
                  _show(c, t.cell(row, c.id)).isEmpty
                      ? (c.type == 'mark' ? 'Blank - tap to mark' : 'Blank')
                      : _show(c, t.cell(row, c.id)),
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight:
                          t.cell(row, c.id).isEmpty ? FontWeight.normal : FontWeight.w600),
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () async {
                  final v = await pickCellValue(context, c, '${_rowName(t, row)}  -  ${c.name}',
                      t.cell(row, c.id));
                  if (v == null) return;
                  _setCell(row, c, v);
                  await Store.i.save();
                },
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- columns

class TrackerColumnsScreen extends StatelessWidget {
  final Tracker tracker;
  const TrackerColumnsScreen({super.key, required this.tracker});

  Future<void> _add(BuildContext context) async {
    final nc = TextEditingController();
    var type = 'mark';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Add column'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nc,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                    labelText: 'Column name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              const Text('What goes in it?', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final o in const [
                    ('mark', 'Mark'),
                    ('date', 'Date'),
                    ('text', 'Text'),
                    ('number', 'Number'),
                  ])
                    ChoiceChip(
                      label: Text(o.$2),
                      selected: type == o.$1,
                      onSelected: (_) => setS(() => type = o.$1),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(_typeLabel(type),
                  style: TextStyle(color: Theme.of(ctx).hintColor, fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true || nc.text.trim().isEmpty) return;
    tracker.columns.add(TrackerColumn(id: Store.i.newId(), name: nc.text.trim(), type: type));
    await Store.i.save();
  }

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final sortId = t.col(t.sortColId)?.id ?? (t.columns.isEmpty ? '' : t.columns.first.id);
        return Scaffold(
          appBar: AppBar(title: const Text('Columns and order')),
          body: Column(
            children: [
              SwitchListTile(
                title: const Text('Show Sr. No. column'),
                subtitle: const Text('Numbers the flats 1, 2, 3 ... automatically'),
                value: t.showSrNo,
                onChanged: (v) async {
                  t.showSrNo = v;
                  await Store.i.save();
                },
              ),
              if (t.columns.isNotEmpty)
                ListTile(
                  title: const Text('Order the flats by'),
                  subtitle: const Text('Numbers sort as numbers: 2 before 11'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButton<String>(
                        value: sortId,
                        items: [
                          for (final c in t.columns)
                            DropdownMenuItem(value: c.id, child: Text(c.name)),
                        ],
                        onChanged: (v) async {
                          t.sortColId = v ?? '';
                          await Store.i.save();
                        },
                      ),
                      IconButton(
                        tooltip: t.sortDesc ? 'Biggest first' : 'Smallest first',
                        icon: Icon(t.sortDesc ? Icons.arrow_downward : Icons.arrow_upward),
                        onPressed: () async {
                          t.sortDesc = !t.sortDesc;
                          await Store.i.save();
                        },
                      ),
                    ],
                  ),
                ),
              const Divider(height: 1),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Hold a column and slide it to change the order.',
                      style: TextStyle(color: Colors.grey, fontSize: 12)),
                ),
              ),
              Expanded(
                child: ReorderableListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  onReorder: (a, b) async {
                    if (b > a) b -= 1;
                    final c = t.columns.removeAt(a);
                    t.columns.insert(b, c);
                    await Store.i.save();
                  },
                  children: [
                    for (final c in t.columns)
                      ListTile(
                        key: ValueKey('col_${c.id}'),
                        leading: const Icon(Icons.drag_handle),
                        title: Text(c.name),
                        subtitle: Text(_typeLabel(c.type)),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'rename') {
                              final n = await askText(context, 'Rename column', initial: c.name);
                              if (n != null && n.trim().isNotEmpty) {
                                c.name = n.trim();
                                await Store.i.save();
                              }
                            } else if (v == 'type') {
                              final nt = await showModalBottomSheet<String>(
                                context: context,
                                builder: (ctx) => SafeArea(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final o in const ['mark', 'date', 'text', 'number'])
                                        ListTile(
                                          title: Text(_typeLabel(o)),
                                          trailing: c.type == o ? const Icon(Icons.check) : null,
                                          onTap: () => Navigator.pop(ctx, o),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                              if (nt != null) {
                                c.type = nt;
                                await Store.i.save();
                              }
                            } else if (v == 'delete') {
                              if (await confirm(context, 'Delete column "${c.name}"?',
                                  body: 'What is written in it for every flat will be removed.')) {
                                for (final r in t.rows) {
                                  r.cells.remove(c.id);
                                }
                                t.columns.remove(c);
                                await Store.i.save();
                              }
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'rename', child: Text('Rename')),
                            PopupMenuItem(value: 'type', child: Text('Change type')),
                            PopupMenuItem(value: 'delete', child: Text('Delete column')),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('Add column'),
            onPressed: () => _add(context),
          ),
        );
      },
    );
  }
}
