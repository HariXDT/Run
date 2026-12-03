import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class _Stroke {
  final Color color;
  final List<Offset> points;
  _Stroke(this.color, this.points);
}

class _Painter extends CustomPainter {
  final List<_Stroke> strokes;
  _Painter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final p = Paint()
        ..color = s.color
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, 2, p..style = PaintingStyle.fill);
      } else {
        final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
        for (final o in s.points.skip(1)) {
          path.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(path, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Painter old) => true;
}

/// Freehand annotation. Saves the result over the original photo file.
class AnnotateScreen extends StatefulWidget {
  final String path;
  const AnnotateScreen({super.key, required this.path});

  @override
  State<AnnotateScreen> createState() => _AnnotateScreenState();
}

class _AnnotateScreenState extends State<AnnotateScreen> {
  final key = GlobalKey();
  final strokes = <_Stroke>[];
  Color color = Colors.red;
  bool saving = false;

  Future<void> _save() async {
    if (strokes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    setState(() => saving = true);
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 3);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    await File(widget.path).writeAsBytes(data!.buffer.asUint8List(), flush: true);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Annotate'),
        actions: [
          IconButton(
            icon: const Icon(Icons.undo),
            onPressed: strokes.isEmpty ? null : () => setState(() => strokes.removeLast()),
          ),
          IconButton(icon: const Icon(Icons.check), onPressed: saving ? null : _save),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: Stack(
                  children: [
                    Image.file(File(widget.path), fit: BoxFit.contain),
                    Positioned.fill(
                      child: GestureDetector(
                        onPanStart: (d) => setState(() => strokes.add(_Stroke(color, [d.localPosition]))),
                        onPanUpdate: (d) => setState(() => strokes.last.points.add(d.localPosition)),
                        child: CustomPaint(painter: _Painter(strokes)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(
            color: Colors.black87,
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final c in [Colors.red, Colors.yellow, Colors.blue, Colors.green, Colors.white, Colors.black])
                  GestureDetector(
                    onTap: () => setState(() => color = c),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: color == c ? Colors.orange : Colors.grey, width: color == c ? 4 : 1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
