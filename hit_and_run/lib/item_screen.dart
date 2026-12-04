import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'store.dart';
import 'annotate_screen.dart';

class ItemScreen extends StatefulWidget {
  final Report report;
  final Item? item;
  const ItemScreen({super.key, required this.report, this.item});

  @override
  State<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends State<ItemScreen> {
  late Item it;
  late TextEditingController desc;
  late TextEditingController remark;
  late TextEditingController loc;

  @override
  void initState() {
    super.initState();
    it = widget.item?.copy() ?? Item(id: Store.i.newId(), date: DateTime.now());
    desc = TextEditingController(text: it.description);
    remark = TextEditingController(text: it.remark);
    loc = TextEditingController(text: it.location);
    if (!widget.report.folders.contains(it.folder)) it.folder = '';
  }

  @override
  void dispose() {
    desc.dispose();
    remark.dispose();
    loc.dispose();
    super.dispose();
  }

  Future<void> _pickDate(DateTime initial, ValueChanged<DateTime> onPicked) async {
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => onPicked(d));
  }

  Future<void> _addPhotos(bool camera) async {
    final n = await Store.i.pickPhotos(camera: camera, multi: true);
    if (n.isNotEmpty) setState(() => it.photos.addAll(n));
  }

  Future<void> _setDesnagPhoto(bool camera) async {
    final n = await Store.i.pickPhotos(camera: camera);
    if (n.isNotEmpty) {
      setState(() {
        it.desnagPhoto = n.first;
        it.desnagDate ??= DateTime.now();
      });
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

  Future<void> _save() async {
    if (it.photos.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least 2 photos for a snag.')),
      );
      return;
    }
    it.description = desc.text.trim();
    it.remark = remark.text.trim();
    it.location = loc.text.trim();
    final list = widget.report.items;
    final idx = list.indexWhere((e) => e.id == it.id);
    if (idx >= 0) {
      list[idx] = it;
    } else {
      list.add(it);
    }
    await Store.i.save();
    if (mounted) Navigator.pop(context);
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
    if (name != null && name.isNotEmpty) {
      if (!widget.report.folders.contains(name)) {
        widget.report.folders.add(name);
        await Store.i.save();
      }
      setState(() => it.folder = name);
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
      widget.report.items.removeWhere((e) => e.id == it.id);
      await Store.i.save();
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? 'New snag' : 'Edit snag'),
        actions: [
          if (widget.item != null)
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
          IconButton(icon: const Icon(Icons.check), onPressed: _save),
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
            onSelectionChanged: (s) => setState(() => it.trade = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: desc,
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
                  decoration: const InputDecoration(labelText: 'Area (folder)', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem(value: '', child: Text(kUngrouped)),
                    for (final f in widget.report.folders) DropdownMenuItem(value: f, child: Text(f)),
                  ],
                  onChanged: (v) => setState(() => it.folder = v ?? ''),
                ),
              ),
              IconButton(
                tooltip: 'Create folder',
                icon: const Icon(Icons.create_new_folder),
                onPressed: _newFolder,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: loc,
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
            onChanged: (v) => setState(() => it.priority = v ?? ''),
          ),
          const SizedBox(height: 20),
          Text('Photos (${it.photos.length}, minimum 2)', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in it.photos)
                _tile(p, onRemove: () => setState(() => it.photos.remove(p))),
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
              Chip(
                label: Text(it.closed ? 'Closed' : 'Open'),
                backgroundColor: it.closed ? Colors.green.shade100 : Colors.orange.shade100,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (it.desnagPhoto != null)
            Align(
              alignment: Alignment.centerLeft,
              child: _tile(it.desnagPhoto!, onRemove: () => setState(() => it.desnagPhoto = null)),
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
                      onPressed: () => setState(() => it.desnagDate = null),
                    ),
                  ]),
            onTap: () => _pickDate(it.desnagDate ?? DateTime.now(), (d) => it.desnagDate = d),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: remark,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Remark', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save')),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
