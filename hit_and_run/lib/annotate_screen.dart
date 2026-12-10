import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

/// One pen stroke. Points are 0..1 across the photo, so the drawing lands in
/// the same place at any size (screen preview and saved photo).
class _Stroke {
  final Color color;
  final double width; // fraction of the photo's width
  final List<Offset> points;
  _Stroke(this.color, this.width, this.points);
}

void _paintAll(Canvas canvas, Size size, ui.Image img, List<_Stroke> strokes) {
  canvas.drawImageRect(
    img,
    Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
    Rect.fromLTWH(0, 0, size.width, size.height),
    Paint()..filterQuality = FilterQuality.medium,
  );
  for (final s in strokes) {
    final w = (s.width * size.width).clamp(1.5, 200.0);
    final p = Paint()
      ..color = s.color
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    Offset at(Offset o) => Offset(o.dx * size.width, o.dy * size.height);
    if (s.points.length == 1) {
      canvas.drawCircle(at(s.points.first), w / 2, p..style = PaintingStyle.fill);
    } else {
      final path = Path()..moveTo(at(s.points.first).dx, at(s.points.first).dy);
      for (final o in s.points.skip(1)) {
        final a = at(o);
        path.lineTo(a.dx, a.dy);
      }
      canvas.drawPath(path, p);
    }
  }
}

class _Painter extends CustomPainter {
  final ui.Image img;
  final List<_Stroke> strokes;
  _Painter(this.img, this.strokes);

  @override
  void paint(Canvas canvas, Size size) => _paintAll(canvas, size, img, strokes);

  @override
  bool shouldRepaint(covariant _Painter old) => true;
}

/// Freehand annotation. Saves the result over the original photo file.
///
/// The drawing is done at the photo's own size (never bigger than 2400 px), not
/// by taking a picture of the screen, so the saved photo is always clean.
class AnnotateScreen extends StatefulWidget {
  final String path;
  const AnnotateScreen({super.key, required this.path});

  @override
  State<AnnotateScreen> createState() => _AnnotateScreenState();
}

class _AnnotateScreenState extends State<AnnotateScreen> {
  static const _maxSide = 2400;
  static const _widths = [0.005, 0.009, 0.016]; // thin, medium, thick
  ui.Image? _img;
  String? _error;
  final strokes = <_Stroke>[];
  Color color = Colors.red;
  int widthIdx = 1;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _img?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.path).readAsBytes();
      var codec = await ui.instantiateImageCodec(bytes);
      var img = (await codec.getNextFrame()).image;
      final longest = img.width > img.height ? img.width : img.height;
      if (longest > _maxSide) {
        // very large photo: decode a smaller copy so the screen can show it safely
        img.dispose();
        final wide = img.width >= img.height;
        codec = await ui.instantiateImageCodec(bytes,
            targetWidth: wide ? _maxSide : null, targetHeight: wide ? null : _maxSide);
        img = (await codec.getNextFrame()).image;
      }
      if (!mounted) return;
      setState(() => _img = img);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not open this photo.');
    }
  }

  Future<void> _save() async {
    final img = _img;
    if (img == null) return;
    if (strokes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    setState(() => saving = true);
    try {
      final w = img.width, h = img.height;
      final rec = ui.PictureRecorder();
      _paintAll(Canvas(rec), Size(w.toDouble(), h.toDouble()), img, strokes);
      final out = await rec.endRecording().toImage(w, h);
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      out.dispose();
      Uint8List bytes = data!.buffer.asUint8List();
      try {
        // keep the file small: save as JPEG like the original photos
        final jpg = await FlutterImageCompress.compressWithList(
          bytes,
          minWidth: w,
          minHeight: h,
          quality: 92,
          format: CompressFormat.jpeg,
        );
        if (jpg.isNotEmpty) bytes = jpg;
      } catch (_) {}
      // write a new file first, then swap it in, so a failure never ruins the photo
      final tmp = File('${widget.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(widget.path);
      await FileImage(File(widget.path)).evict();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save the photo: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final img = _img;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Annotate'),
        actions: [
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo),
            onPressed: strokes.isEmpty ? null : () => setState(() => strokes.removeLast()),
          ),
          IconButton(
            tooltip: 'Save',
            icon: const Icon(Icons.check),
            onPressed: (saving || img == null) ? null : _save,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _error != null
                ? Center(child: Text(_error!, style: const TextStyle(color: Colors.white)))
                : img == null
                    ? const Center(child: CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, box) {
                          final scale = (box.maxWidth / img.width) < (box.maxHeight / img.height)
                              ? box.maxWidth / img.width
                              : box.maxHeight / img.height;
                          final dw = img.width * scale;
                          final dh = img.height * scale;
                          Offset norm(Offset p) => Offset(
                                (p.dx / dw).clamp(0.0, 1.0),
                                (p.dy / dh).clamp(0.0, 1.0),
                              );
                          return Center(
                            child: SizedBox(
                              width: dw,
                              height: dh,
                              child: GestureDetector(
                                onPanStart: (d) => setState(() => strokes.add(
                                    _Stroke(color, _widths[widthIdx], [norm(d.localPosition)]))),
                                onPanUpdate: (d) =>
                                    setState(() => strokes.last.points.add(norm(d.localPosition))),
                                child: CustomPaint(painter: _Painter(img, strokes)),
                              ),
                            ),
                          );
                        },
                      ),
          ),
          Container(
            color: Colors.black87,
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final c in [
                      Colors.red,
                      Colors.yellow,
                      Colors.blue,
                      Colors.green,
                      Colors.white,
                      Colors.black
                    ])
                      GestureDetector(
                        onTap: () => setState(() => color = c),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: color == c ? Colors.orange : Colors.grey,
                                width: color == c ? 4 : 1),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _widths.length; i++)
                      GestureDetector(
                        onTap: () => setState(() => widthIdx = i),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          width: 44,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: widthIdx == i ? Colors.orange : Colors.grey,
                                width: widthIdx == i ? 2 : 1),
                          ),
                          child: Container(
                            width: 26,
                            height: 2.0 + i * 3,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
