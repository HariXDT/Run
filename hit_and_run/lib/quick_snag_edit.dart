import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'quick_export.dart';
import 'quick_settings.dart';
import 'store.dart';

/// Add or edit one snag: photo, description, tower, area, location.
class QuickSnagEditScreen extends StatefulWidget {
  final QuickReport report;
  final QuickSnag? snag; // null = new snag
  const QuickSnagEditScreen({super.key, required this.report, this.snag});

  @override
  State<QuickSnagEditScreen> createState() => _QuickSnagEditScreenState();
}

class _QuickSnagEditScreenState extends State<QuickSnagEditScreen> {
  late final TextEditingController _tower =
      TextEditingController(text: widget.snag?.tower ?? QuickSettings.i.lastTower);
  late final TextEditingController _area =
      TextEditingController(text: widget.snag?.area ?? QuickSettings.i.lastArea);
  late final TextEditingController _loc = TextEditingController(text: widget.snag?.location ?? '');
  late final TextEditingController _desc =
      TextEditingController(text: widget.snag?.description ?? '');
  late String? _origPhoto = widget.snag?.photo;
  late String? _photo = widget.snag?.photo;
  bool _busy = false;
  bool _done = false; // true once saved, so the photo is kept

  bool get _isNew => widget.snag == null;

  @override
  void dispose() {
    // leaving without saving: remove a photo that was taken but never saved
    if (!_done && _photo != null && _photo != _origPhoto) Store.i.deletePhotoFile(_photo);
    _tower.dispose();
    _area.dispose();
    _loc.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pick(bool camera) async {
    final names = await Store.i.pickPhotos(camera: camera);
    if (names.isEmpty) return;
    if (_photo != null && _photo != _origPhoto) Store.i.deletePhotoFile(_photo);
    setState(() => _photo = names.first);
  }

  /// Saves the snag. Returns it, or null if something is missing.
  Future<QuickSnag?> _save() async {
    if (_desc.text.trim().isEmpty) {
      _toast('Describe the issue');
      return null;
    }
    final s = widget.snag ?? QuickSnag(id: Store.i.newId(), date: DateTime.now());
    s
      ..tower = _tower.text.trim()
      ..area = _area.text.trim()
      ..location = _loc.text.trim()
      ..description = _desc.text.trim()
      ..photo = _photo;
    if (_origPhoto != null && _origPhoto != _photo) Store.i.deletePhotoFile(_origPhoto);
    if (_isNew) widget.report.snags.insert(0, s);
    _done = true;
    QuickSettings.i.remember(s.tower, s.area);
    await QuickSettings.i.save();
    await Store.i.save();
    return s;
  }

  Future<void> _saveAndClose({bool share = false}) async {
    setState(() => _busy = true);
    try {
      final s = await _save();
      if (s == null) return;
      if (share) {
        final sent = await shareQuickWhatsApp([s]);
        if (mounted && !sent) _toast('Saved (WhatsApp share was cancelled)');
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _toast('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves, then clears the form for the next snag (tower and area are kept).
  Future<void> _saveAndNext() async {
    setState(() => _busy = true);
    try {
      final s = await _save();
      if (s == null) return;
      _toast('Saved - add the next one');
      setState(() {
        _photo = null;
        _origPhoto = null;
        _done = false;
        _loc.clear();
        _desc.clear();
      });
    } catch (e) {
      if (mounted) _toast('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final towers = QuickSettings.i.towers;
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Add snag' : 'Edit snag')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GestureDetector(
            onTap: _busy ? null : () => _pick(true),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: _photo == null
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.camera_alt, size: 48),
                            SizedBox(height: 8),
                            Text('Tap to take photo'),
                          ],
                        ),
                      )
                    : Image.file(File(Store.i.photoPath(_photo!)),
                        fit: BoxFit.cover, width: double.infinity),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _pick(false),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Pick from gallery'),
            ),
          ),
          TextField(
            controller: _desc,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Describe the issue',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tower,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Tower', border: OutlineInputBorder()),
          ),
          if (towers.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final t in towers)
                    ActionChip(label: Text(t), onPressed: () => setState(() => _tower.text = t)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _area,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
                labelText: 'Area / Floor', hintText: 'e.g. 7th Floor', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _loc,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Location',
                hintText: 'e.g. Flat 704 bathroom',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _saveAndClose(share: true),
              icon: const Icon(Icons.chat),
              label: const Text('Save & share on WhatsApp'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _saveAndClose(),
                  child: const Text('Save'),
                ),
              ),
              if (_isNew) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _saveAndNext,
                    child: const Text('Save & add next'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
