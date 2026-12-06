import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'quick_export.dart';
import 'quick_snag_edit.dart';
import 'store.dart';
import 'widgets.dart';

/// One quick report: the saved snags, with export (Excel / PDF / WhatsApp) at the top.
class QuickReportScreen extends StatefulWidget {
  final QuickReport report;
  const QuickReportScreen({super.key, required this.report});

  @override
  State<QuickReportScreen> createState() => _QuickReportScreenState();
}

class _QuickReportScreenState extends State<QuickReportScreen> {
  final Set<String> _sel = {};
  bool _busy = false;

  QuickReport get r => widget.report;

  List<QuickSnag> get _targets {
    if (_sel.isEmpty) return r.snags;
    return r.snags.where((s) => _sel.contains(s.id)).toList();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _export(String kind) async {
    final list = _targets;
    if (list.isEmpty) {
      _toast('Add a snag first');
      return;
    }
    if (kind == 'wa' && list.length > 30) {
      _toast('WhatsApp takes about 30 photos at once - select fewer');
      return;
    }
    setState(() => _busy = true);
    try {
      if (kind == 'xlsx') {
        await exportQuickExcel(r, list);
      } else if (kind == 'pdf') {
        await exportQuickPdf(r, list);
      } else {
        await shareQuickWhatsApp(list);
      }
    } catch (e) {
      if (mounted) _toast('Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(QuickSnag? s) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => QuickSnagEditScreen(report: r, snag: s)));
    if (mounted) setState(() {});
  }

  Widget _thumb(QuickSnag s) {
    if (s.photo == null) return const Icon(Icons.image_not_supported_outlined, size: 40);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.file(
        File(Store.i.photoPath(s.photo!)),
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        cacheWidth: 150,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, size: 40),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selecting = _sel.isNotEmpty;
    final n = _targets.length;
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          leading: selecting
              ? IconButton(
                  icon: const Icon(Icons.close), onPressed: () => setState(_sel.clear))
              : null,
          title: Text(selecting ? '${_sel.length} selected' : r.title),
          actions: [
            if (selecting)
              IconButton(
                tooltip: 'Select all',
                icon: const Icon(Icons.select_all),
                onPressed: () => setState(() => _sel.addAll(r.snags.map((e) => e.id))),
              ),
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
        body: r.snags.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No snags yet.\nTap "Add snag" to take a photo and describe the issue.',
                      textAlign: TextAlign.center),
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 90),
                itemCount: r.snags.length,
                itemBuilder: (_, i) {
                  final s = r.snags[i];
                  final picked = _sel.contains(s.id);
                  final where = [s.tower, s.area, s.location]
                      .where((e) => e.trim().isNotEmpty)
                      .join('  •  ');
                  return ListTile(
                    selected: picked,
                    leading: _thumb(s),
                    title: Text(
                      s.description.isEmpty ? '(no description)' : s.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${where.isEmpty ? '' : '$where\n'}${fmtDT(s.date)}'),
                    isThreeLine: where.isNotEmpty,
                    trailing: selecting
                        ? Checkbox(
                            value: picked,
                            onChanged: (_) => setState(
                                () => picked ? _sel.remove(s.id) : _sel.add(s.id)))
                        : PopupMenuButton<String>(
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
                              } else if (v == 'edit') {
                                await _edit(s);
                              } else if (v == 'delete') {
                                final ok = await confirm(context, 'Delete this snag?');
                                if (ok) {
                                  Store.i.deletePhotoFile(s.photo);
                                  r.snags.remove(s);
                                  await Store.i.save();
                                }
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'wa', child: Text('Share on WhatsApp')),
                              PopupMenuItem(value: 'edit', child: Text('Edit')),
                              PopupMenuItem(value: 'delete', child: Text('Delete')),
                            ],
                          ),
                    onTap: () {
                      if (selecting) {
                        setState(() => picked ? _sel.remove(s.id) : _sel.add(s.id));
                      } else {
                        _edit(s);
                      }
                    },
                    onLongPress: () => setState(() => picked ? _sel.remove(s.id) : _sel.add(s.id)),
                  );
                },
              ),
        floatingActionButton: selecting
            ? null
            : FloatingActionButton.extended(
                icon: const Icon(Icons.add_a_photo),
                label: const Text('Add snag'),
                onPressed: () => _edit(null),
              ),
      ),
    );
  }
}
