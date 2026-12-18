import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'quick_close.dart';
import 'quick_export.dart';
import 'quick_settings.dart';
import 'store.dart';
import 'widgets.dart';

/// Add or edit one snag. Everything is saved automatically as you type or
/// change something - there is no Save button to forget.
class QuickSnagEditScreen extends StatefulWidget {
  final QuickReport report;
  final QuickSnag? snag; // null = new snag
  const QuickSnagEditScreen({super.key, required this.report, this.snag});

  @override
  State<QuickSnagEditScreen> createState() => _QuickSnagEditScreenState();
}

class _QuickSnagEditScreenState extends State<QuickSnagEditScreen> with WidgetsBindingObserver {
  QuickSnag? _snag; // stays null until there is something worth saving
  late final TextEditingController _tower;
  late final TextEditingController _area;
  late final TextEditingController _loc;
  List<String> _categories = [];
  List<SnagRemark> _remarks = []; // oldest first
  final TextEditingController _remarkInput = TextEditingController();
  String? _closePhoto;
  String? _savedClosePhoto;
  DateTime? _closedDate;
  late final TextEditingController _desc;
  String? _photo;
  String? _savedPhoto; // the photo stored in the snag right now
  final Set<String> _pending = {}; // photos taken in this session, not saved yet
  bool _closed = false;
  bool _busy = false;
  bool _dirty = false;
  bool _saved = true;
  Timer? _timer;

