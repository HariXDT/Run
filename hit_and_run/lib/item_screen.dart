import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'quick_settings.dart';
import 'store.dart';
import 'annotate_screen.dart';
import 'widgets.dart';

class ItemScreen extends StatefulWidget {
  final Report report;
  final Item? item;
  const ItemScreen({super.key, required this.report, this.item});

  @override
  State<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends State<ItemScreen> with WidgetsBindingObserver {
  late Item it;
  late TextEditingController desc;
  late TextEditingController remark;
  late TextEditingController loc;
  Timer? _timer;
  bool _dirty = false;
  bool _saved = true;
  final Set<String> _pending = {}; // photos added in this session, not saved yet

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    it = widget.item?.copy() ?? Item(id: Store.i.newId(), date: DateTime.now());
    desc = TextEditingController(text: it.description);
    remark = TextEditingController(text: it.remark);
    loc = TextEditingController(text: it.location);
    if (!widget.report.folders.contains(it.folder)) it.folder = '';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    // leaving the screen: save anything not saved yet
    if (QuickSettings.i.autoSave && _dirty && _apply()) unawaited(Store.i.save());
    desc.dispose();
    remark.dispose();
    loc.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (QuickSettings.i.autoSave && state != AppLifecycleState.resumed) _flush();
  }

  bool get _hasContent =>
      desc.text.trim().isNotEmpty ||
      remark.text.trim().isNotEmpty ||
      loc.text.trim().isNotEmpty ||
      it.photos.isNotEmpty ||
      it.desnagPhoto != null;

  /// Puts the form into the report (a new snag is added once it has content).
  bool _apply() {
    it.description = desc.text.trim();
    it.remark = remark.text.trim();
    it.location = loc.text.trim();
    final list = widget.report.items;
    final idx = list.indexWhere((e) => e.id == it.id);
    if (idx >= 0) {
      list[idx] = it;
      return true;
    }
    if (!_hasContent) return false;
    list.add(it);
    return true;
  }

