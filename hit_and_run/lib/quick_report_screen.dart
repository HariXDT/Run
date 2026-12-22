import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'photo_tools.dart';
import 'quick_close.dart';
import 'quick_export.dart';
import 'quick_settings.dart';
import 'quick_snag_edit.dart';
import 'store.dart';
import 'utils.dart';
import 'widgets.dart';

/// One quick report: the saved snags as a list or as boxes, with filters,
/// sorting and export (Excel / PDF / WhatsApp) at the top.
class QuickReportScreen extends StatefulWidget {
  final QuickReport report;
  const QuickReportScreen({super.key, required this.report});

  @override
  State<QuickReportScreen> createState() => _QuickReportScreenState();
}

class _QuickReportScreenState extends State<QuickReportScreen> {
  final Set<String> _sel = {};
  bool _busy = false;
  String _status = 'All'; // All | Open | Closed
  String? _catFilter; // null = every category
  String? _towerFilter; // null = every tower
  String? _floorFilter; // null = every floor
  DateFilter _dateFilter = DateFilter.any;
  String _sort = 'newest'; // newest | oldest | category | tower | open

  QuickReport get r => widget.report;
  bool get _grid => QuickSettings.i.gridView;

  List<QuickSnag> _sorted(Iterable<QuickSnag> src) {
    final l = src.toList();
    switch (_sort) {
      case 'oldest':
        l.sort((a, b) => a.date.compareTo(b.date));
        break;
      case 'category':
        l.sort((a, b) {
          final c = naturalCompareBlankLast(a.category, b.category);
          return c != 0 ? c : b.date.compareTo(a.date);
        });
        break;
      case 'tower':
        // natural order: Tower 1, 2, 3 ... 11, 12 and Floor 2 before Floor 10
        l.sort((a, b) {
          var c = naturalCompareBlankLast(a.tower, b.tower);
          if (c == 0) c = naturalCompareBlankLast(a.area, b.area);
          if (c == 0) c = naturalCompareBlankLast(a.location, b.location);
          return c != 0 ? c : b.date.compareTo(a.date);
        });
        break;
      case 'open':
        l.sort((a, b) {
          if (a.closed != b.closed) return a.closed ? 1 : -1;
          return b.date.compareTo(a.date);
        });
        break;
      default:
        l.sort((a, b) => b.date.compareTo(a.date));
    }
    return l;
  }

  List<QuickSnag> get _visible => _sorted(r.snags.where((s) {
        if (_status == 'Open' && s.closed) return false;
        if (_status == 'Closed' && !s.closed) return false;
        if (_catFilter != null &&
            !s.categories.any((c) => c.trim().toLowerCase() == _catFilter!.toLowerCase())) {
          return false;
        }
        if (_towerFilter != null && _norm(s.tower) != _norm(_towerFilter!)) return false;
        if (_floorFilter != null && _norm(s.area) != _norm(_floorFilter!)) return false;
        if (!_dateFilter.matches(s.date)) return false;
        return true;
      }));

  String _norm(String v) => v.trim().toLowerCase();

  bool get _anyExtraFilter =>
      _towerFilter != null || _floorFilter != null || _dateFilter.active;