  bool get _isAddFlow => widget.snag == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _snag = widget.snag;
    _tower = TextEditingController(text: _snag?.tower ?? QuickSettings.i.lastTower);
    _area = TextEditingController(text: _snag?.area ?? QuickSettings.i.lastArea);
    _loc = TextEditingController(text: _snag?.location ?? '');
    _categories = List.of(_snag?.categories ?? []);
    _remarks = [
      for (final r in _snag?.remarks ?? <SnagRemark>[]) SnagRemark(date: r.date, text: r.text)
    ];
    _closePhoto = _snag?.closePhoto;
    _savedClosePhoto = _snag?.closePhoto;
    _closedDate = _snag?.closedDate;
    _desc = TextEditingController(text: _snag?.description ?? '');
    _photo = _snag?.photo;
    _savedPhoto = _snag?.photo;
    _closed = _snag?.closed ?? false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    if (QuickSettings.i.autoSave && _dirty && _applyToModel(commitDraft: true)) {
      QuickSettings.i.remember(_tower.text, _area.text);
      unawaited(Store.i.save());
      unawaited(QuickSettings.i.save());
    }
    _tower.dispose();
    _area.dispose();
    _loc.dispose();
    _desc.dispose();
    _remarkInput.dispose();
    super.dispose();
  }

  // save when the app goes to the background, too
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (QuickSettings.i.autoSave && state != AppLifecycleState.resumed) _flush();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  bool get _hasContent =>
      _photo != null ||
      _desc.text.trim().isNotEmpty ||
      _loc.text.trim().isNotEmpty ||
      _categories.isNotEmpty ||
      _remarks.isNotEmpty ||
      _remarkInput.text.trim().isNotEmpty;

  /// Copies the form into the snag (creating it the first time there is content).
  bool _applyToModel({bool commitDraft = false}) {
    if (commitDraft) _commitDraft();
    if (_snag == null) {
      if (!_hasContent) return false;
      _snag = QuickSnag(id: Store.i.newId(), date: DateTime.now());
      widget.report.snags.insert(0, _snag!);
    }
    _snag!
      ..categories = List.of(_categories)
      ..tower = _tower.text.trim()
      ..area = _area.text.trim()
      ..location = _loc.text.trim()
      ..description = _desc.text.trim()
      ..closed = _closed
      ..closedDate = _closedDate
      ..closePhoto = _closePhoto
      ..remarks = [for (final r in _remarks) SnagRemark(date: r.date, text: r.text)]
      ..photo = _photo;
    return true;
  }

  /// Something changed. With Auto-save ON it is saved half a second later;
  /// otherwise it waits for the Save button.
  void _changed() {
    _dirty = true;
    if (QuickSettings.i.autoSave) {
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 500), _flush);
    }
    if (_saved) setState(() => _saved = false);
  }

  Future<void> _flush({bool commitDraft = false}) async {
    _timer?.cancel();
    if (!_dirty) return;
    _dirty = false;
    if (_applyToModel(commitDraft: commitDraft)) {
      QuickSettings.i.remember(_tower.text, _area.text);
      await Store.i.save();
      unawaited(QuickSettings.i.save());
      // a replaced photo is removed only once the new one is saved
      if (_savedPhoto != null && _savedPhoto != _photo) Store.i.deletePhotoFile(_savedPhoto);
      _savedPhoto = _photo;
      if (_savedClosePhoto != null && _savedClosePhoto != _closePhoto) {
        Store.i.deletePhotoFile(_savedClosePhoto);
      }
      _savedClosePhoto = _closePhoto;
      _pending.clear();
    }
    if (mounted) setState(() => _saved = true);
  }

  /// Typed remark text that was not added with the + button yet.
  void _commitDraft() {
    final t = _remarkInput.text.trim();
    if (t.isNotEmpty) {
      _remarks.add(SnagRemark(date: DateTime.now(), text: t));
      _remarkInput.clear();
    }
  }

  void _addRemark() {
    if (_remarkInput.text.trim().isEmpty) return;
    setState(_commitDraft);
    _changed();
  }

  Future<void> _remarkMenu(int i) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit remark'),
                onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Delete remark', style: TextStyle(color: Colors.red)),
                onTap: () => Navigator.pop(ctx, 'delete')),
          ],
        ),
      ),
    );
    if (act == null || !mounted) return;
    if (act == 'edit') {
      final t = await askText(context, 'Edit remark', initial: _remarks[i].text);
      if (t == null || t.trim().isEmpty || !mounted) return;
      setState(() => _remarks[i].text = t.trim()); // keeps the date it was first added
      _changed();
    } else if (await confirm(context, 'Delete this remark?')) {
      setState(() => _remarks.removeAt(i));
      _changed();
    }
  }

  /// Open <-> Closed. Closing offers a photo, which can be skipped.
  Future<void> _setStatus(bool closed) async {
    if (closed == _closed) return;
    if (closed) {
      final r = await askClosingPhoto(context);
      if (!r.ok || !mounted) return;
      setState(() {
        _closed = true;
        _closedDate = DateTime.now();
        if (r.photo != null) {
          _closePhoto = r.photo;
          _pending.add(r.photo!);
        }
      });
    } else {
      if (_closePhoto != null || _closedDate != null) {
        final ok = await confirm(context, 'Reopen this snag?',
            body: 'The closing photo and date will be cleared.');
        if (!ok || !mounted) return;
      }
      final old = _closePhoto;
      setState(() {
        _closed = false;
        _closePhoto = null;
        _closedDate = null;
      });
      if (old != null && _pending.contains(old)) {
        Store.i.deletePhotoFile(old);
        _pending.remove(old);
      }
    }
    _changed();
  }

  Future<void> _pickClosePhoto(bool camera) async {
    final names = await Store.i.pickPhotos(camera: camera);
    if (names.isEmpty || !mounted) return;
    final old = _closePhoto;
    setState(() => _closePhoto = names.first);
    _pending.add(names.first);
    if (old != null && _pending.contains(old)) {
      Store.i.deletePhotoFile(old);
      _pending.remove(old);
    }
    _changed();
  }

  void _removeClosePhoto() {
    final old = _closePhoto;
    setState(() => _closePhoto = null);
    if (old != null && _pending.contains(old)) {
      Store.i.deletePhotoFile(old);
      _pending.remove(old);
    }
    _changed();
  }

  Future<void> _pick(bool camera) async {
    final names = await Store.i.pickPhotos(camera: camera);
    if (names.isEmpty) return;
    final old = _photo;
    setState(() => _photo = names.first);
    _pending.add(names.first);
    if (old != null && _pending.contains(old)) {
      Store.i.deletePhotoFile(old); // a photo taken and replaced before saving
      _pending.remove(old);
    }
    _changed();
    if (QuickSettings.i.autoSave) await _flush();
  }

  Future<void> _share() async {
    await _flush(commitDraft: true);
    if (_snag == null) {
      _toast('Add a photo or a description first');
      return;
    }
    setState(() => _busy = true);
    try {
      final sent = await shareQuickWhatsApp([_snag!]);
      if (mounted && !sent) _toast('Share cancelled - the snag is saved');
    } catch (e) {
      if (mounted) _toast('Could not share: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saved already - clear the form for the next snag (tower and area stay).
  Future<void> _next() async {
    await _flush(commitDraft: true);
    if (!mounted) return;
    setState(() {
      _snag = null;
      _photo = null;
      _savedPhoto = null;
      _closed = false;
      _categories = [];
      _remarks = [];
      _closePhoto = null;
      _savedClosePhoto = null;
      _closedDate = null;
      _dirty = false;
      _loc.clear();
      _desc.clear();
      _remarkInput.clear();
    });
    _toast('Saved - add the next one');
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete this snag?')) return;
    _timer?.cancel();
    _dirty = false;
    Store.i.deletePhotoFile(_photo);
    Store.i.deletePhotoFile(_closePhoto);
    if (_snag != null) widget.report.snags.remove(_snag);
    _snag = null;
    await Store.i.save();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _done() async {
    await _flush(commitDraft: true);
    if (mounted) Navigator.pop(context);
  }

  bool get _hasUnsaved => _dirty && !QuickSettings.i.autoSave;

  /// Back pressed with unsaved changes: ask instead of silently losing or saving them.
  Future<void> _confirmLeave() async {
    final r = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Save your changes?'),
        content: const Text('This snag has changes that are not saved yet.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'stay'), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(context, 'discard'), child: const Text('Discard')),
          FilledButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('Save')),
        ],
      ),
    );
    if (!mounted) return;
    if (r == 'save') {
      await _done();
    } else if (r == 'discard') {
      for (final n in _pending) {
        Store.i.deletePhotoFile(n);
      }
      _dirty = false;
      Navigator.pop(context);
    }
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t,
            style: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
      );

  Widget _photoBox() {
    final scheme = Theme.of(context).colorScheme;
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: _busy ? null : () => _pick(true),
              child: _photo == null
                  ? Container(
                      color: scheme.surfaceContainerHighest,
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.camera_alt, size: 48),
                            SizedBox(height: 8),
                            Text('Tap to take photo'),
                          ],
                        ),
                      ),
                    )
                  : Image.file(File(Store.i.photoPath(_photo!)), fit: BoxFit.cover),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Camera',
                    onPressed: _busy ? null : () => _pick(true),
                    icon: const Icon(Icons.photo_camera),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Gallery',
                    onPressed: _busy ? null : () => _pick(false),
                    icon: const Icon(Icons.photo_library),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One-tap chips you manage yourself: tap to pick, "Add" to save a new one,
  /// long-press to remove. Used for both Category and Tower.
  Widget _presetChips({
    required List<String> items,
    required String Function(String) label,
    required bool Function(String) isSelected,
    required void Function(String value, bool selected) onToggle,
    required String addTitle,
    required String addHint,
    required String removeTitle,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final p in items)
          GestureDetector(
            onLongPress: () async {
              if (await confirm(context, removeTitle.replaceAll('{}', label(p)))) {
                items.remove(p);
                await Store.i.save();
                if (mounted) setState(() {});
              }
            },
            child: ChoiceChip(
              label: Text(label(p)),
              selected: isSelected(p),
              onSelected: (v) {
                setState(() => onToggle(p, v));
                _changed();
              },
            ),
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 18),
          label: const Text('Add'),
          onPressed: () async {
            final v = await askText(context, addTitle, hint: addHint);
            if (v == null || v.isEmpty) return;
            if (!items.any((e) => e.toLowerCase() == v.toLowerCase())) {
              items.add(v);
              await Store.i.save();
            }
            if (!mounted) return;
            setState(() => onToggle(v, true));
            _changed();
          },
        ),
      ],
    );
  }

  Widget _categoryChips() => _presetChips(
        items: Store.i.quickCategories,
        label: (p) => p,
        isSelected: (p) => _categories.any((c) => c.toLowerCase() == p.toLowerCase()),
        onToggle: (p, sel) {
          _categories.removeWhere((c) => c.toLowerCase() == p.toLowerCase());
          if (sel) _categories.add(p);
        },
        addTitle: 'New category',
        addHint: 'e.g. Parking',
        removeTitle: 'Remove "{}" from the categories?',
      );

  Widget _towerChips() => _presetChips(
        items: Store.i.quickTowers,
        label: towerLabel,
        isSelected: (p) => _tower.text.trim().toLowerCase() == p.toLowerCase(),
        onToggle: (p, sel) => _tower.text = sel ? p : '',
        addTitle: 'New tower',
        addHint: 'e.g. A  (shown as Tower A)',
        removeTitle: 'Remove "{}" from the towers?',
      );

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
            Text(_isAddFlow ? 'Add snag' : 'Edit snag'),
            Row(
              children: [
                Icon(_saved ? Icons.check_circle_outline : Icons.edit_note,
                    size: 13, color: _saved ? Colors.green : Colors.orange),
                const SizedBox(width: 4),
                Text(
                    _saved
                        ? (auto ? 'Saved automatically' : 'All changes saved')
                        : (auto ? 'Saving...' : 'Unsaved changes'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
              ],
            ),
          ],
        ),
        actions: [
          if (_snag != null)
            IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          IconButton(tooltip: 'Save', icon: const Icon(Icons.check), onPressed: _done),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _photoBox(),
          _section('WHAT IS THE ISSUE?'),
          TextField(
            controller: _desc,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _changed(),
            decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Describe the issue',
                border: OutlineInputBorder()),
          ),
          _section('CATEGORY'),
          _categoryChips(),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Tap one or more categories. Long-press one to remove it from the list.',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          _section('WHERE? (BUILDING AND FLOOR)'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _tower,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => _changed(),
                  decoration: const InputDecoration(
                      labelText: 'Tower', hintText: 'e.g. A', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _area,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => _changed(),
                  decoration: const InputDecoration(
                      labelText: 'Floor / Area',
                      hintText: 'e.g. 7th Floor',
                      border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _towerChips(),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Add your towers once, long-press one to remove it',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _loc,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _changed(),
            decoration: const InputDecoration(
                labelText: 'Location (exact spot)',
                hintText: 'e.g. Flat 704 bathroom, near lift',
                helperText: 'Shown below the tower and floor',
                prefixIcon: Icon(Icons.place_outlined),
                border: OutlineInputBorder()),
          ),
          _section('STATUS'),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: false, label: Text('Open'), icon: Icon(Icons.error_outline)),
                ButtonSegment(
                    value: true, label: Text('Closed'), icon: Icon(Icons.check_circle_outline)),
              ],
              selected: {_closed},
              onSelectionChanged: (v) => _setStatus(v.first),
            ),
          ),
          if (_closed) ...[
            _section('CLOSING PHOTO (OPTIONAL)'),
            Text('Closed on ${fmtDT(_closedDate ?? DateTime.now())}',
                style: TextStyle(color: Theme.of(context).hintColor)),
            const SizedBox(height: 8),
            if (_closePhoto != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(File(Store.i.photoPath(_closePhoto!)),
                    height: 180, width: double.infinity, fit: BoxFit.cover, cacheWidth: 700),
              ),
            if (_closePhoto != null) const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                    onPressed: () => _pickClosePhoto(true),
                    icon: const Icon(Icons.photo_camera),
                    label: Text(_closePhoto == null ? 'Camera' : 'Retake')),
                OutlinedButton.icon(
                    onPressed: () => _pickClosePhoto(false),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Gallery')),
                if (_closePhoto != null)
                  TextButton.icon(
                      onPressed: _removeClosePhoto,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove photo')),
              ],
            ),
          ],
          _section('REMARKS (${_remarks.length})'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _remarkInput,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) {
                    _dirty = true;
                    if (_saved) setState(() => _saved = false);
                  },
                  decoration: const InputDecoration(
                      labelText: "Add today's remark", border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: IconButton.filled(
                    tooltip: 'Add remark', onPressed: _addRemark, icon: const Icon(Icons.add)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text(
              _remarks.isEmpty
                  ? 'Add a remark each day. Every one is saved with its date and time.'
                  : 'Newest first. Tap ⋮ to edit or delete a remark.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          for (var i = _remarks.length - 1; i >= 0; i--)
            Card(
              margin: const EdgeInsets.only(top: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.notes),
                title: Text(_remarks[i].text),
                subtitle: Text(fmtDT(_remarks[i].date)),
                trailing: IconButton(
                    icon: const Icon(Icons.more_vert), onPressed: () => _remarkMenu(i)),
                onLongPress: () => _remarkMenu(i),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _done,
                  icon: const Icon(Icons.save),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _share,
                  icon: _busy
                      ? const SizedBox(
                          width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.chat),
                  label: const Text('WhatsApp'),
                ),
              ),
              if (_isAddFlow) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _next,
                    icon: const Icon(Icons.add_a_photo),
                    label: const Text('Next'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    );
  }
}