  /// Typing: save half a second after the last key.
  void _touch() {
    _dirty = true;
    if (QuickSettings.i.autoSave) {
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 500), _flush);
    }
    if (_saved) setState(() => _saved = false);
  }

  /// Taps, photos, dates: save straight away.
  Future<void> _touchNow() async {
    _dirty = true;
    if (QuickSettings.i.autoSave) {
      if (mounted) setState(() {});
      await _flush();
    } else if (mounted) {
      setState(() => _saved = false);
    }
  }

  Future<void> _flush() async {
    _timer?.cancel();
    if (!_dirty) return;
    _dirty = false;
    if (_apply()) await Store.i.save();
    _pending.clear();
    if (mounted) setState(() => _saved = true);
  }

  Future<void> _pickDate(DateTime initial, ValueChanged<DateTime> onPicked) async {
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) {
      setState(() => onPicked(d));
      await _touchNow();
    }
  }

  Future<void> _addPhotos(bool camera) async {
    final n = await Store.i.pickPhotos(camera: camera, multi: true);
    if (n.isNotEmpty) {
      setState(() => it.photos.addAll(n));
      _pending.addAll(n);
      await _touchNow();
    }
  }

  Future<void> _setDesnagPhoto(bool camera) async {
    final n = await Store.i.pickPhotos(camera: camera);
    if (n.isNotEmpty) {
      setState(() {
        it.desnagPhoto = n.first;
        it.desnagDate ??= DateTime.now();
      });
      _pending.add(n.first);
      await _touchNow();
    }
  }

  Future<void> _annotate(String name) async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => AnnotateScreen(path: Store.i.photoPath(name))),
    );
    if (ok == true) {
      imageCache.clear();
      imageCache.clearLiveImages();
      setState(() {});
    }
  }

  Widget _tile(String name, {required VoidCallback onRemove}) {
    return Stack(
      children: [
        GestureDetector(
          onTap: () => _annotate(name),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(
              File(Store.i.photoPath(name)),
              width: 100,
              height: 100,
              fit: BoxFit.cover,
              cacheWidth: 300,
              errorBuilder: (_, __, ___) => const SizedBox(width: 100, height: 100, child: Icon(Icons.broken_image)),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: InkWell(
            onTap: onRemove,
            child: const CircleAvatar(
              radius: 12,
              backgroundColor: Colors.black54,
              child: Icon(Icons.close, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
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
      _timer?.cancel();
      _dirty = false;
      Navigator.pop(context);
    }
  }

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
    if (name != null && name.isNotEmpty) {
      if (!widget.report.folders.contains(name)) {
        widget.report.folders.add(name);
        await Store.i.save();
      }
      setState(() => it.folder = name);
      await _touchNow();
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete this snag?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      _timer?.cancel();
      _dirty = false;
      widget.report.items.removeWhere((e) => e.id == it.id);
      await Store.i.save();
      if (mounted) Navigator.pop(context);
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
            Text(widget.item == null ? 'New snag' : 'Edit snag'),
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
          if (widget.item != null || widget.report.items.any((e) => e.id == it.id))
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
          IconButton(tooltip: 'Save', icon: const Icon(Icons.check), onPressed: _done),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: const Text('Date'),
            trailing: Text(fmtDate(it.date)),
            onTap: () => _pickDate(it.date, (d) => it.date = d),
          ),
          const SizedBox(height: 4),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'MEP', label: Text('MEP')),
              ButtonSegment(value: 'Civil', label: Text('Civil')),
            ],
            selected: {it.trade},
            onSelectionChanged: (s) {
              setState(() => it.trade = s.first);
              _touchNow();
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: desc,
            onChanged: (_) => _touch(),
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Description', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: it.folder,
                  decoration: const InputDecoration(labelText: 'Area', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem(value: '', child: Text(kUngrouped)),
                    for (final f in widget.report.folders) DropdownMenuItem(value: f, child: Text(f)),
                  ],
                  onChanged: (v) {
                    setState(() => it.folder = v ?? '');
                    _touchNow();
                  },
                ),
              ),
              IconButton(
                tooltip: 'Create area',
                icon: const Icon(Icons.create_new_folder),
                onPressed: _newFolder,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: loc,
            onChanged: (_) => _touch(),
            decoration: const InputDecoration(labelText: 'Location', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: it.priority,
            decoration: const InputDecoration(labelText: 'Priority (optional)', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: '', child: Text('None')),
              DropdownMenuItem(value: 'High', child: Text('High')),
              DropdownMenuItem(value: 'Medium', child: Text('Medium')),
              DropdownMenuItem(value: 'Low', child: Text('Low')),
            ],
            onChanged: (v) {
              setState(() => it.priority = v ?? '');
              _touchNow();
            },
          ),
          const SizedBox(height: 20),
          Text('Photos (${it.photos.length}) - optional', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in it.photos)
                _tile(p, onRemove: () {
                  setState(() => it.photos.remove(p));
                  _touchNow();
                }),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton.icon(
                  onPressed: () => _addPhotos(true),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Camera')),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                  onPressed: () => _addPhotos(false),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Gallery')),
            ],
          ),
          const Text('Tap a photo to annotate it.', style: TextStyle(fontSize: 12)),
          const Divider(height: 36),
          Row(
            children: [
              Text('De-snagging', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(width: 10),
              StatusBadge(closed: it.closed, small: false),
            ],
          ),
          const SizedBox(height: 8),
          if (it.desnagPhoto != null)
            Align(
              alignment: Alignment.centerLeft,
              child: _tile(it.desnagPhoto!, onRemove: () {
                setState(() => it.desnagPhoto = null);
                _touchNow();
              }),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton.icon(
                  onPressed: () => _setDesnagPhoto(true),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Camera')),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                  onPressed: () => _setDesnagPhoto(false),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Gallery')),
            ],
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_available),
            title: const Text('De-snagging date'),
            trailing: it.desnagDate == null
                ? const Text('Not set')
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(fmtDate(it.desnagDate)),
                    IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        setState(() => it.desnagDate = null);
                        _touchNow();
                      },
                    ),
                  ]),
            onTap: () => _pickDate(it.desnagDate ?? DateTime.now(), (d) => it.desnagDate = d),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: remark,
            onChanged: (_) => _touch(),
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Remark', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
              onPressed: _done, icon: const Icon(Icons.save), label: const Text('Save')),
          const SizedBox(height: 6),
          Center(
            child: Text(
                auto
                    ? 'Changes are saved automatically'
                    : 'Press Save to keep your changes (you are asked if you leave without saving)',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          const SizedBox(height: 40),
        ],
      ),
    ),
    );
  }
}
