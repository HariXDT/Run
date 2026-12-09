import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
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
  String _category = '';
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
    _category = _snag?.category ?? '';
    _desc = TextEditingController(text: _snag?.description ?? '');
    _photo = _snag?.photo;
    _savedPhoto = _snag?.photo;
    _closed = _snag?.closed ?? false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    if (QuickSettings.i.autoSave && _dirty && _applyToModel()) {
      QuickSettings.i.remember(_tower.text, _area.text);
      unawaited(Store.i.save());
      unawaited(QuickSettings.i.save());
    }
    _tower.dispose();
    _area.dispose();
    _loc.dispose();
    _desc.dispose();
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
      _category.isNotEmpty;

  /// Copies the form into the snag (creating it the first time there is content).
  bool _applyToModel() {
    if (_snag == null) {
      if (!_hasContent) return false;
      _snag = QuickSnag(id: Store.i.newId(), date: DateTime.now());
      widget.report.snags.insert(0, _snag!);
    }
    _snag!
      ..category = _category
      ..tower = _tower.text.trim()
      ..area = _area.text.trim()
      ..location = _loc.text.trim()
      ..description = _desc.text.trim()
      ..closed = _closed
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

  Future<void> _flush() async {
    _timer?.cancel();
    if (!_dirty) return;
    _dirty = false;
    if (_applyToModel()) {
      QuickSettings.i.remember(_tower.text, _area.text);
      await Store.i.save();
      unawaited(QuickSettings.i.save());
      // a replaced photo is removed only once the new one is saved
      if (_savedPhoto != null && _savedPhoto != _photo) Store.i.deletePhotoFile(_savedPhoto);
      _savedPhoto = _photo;
      _pending.clear();
    }
    if (mounted) setState(() => _saved = true);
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
    await _flush();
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
    await _flush();
    if (!mounted) return;
    setState(() {
      _snag = null;
      _photo = null;
      _savedPhoto = null;
      _closed = false;
      _category = '';
      _dirty = false;
      _loc.clear();
      _desc.clear();
    });
    _toast('Saved - add the next one');
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete this snag?')) return;
    _timer?.cancel();
    _dirty = false;
    Store.i.deletePhotoFile(_photo);
    if (_snag != null) widget.report.snags.remove(_snag);
    _snag = null;
    await Store.i.save();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _done() async {
    await _flush();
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
    required void Function(String? value) onPick,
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
                setState(() => onPick(v ? p : null));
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
            setState(() => onPick(v));
            _changed();
          },
        ),
      ],
    );
  }

  Widget _categoryChips() => _presetChips(
        items: Store.i.quickCategories,
        label: (p) => p,
        isSelected: (p) => _category.toLowerCase() == p.toLowerCase(),
        onPick: (v) => _category = v ?? '',
        addTitle: 'New category',
        addHint: 'e.g. Parking',
        removeTitle: 'Remove "{}" from the categories?',
      );

  Widget _towerChips() => _presetChips(
        items: Store.i.quickTowers,
        label: towerLabel,
        isSelected: (p) => _tower.text.trim().toLowerCase() == p.toLowerCase(),
        onPick: (v) => _tower.text = v ?? '',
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
            child: Text('Long-press a category to remove it',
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
              onSelectionChanged: (v) {
                setState(() => _closed = v.first);
                _changed();
              },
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
