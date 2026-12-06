import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'quick_settings.dart';
import 'quick_settings_screen.dart';
import 'store.dart';
import 'telegram.dart';

String _fmtDate(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  final ap = d.hour < 12 ? 'am' : 'pm';
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}  $h:$m $ap';
}

String _stamp2(int n) => n.toString().padLeft(2, '0');

/// Technician mode: take a photo, type tower / area / location / issue,
/// then send to WhatsApp, Telegram, or both.
class QuickSnagScreen extends StatefulWidget {
  const QuickSnagScreen({super.key});

  @override
  State<QuickSnagScreen> createState() => _QuickSnagScreenState();
}

class _QuickSnagScreenState extends State<QuickSnagScreen> {
  final _tower = TextEditingController(text: QuickSettings.i.lastTower);
  final _area = TextEditingController(text: QuickSettings.i.lastArea);
  final _loc = TextEditingController();
  final _issue = TextEditingController();
  final _picker = ImagePicker();
  String? _photo;
  bool _busy = false;

  @override
  void dispose() {
    _tower.dispose();
    _area.dispose();
    _loc.dispose();
    _issue.dispose();
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pick(ImageSource src) async {
    final x = await _picker.pickImage(
        source: src, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    if (x != null) setState(() => _photo = x.path);
  }

  String _template(DateTime when, {required bool bold}) {
    String b(String s) => bold ? '*$s*' : s;
    final t = QuickSettings.i;
    final sb = StringBuffer('${b('SNAG REPORT')}\n');
    if (_tower.text.trim().isNotEmpty) sb.writeln('${b('Tower:')} ${_tower.text.trim()}');
    if (_area.text.trim().isNotEmpty) sb.writeln('${b('Area:')} ${_area.text.trim()}');
    if (_loc.text.trim().isNotEmpty) sb.writeln('${b('Location:')} ${_loc.text.trim()}');
    if (_issue.text.trim().isNotEmpty) sb.writeln('${b('Issue:')} ${_issue.text.trim()}');
    sb.writeln('${b('Date:')} ${_fmtDate(when)}');
    if (t.techName.isNotEmpty) sb.writeln('${b('Reported by:')} ${t.techName}');
    return sb.toString().trimRight();
  }

  /// Draws a dark info bar with the details on the bottom of the photo, so the
  /// photo explains itself even if WhatsApp drops the caption.
  Future<File> _stampPhoto(String src, DateTime when) async {
    final codec = await ui.instantiateImageCodec(await File(src).readAsBytes());
    final img = (await codec.getNextFrame()).image;
    final w = img.width.toDouble();
    final h = img.height.toDouble();

    final lines = <String>[];
    final head = [_tower.text.trim(), _area.text.trim()].where((e) => e.isNotEmpty).join('  |  ');
    if (head.isNotEmpty) lines.add(head);
    if (_loc.text.trim().isNotEmpty) lines.add('Location: ${_loc.text.trim()}');
    lines.add('Issue: ${_issue.text.trim()}');
    lines.add(_fmtDate(when));

    final fs = w / 32;
    final pad = fs * 0.7;
    final gap = fs * 0.25;
    final painters = <TextPainter>[];
    for (var i = 0; i < lines.length; i++) {
      painters.add(TextPainter(
        text: TextSpan(
          text: lines[i],
          style: TextStyle(
            color: Colors.white,
            fontSize: i == 0 && head.isNotEmpty ? fs * 1.15 : fs,
            fontWeight: i == 0 && head.isNotEmpty ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 3,
        ellipsis: '...',
      )..layout(maxWidth: w - 2 * pad));
    }
    final barH = pad * 2 +
        painters.fold<double>(0, (a, t) => a + t.height) +
        (painters.length - 1) * gap;

    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawImage(img, Offset.zero, Paint());
    c.drawRect(Rect.fromLTWH(0, h - barH, w, barH), Paint()..color = const Color(0xCC000000));
    var y = h - barH + pad;
    for (final tp in painters) {
      tp.paint(c, Offset(pad, y));
      y += tp.height + gap;
    }
    final out = await rec.endRecording().toImage(img.width, img.height);
    final data = await out.toByteData(format: ui.ImageByteFormat.png);

    final dir = Directory('${Store.i.dir.path}/QuickSnags');
    await dir.create(recursive: true);
    final name =
        'snag_${when.year}${_stamp2(when.month)}${_stamp2(when.day)}_${_stamp2(when.hour)}${_stamp2(when.minute)}${_stamp2(when.second)}.png';
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(data!.buffer.asUint8List(), flush: true);
    return f;
  }

  Future<void> _send() async {
    final s = QuickSettings.i;
    if (_photo == null) {
      _toast('Take a photo first');
      return;
    }
    if (_issue.text.trim().isEmpty) {
      _toast('Describe the issue');
      return;
    }
    final wantsTg = s.mode == 'telegram' || s.mode == 'both';
    final wantsWa = s.mode == 'whatsapp' || s.mode == 'both';
    if (wantsTg && !s.telegramReady) {
      _toast('Set up Telegram first (settings icon, top right)');
      return;
    }

    setState(() => _busy = true);
    try {
      final now = DateTime.now();
      final file = await _stampPhoto(_photo!, now);

      s.lastTower = _tower.text.trim();
      s.lastArea = _area.text.trim();
      s.rememberTower(_tower.text);
      await s.save();

      // simple text log next to the photos
      try {
        final log = File('${file.parent.path}/log.txt');
        await log.writeAsString(
            '${_template(now, bold: false)}\nfile: ${file.uri.pathSegments.last}\n----\n',
            mode: FileMode.append);
      } catch (_) {}

      if (wantsTg) {
        final r = await Telegram.sendPhoto(
            s.botToken, s.chatId, file, _template(now, bold: false));
        if (!r.ok) {
          if (mounted) _toast('Telegram: ${r.message}');
          return; // keep the form so you can try again
        }
      }

      var shared = true;
      if (wantsWa) {
        final res = await Share.shareXFiles([XFile(file.path)],
            text: _template(now, bold: true));
        shared = res.status != ShareResultStatus.dismissed;
      }

      if (!mounted) return;
      if (!shared && !wantsTg) {
        _toast('Not shared - your snag is still here');
        return;
      }
      _toast(wantsTg && !shared
          ? 'Sent to Telegram (WhatsApp share was cancelled)'
          : 'Done - snag sent');
      setState(() {
        _photo = null;
        _loc.clear();
        _issue.clear();
      });
    } catch (e) {
      if (mounted) _toast('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = QuickSettings.i;
    final preview = _template(DateTime.now(), bold: false);
    final sendLabel = switch (s.mode) {
      'telegram' => 'Send to Telegram',
      'both' => 'Send to Telegram + WhatsApp',
      _ => 'Send to WhatsApp',
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quick snag'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: () async {
              await Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const QuickSettingsScreen()));
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GestureDetector(
            onTap: _busy ? null : () => _pick(ImageSource.camera),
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
                    : Image.file(File(_photo!), fit: BoxFit.cover, width: double.infinity),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _pick(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Pick from gallery'),
            ),
          ),
          TextField(
            controller: _tower,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Tower', border: OutlineInputBorder()),
          ),
          if (s.towers.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final t in s.towers)
                    ActionChip(
                      label: Text(t),
                      onPressed: () => setState(() => _tower.text = t),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _area,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
                labelText: 'Area / Floor', hintText: 'e.g. 7th Floor', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _loc,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
                labelText: 'Location', hintText: 'e.g. Flat 704 bathroom', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _issue,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
                labelText: 'Issue', hintText: 'Describe the problem', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText(preview),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Send to', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'whatsapp', label: Text('WhatsApp')),
              ButtonSegment(value: 'telegram', label: Text('Telegram')),
              ButtonSegment(value: 'both', label: Text('Both')),
            ],
            selected: {s.mode},
            onSelectionChanged: (v) {
              setState(() => s.mode = v.first);
              s.save();
            },
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _busy ? null : _send,
              icon: _busy
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send),
              label: Text(_busy ? 'Sending...' : sendLabel),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
