import 'dart:async';
import 'package:flutter/material.dart';
import 'models.dart';
import 'quick_export.dart' show fmtDT;
import 'quick_settings.dart';
import 'store.dart';
import 'widgets.dart';

/// A simple notepad that also works as a to-do list. Tap + to add a note,
/// tick the box when it is done, slide a note to delete it.
class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key});

  void _edit(BuildContext context, [NoteItem? n]) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => NoteEditScreen(note: n)));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final all = Store.i.notes;
        int byNewest(NoteItem a, NoteItem b) => b.updated.compareTo(a.updated);
        final open = all.where((e) => !e.done).toList()..sort(byNewest);
        final done = all.where((e) => e.done).toList()..sort(byNewest);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Notes'),
            actions: [
              if (done.isNotEmpty)
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'clear' &&
                        await confirm(context, 'Delete ${done.length} completed notes?')) {
                      Store.i.notes.removeWhere((e) => e.done);
                      await Store.i.save();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'clear', child: Text('Delete completed notes')),
                  ],
                ),
            ],
          ),
          body: all.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No notes yet.\nTap + to write one.', textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    for (final n in open) _tile(context, n),
                    if (done.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
                        child: Text('COMPLETED (${done.length})',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                      ),
                    for (final n in done) _tile(context, n),
                  ],
                ),
          floatingActionButton: FloatingActionButton(
            tooltip: 'Add note',
            onPressed: () => _edit(context),
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }

  Widget _tile(BuildContext context, NoteItem n) {
    return Dismissible(
      key: ValueKey('note_${n.id}'),
      background: Container(
        color: Colors.red.shade700,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      secondaryBackground: Container(
        color: Colors.red.shade700,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) async {
        final list = Store.i.notes;
        final idx = list.indexOf(n);
        list.remove(n);
        await Store.i.save();
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Note deleted'),
          action: SnackBarAction(
            label: 'UNDO',
            onPressed: () {
              list.insert(idx.clamp(0, list.length), n);
              Store.i.save();
            },
          ),
        ));
      },
      child: ListTile(
        leading: Checkbox(
          value: n.done,
          onChanged: (v) async {
            n.done = v ?? false;
            n.updated = DateTime.now();
            await Store.i.save();
          },
        ),
        title: Text(
          n.text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            decoration: n.done ? TextDecoration.lineThrough : null,
            color: n.done ? Colors.grey : null,
          ),
        ),
        subtitle: Text(fmtDT(n.updated), style: const TextStyle(fontSize: 12)),
        onTap: () => _edit(context, n),
      ),
    );
  }
}

/// Write or edit one note. Press Save (or turn on Auto-save in Settings).
class NoteEditScreen extends StatefulWidget {
  final NoteItem? note; // null = a new note
  const NoteEditScreen({super.key, this.note});

  @override
  State<NoteEditScreen> createState() => _NoteEditScreenState();
}

class _NoteEditScreenState extends State<NoteEditScreen> with WidgetsBindingObserver {
  late final TextEditingController _c = TextEditingController(text: widget.note?.text ?? '');
  NoteItem? _note;
  bool _done = false;
  bool _dirty = false;
  bool _saved = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _note = widget.note;
    _done = _note?.done ?? false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    if (QuickSettings.i.autoSave && _dirty && _apply()) unawaited(Store.i.save());
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (QuickSettings.i.autoSave && state != AppLifecycleState.resumed) _flush();
  }

  /// Puts the text into the note (a new note is created the first time).
  bool _apply() {
    final t = _c.text.trim();
    if (t.isEmpty) return false;
    final now = DateTime.now();
    if (_note == null) {
      _note = NoteItem(id: Store.i.newId(), text: t, created: now, updated: now, done: _done);
      Store.i.notes.insert(0, _note!);
    } else {
      _note!
        ..text = t
        ..done = _done
        ..updated = now;
    }
    return true;
  }

  void _changed() {
    _dirty = true;
    if (QuickSettings.i.autoSave) {
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 500), _flush);
    }
    if (_saved) setState(() => _saved = false);
  }

  Future<void> _flush() async {
    _timer?.cancel();
    if (!_dirty) return;
    _dirty = false;
    if (_apply()) await Store.i.save();
    if (mounted) setState(() => _saved = true);
  }

  bool get _hasUnsaved => _dirty && !QuickSettings.i.autoSave;

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _done_() async {
    if (_c.text.trim().isEmpty) {
      if (_note != null) {
        _toast('A note cannot be empty. Use the bin icon to delete it.');
        return;
      }
      Navigator.pop(context); // nothing was written
      return;
    }
    await _flush();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete this note?')) return;
    _timer?.cancel();
    _dirty = false;
    if (_note != null) Store.i.notes.remove(_note);
    await Store.i.save();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _confirmLeave() async {
    final r = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Save this note?'),
        content: const Text('You have changes that are not saved yet.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'stay'), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(context, 'discard'), child: const Text('Discard')),
          FilledButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('Save')),
        ],
      ),
    );
    if (!mounted) return;
    if (r == 'save') {
      await _done_();
    } else if (r == 'discard') {
      _dirty = false;
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auto = QuickSettings.i.autoSave;
    return PopScope(
      canPop: !_hasUnsaved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.note == null ? 'New note' : 'Edit note'),
              Text(
                  _saved
                      ? (auto ? 'Saved automatically' : 'All changes saved')
                      : (auto ? 'Saving...' : 'Unsaved changes'),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.normal,
                      color: _saved ? Colors.green : Colors.orange)),
            ],
          ),
          actions: [
            if (_note != null)
              IconButton(
                  tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete),
            IconButton(tooltip: 'Save', icon: const Icon(Icons.check), onPressed: _done_),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: TextField(
                  controller: _c,
                  autofocus: widget.note == null,
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => _changed(),
                  decoration: const InputDecoration(
                    hintText: 'Write your note...',
                    border: InputBorder.none,
                  ),
                  style: const TextStyle(fontSize: 17, height: 1.4),
                ),
              ),
            ),
            CheckboxListTile(
              value: _done,
              onChanged: (v) {
                setState(() => _done = v ?? false);
                _changed();
              },
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Done (tick off like a to-do)'),
            ),
          ],
        ),
      ),
    );
  }
}