  /// Towers (or floors) in use with how many snags, in natural order (2 before 11).
  Map<String, int> _counts(String Function(QuickSnag) pick, {bool Function(QuickSnag)? where}) {
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final s in r.snags) {
      if (where != null && !where(s)) continue;
      final v = pick(s).trim();
      if (v.isEmpty) continue;
      names.putIfAbsent(v.toLowerCase(), () => v);
      counts[v.toLowerCase()] = (counts[v.toLowerCase()] ?? 0) + 1;
    }
    final keys = names.keys.toList()..sort((a, b) => naturalCompare(names[a]!, names[b]!));
    return {for (final k in keys) names[k]!: counts[k]!};
  }

  Future<String?> _chooseFrom(String title, Map<String, int> options, String? current,
      {String Function(String)? label}) async {
    if (options.isEmpty) {
      _toast('Nothing to choose yet');
      return null;
    }
    final res = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      title: const Text('All'),
                      trailing: current == null ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(ctx, ''),
                    ),
                    for (final e in options.entries)
                      ListTile(
                        title: Text(label == null ? e.key : label(e.key)),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${e.value}'),
                          if (current != null && _norm(current) == _norm(e.key))
                            const Padding(
                                padding: EdgeInsets.only(left: 8), child: Icon(Icons.check)),
                        ]),
                        onTap: () => Navigator.pop(ctx, e.key),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return res; // null = closed, '' = All
  }

  /// Export / share these: the selected snags, otherwise everything you see.
  List<QuickSnag> get _targets =>
      _sel.isEmpty ? _visible : _sorted(r.snags.where((s) => _sel.contains(s.id)));

  /// Categories in use, presets first. Value = number of snags.
  Map<String, int> get _categories {
    final counts = <String, int>{};
    final names = <String, String>{}; // lowercase -> display
    for (final s in r.snags) {
      // a snag with two categories is counted under both
      for (final c in s.categories) {
        final n = c.trim();
        if (n.isEmpty) continue;
        names.putIfAbsent(n.toLowerCase(), () => n);
        counts[n.toLowerCase()] = (counts[n.toLowerCase()] ?? 0) + 1;
      }
    }
    final out = <String, int>{};
    for (final p in Store.i.quickCategories) {
      if (counts.containsKey(p.toLowerCase())) out[p] = counts[p.toLowerCase()]!;
    }
    final rest = names.keys
        .where((k) => !Store.i.quickCategories.any((p) => p.toLowerCase() == k))
        .toList()
      ..sort((a, b) => naturalCompare(names[a]!, names[b]!));
    for (final k in rest) {
      out[names[k]!] = counts[k]!;
    }
    return out;
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  void _toggle(QuickSnag s) =>
      setState(() => _sel.contains(s.id) ? _sel.remove(s.id) : _sel.add(s.id));

  Future<void> _export(String kind) async {
    final list = _targets;
    if (list.isEmpty) {
      _toast('Nothing to export');
      return;
    }
    if (kind == 'wa' && list.length > 30) {
      _toast('WhatsApp takes about 30 photos at once - select fewer');
      return;
    }
    ExportOptions? o;
    if (kind != 'wa') {
      o = await askExportOptions(context,
          title: kind == 'pdf' ? 'Export PDF' : 'Export Excel',
          subtitle: '${list.length} snags');
      if (o == null || !mounted) return;
      QuickSettings.i.exportQuality = o.quality.name;
      QuickSettings.i.save();
    }
    setState(() => _busy = true);
    try {
      if (kind == 'xlsx') {
        final ok = await exportQuickExcel(r, list, o!);
        if (mounted && ok && o.saveAs) _toast('Saved');
      } else if (kind == 'pdf') {
        final ok = await exportQuickPdf(r, list, o!);
        if (mounted && ok && o.saveAs) _toast('Saved');
      } else {
        await shareQuickWhatsApp(list);
      }
    } catch (e) {
      if (mounted) _toast('Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Open <-> Closed from the list. Closing offers a photo, which can be skipped.
  Future<void> _toggleStatus(QuickSnag s) async {
    if (!s.closed) {
      final c = await askClosingPhoto(context);
      if (!c.ok || !mounted) return;
      s.closed = true;
      s.closedDate = DateTime.now();
      if (c.photo != null) {
        Store.i.deletePhotoFile(s.closePhoto);
        s.closePhoto = c.photo;
      }
    } else {
      if (s.closePhoto != null || s.closedDate != null) {
        final ok = await confirm(context, 'Reopen this snag?',
            body: 'The closing photo and date will be cleared.');
        if (!ok) return;
      }
      Store.i.deletePhotoFile(s.closePhoto);
      s.closed = false;
      s.closePhoto = null;
      s.closedDate = null;
    }
    await Store.i.save();
  }

  Future<void> _edit(QuickSnag? s) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => QuickSnagEditScreen(report: r, snag: s)));
    if (mounted) setState(() {});
  }

  void _open(QuickSnag s) => _sel.isNotEmpty ? _toggle(s) : _edit(s);

  Widget _photo(QuickSnag s, {double? size, int cache = 300}) {
    if (s.photo == null) {
      return Container(
        width: size,
        height: size,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Icon(Icons.image_not_supported_outlined),
      );
    }
    return Image.file(
      File(Store.i.photoPath(s.photo!)),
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

  // ---------------- list item ----------------
  Widget _listItem(QuickSnag s) {
    final picked = _sel.contains(s.id);
    final where = whereLine(s);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: picked ? Theme.of(context).colorScheme.primaryContainer : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(s),
        onLongPress: () => _toggle(s),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _photo(s, size: 78),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.description.isEmpty ? '(no description)' : s.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                    const SizedBox(height: 4),
                    if (where.isNotEmpty)
                      Text(where,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                    if (s.location.isNotEmpty)
                      Text(s.location,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        StatusBadge(closed: s.closed),
                        if (s.category.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(s.category,
                                style: const TextStyle(
                                    fontSize: 10, fontWeight: FontWeight.bold)),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(fmtDT(s.date),
                              style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
                        ),
                      ],
                    ),
                    if (s.remarks.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.notes, size: 14),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                  '${s.remarks.length} remark${s.remarks.length == 1 ? '' : 's'}  •  last ${fmtDate(s.remarks.last.date)}',
                                  style: const TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (_sel.isNotEmpty)
                Checkbox(value: picked, onChanged: (_) => _toggle(s))
              else
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  onSelected: (v) async {
                    if (v == 'wa') {
                      setState(() => _busy = true);
                      try {
                        await shareQuickWhatsApp([s]);
                      } catch (e) {
                        if (mounted) _toast('Share failed: $e');
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    } else if (v == 'status') {
                      await _toggleStatus(s);
                    } else if (v == 'edit') {
                      await _edit(s);
                    } else if (v == 'delete') {
                      if (await confirm(context, 'Delete this snag?')) {
                        Store.i.deletePhotoFile(s.photo);
                        Store.i.deletePhotoFile(s.closePhoto);
                        r.snags.remove(s);
                        await Store.i.save();
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'wa', child: Text('Share on WhatsApp')),
                    PopupMenuItem(
                        value: 'status',
                        child: Text(s.closed ? 'Reopen (mark Open)' : 'Mark as Closed')),
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- box (grid) item ----------------
  Widget _gridItem(QuickSnag s) {
    final picked = _sel.contains(s.id);
    final scheme = Theme.of(context).colorScheme;
    final where = whereLine(s, sep: ' • ');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: picked ? scheme.primary : Colors.transparent, width: 3),
      ),
      child: InkWell(
        onTap: () => _open(s),
        onLongPress: () => _toggle(s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _photo(s, cache: 500),
                  Positioned(top: 6, right: 6, child: StatusBadge(closed: s.closed)),
                  if (s.category.isNotEmpty)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      right: 6,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(s.category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 11)),
                        ),
                      ),
                    ),
                  if (_sel.isNotEmpty)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: picked ? scheme.primary : Colors.white70,
                        child: Icon(picked ? Icons.check : null, size: 16, color: Colors.white),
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
                  Text(
                    s.description.isEmpty ? '(no description)' : s.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 2),
                  if (where.isNotEmpty)
                    Text(where,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500)),
                  Text(
                    [
                      if (s.location.isNotEmpty) s.location,
                      fmtDate(s.date),
                      if (s.remarks.isNotEmpty) '${s.remarks.length} remarks',
                    ].join('  •  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Theme.of(context).hintColor, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filters() {
    final cats = _categories;
    final open = r.snags.where((e) => !e.closed).length;
    final closed = r.snags.length - open;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'All', label: Text('All (${r.snags.length})')),
                ButtonSegment(value: 'Open', label: Text('Open ($open)')),
                ButtonSegment(value: 'Closed', label: Text('Closed ($closed)')),
              ],
              selected: {_status},
              onSelectionChanged: (v) => setState(() => _status = v.first),
            ),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            children: [
              filterChip(
                context,
                label: _towerFilter == null ? 'Tower' : towerLabel(_towerFilter!),
                active: _towerFilter != null,
                onTap: () async {
                  final v = await _chooseFrom('Tower', _counts((s) => s.tower), _towerFilter,
                      label: towerLabel);
                  if (v != null) {
                    setState(() {
                      _towerFilter = v.isEmpty ? null : v;
                      _floorFilter = null; // floors depend on the tower
                    });
                  }
                },
                onClear: () => setState(() {
                  _towerFilter = null;
                  _floorFilter = null;
                }),
              ),
              filterChip(
                context,
                label: _floorFilter ?? 'Floor / Area',
                active: _floorFilter != null,
                onTap: () async {
                  final v = await _chooseFrom(
                      'Floor / Area',
                      _counts((s) => s.area,
                          where: (s) =>
                              _towerFilter == null || _norm(s.tower) == _norm(_towerFilter!)),
                      _floorFilter);
                  if (v != null) setState(() => _floorFilter = v.isEmpty ? null : v);
                },
                onClear: () => setState(() => _floorFilter = null),
              ),
              filterChip(
                context,
                label: _dateFilter.active ? _dateFilter.label : 'Date',
                active: _dateFilter.active,
                onTap: () async {
                  final v = await pickDateFilter(context, _dateFilter);
                  if (v != null) setState(() => _dateFilter = v);
                },
                onClear: () => setState(() => _dateFilter = DateFilter.any),
              ),
              if (_anyExtraFilter || _catFilter != null || _status != 'All')
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: TextButton.icon(
                    onPressed: () => setState(() {
                      _towerFilter = null;
                      _floorFilter = null;
                      _dateFilter = DateFilter.any;
                      _catFilter = null;
                      _status = 'All';
                    }),
                    icon: const Icon(Icons.filter_alt_off, size: 18),
                    label: const Text('Clear all'),
                  ),
                ),
            ],
          ),
        ),
        if (cats.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: const Text('All categories'),
                    selected: _catFilter == null,
                    onSelected: (_) => setState(() => _catFilter = null),
                  ),
                ),
                for (final e in cats.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${e.key} (${e.value})'),
                      selected: _catFilter?.toLowerCase() == e.key.toLowerCase(),
                      onSelected: (v) => setState(() => _catFilter = v ? e.key : null),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final selecting = _sel.isNotEmpty;
    return ListenableBuilder(
      listenable: Listenable.merge([Store.i, QuickSettings.i]),
      builder: (context, _) {
        final list = _visible;
        final n = _targets.length;
        return Scaffold(
          appBar: AppBar(
            leading: selecting
                ? IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_sel.clear))
                : null,
            title: Text(selecting ? '${_sel.length} selected' : r.title),
            actions: [
              if (selecting)
                IconButton(
                  tooltip: 'Select all shown',
                  icon: const Icon(Icons.select_all),
                  onPressed: () => setState(() => _sel.addAll(list.map((e) => e.id))),
                )
              else ...[
                PopupMenuButton<String>(
                  tooltip: 'Sort',
                  icon: const Icon(Icons.sort),
                  initialValue: _sort,
                  onSelected: (v) => setState(() => _sort = v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'newest', child: Text('Newest first')),
                    PopupMenuItem(value: 'oldest', child: Text('Oldest first')),
                    PopupMenuItem(value: 'category', child: Text('By category')),
                    PopupMenuItem(value: 'tower', child: Text('By tower and floor')),
                    PopupMenuItem(value: 'open', child: Text('Open first')),
                  ],
                ),
                IconButton(
                  tooltip: _grid ? 'Show as list' : 'Show as boxes',
                  icon: Icon(_grid ? Icons.view_list : Icons.grid_view),
                  onPressed: () {
                    QuickSettings.i.gridView = !QuickSettings.i.gridView;
                    QuickSettings.i.save();
                  },
                ),
              ],
              PopupMenuButton<String>(
                tooltip: 'Export',
                icon: const Icon(Icons.ios_share),
                enabled: !_busy,
                onSelected: _export,
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'xlsx',
                      child: ListTile(
                          leading: const Icon(Icons.table_chart),
                          title: Text('Share Excel ($n)'))),
                  PopupMenuItem(
                      value: 'pdf',
                      child: ListTile(
                          leading: const Icon(Icons.picture_as_pdf),
                          title: Text('Share PDF ($n)'))),
                  PopupMenuItem(
                      value: 'wa',
                      child: ListTile(
                          leading: const Icon(Icons.chat),
                          title: Text('Share on WhatsApp ($n)'))),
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
              _filters(),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            r.snags.isEmpty
                                ? 'No snags yet.\nTap "Add snag" to take a photo and describe the issue.'
                                : 'No snags match this filter.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : _grid
                        ? GridView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10,
                              childAspectRatio: 0.76,
                            ),
                            itemCount: list.length,
                            itemBuilder: (_, i) => _gridItem(list[i]),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.only(top: 4, bottom: 96),
                            itemCount: list.length,
                            itemBuilder: (_, i) => _listItem(list[i]),
                          ),
              ),
            ],
          ),
          floatingActionButton: selecting
              ? null
              : FloatingActionButton.extended(
                  icon: const Icon(Icons.add_a_photo),
                  label: const Text('Add snag'),
                  onPressed: () => _edit(null),
                ),
        );
      },
    );
  }
}
