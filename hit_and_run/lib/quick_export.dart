import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_xlsio/xlsio.dart' as xio;
import 'models.dart';
import 'store.dart';

/// 05-12-2026  4:46 pm
String fmtDT(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  final ap = d.hour < 12 ? 'am' : 'pm';
  return '${fmtDate(d)}  $h:$m $ap';
}

/// The text shared on WhatsApp: description first, then the other details.
String quickTemplate(QuickSnag s, {bool bold = false}) {
  String b(String t) => bold ? '*$t*' : t;
  final sb = StringBuffer();
  if (s.description.trim().isNotEmpty) {
    sb.writeln('${b('Description:')} ${s.description.trim()}');
  }
  if (s.tower.trim().isNotEmpty) sb.writeln('${b('Tower:')} ${s.tower.trim()}');
  if (s.area.trim().isNotEmpty) sb.writeln('${b('Area:')} ${s.area.trim()}');
  if (s.location.trim().isNotEmpty) sb.writeln('${b('Location:')} ${s.location.trim()}');
  sb.writeln('${b('Date:')} ${fmtDT(s.date)}');
  return sb.toString().trimRight();
}

Future<Uint8List?> _bytes(String? name) async {
  if (name == null) return null;
  final f = File(Store.i.photoPath(name));
  return await f.exists() ? await f.readAsBytes() : null;
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');

/// Draws a dark info bar with the details on the bottom of the photo, so each
/// photo explains itself even when WhatsApp drops the caption.
Future<File?> _stamped(QuickSnag s, Directory outDir) async {
  final src = await _bytes(s.photo);
  if (src == null) return null;
  final codec = await ui.instantiateImageCodec(src);
  final img = (await codec.getNextFrame()).image;
  final w = img.width.toDouble();
  final h = img.height.toDouble();

  final head = [s.tower.trim(), s.area.trim()].where((e) => e.isNotEmpty).join('  |  ');
  final lines = <String>[
    if (head.isNotEmpty) head,
    if (s.location.trim().isNotEmpty) 'Location: ${s.location.trim()}',
    if (s.description.trim().isNotEmpty) s.description.trim(),
    fmtDT(s.date),
  ];

  final fs = w / 32;
  final pad = fs * 0.7;
  final gap = fs * 0.25;
  final painters = <TextPainter>[];
  for (var i = 0; i < lines.length; i++) {
    final isHead = i == 0 && head.isNotEmpty;
    painters.add(TextPainter(
      text: TextSpan(
        text: lines[i],
        style: TextStyle(
          color: Colors.white,
          fontSize: isHead ? fs * 1.15 : fs,
          fontWeight: isHead ? FontWeight.bold : FontWeight.normal,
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
  final f = File('${outDir.path}/qs_${_safe(s.id)}.png');
  await f.writeAsBytes(data!.buffer.asUint8List(), flush: true);
  return f;
}

/// Opens the share sheet with the photo(s) and text ready for WhatsApp.
/// Returns false if the person closed the share sheet without sending.
Future<bool> shareQuickWhatsApp(List<QuickSnag> snags) async {
  final tmp = await getTemporaryDirectory();
  final files = <XFile>[];
  for (final s in snags) {
    final f = await _stamped(s, tmp);
    if (f != null) files.add(XFile(f.path));
  }
  final text = snags.length == 1
      ? quickTemplate(snags.first, bold: true)
      : [
          for (var i = 0; i < snags.length; i++)
            '${i + 1}. ${quickTemplate(snags[i], bold: true)}'
        ].join('\n\n');
  final res = files.isEmpty
      ? await Share.share(text)
      : await Share.shareXFiles(files, text: text);
  return res.status != ShareResultStatus.dismissed;
}

Future<void> _shareFile(QuickReport r, String ext, List<int> data) async {
  Directory dir;
  try {
    dir = Store.i.exportsDir;
    await dir.create(recursive: true);
  } catch (_) {
    dir = await getTemporaryDirectory();
  }
  final f = File('${dir.path}/Quick_${_safe(r.title)}.$ext');
  await f.writeAsBytes(data, flush: true);
  await Share.shareXFiles([XFile(f.path)], text: r.title);
}

/// Excel: Sr No | Date | Tower | Area | Location | Photo | Description
Future<void> exportQuickExcel(QuickReport r, List<QuickSnag> snags) async {
  final heads = ['Sr No', 'Date', 'Tower', 'Area', 'Location', 'Photo', 'Description'];
  final wb = xio.Workbook();
  final sh = wb.worksheets[0];
  sh.name = 'Quick Snags';

  final hdr = wb.styles.add('hdr');
  hdr.bold = true;
  hdr.backColor = '#D9E1F2';
  hdr.hAlign = xio.HAlignType.center;
  hdr.vAlign = xio.VAlignType.center;
  hdr.wrapText = true;
  hdr.borders.all.lineStyle = xio.LineStyle.thin;

  final cell = wb.styles.add('cell');
  cell.wrapText = true;
  cell.hAlign = xio.HAlignType.center;
  cell.vAlign = xio.VAlignType.center;
  cell.borders.all.lineStyle = xio.LineStyle.thin;

  for (var c = 0; c < heads.length; c++) {
    final rg = sh.getRangeByIndex(1, c + 1);
    rg.setText(heads[c]);
    rg.cellStyle = hdr;
  }
  const boxW = 159, boxH = 200, rowPx = 206;
  sh.setRowHeightInPixels(1, 32);
  sh.setColumnWidthInPixels(1, 50);
  sh.setColumnWidthInPixels(2, 125);
  sh.setColumnWidthInPixels(3, 80);
  sh.setColumnWidthInPixels(4, 110);
  sh.setColumnWidthInPixels(5, 140);
  sh.setColumnWidthInPixels(6, 165);
  sh.setColumnWidthInPixels(7, 300);

  for (var i = 0; i < snags.length; i++) {
    final s = snags[i];
    final row = i + 2;
    sh.getRangeByIndex(row, 1, row, heads.length).cellStyle = cell;
    sh.setRowHeightInPixels(row, rowPx.toDouble());
    sh.getRangeByIndex(row, 1).setNumber((i + 1).toDouble());
    sh.getRangeByIndex(row, 2).setText(fmtDT(s.date));
    sh.getRangeByIndex(row, 3).setText(s.tower);
    sh.getRangeByIndex(row, 4).setText(s.area);
    sh.getRangeByIndex(row, 5).setText(s.location);
    sh.getRangeByIndex(row, 7).setText(s.description);
    final b = await _bytes(s.photo);
    if (b != null) {
      final im = await decodeImageFromList(b);
      final k = math.min(boxW / im.width, boxH / im.height);
      final pic = sh.pictures.addStream(row, 6, b);
      pic.width = math.max(1, (im.width * k).round());
      pic.height = math.max(1, (im.height * k).round());
      im.dispose();
    }
  }
  sh.pageSetup.orientation = xio.ExcelPageOrientation.landscape;
  sh.pageSetup.isFitToPage = true;
  sh.pageSetup.fitToPagesWide = 1;
  sh.pageSetup.fitToPagesTall = 0;

  final data = wb.saveAsStream();
  wb.dispose();
  await _shareFile(r, 'xlsx', data);
}

/// PDF: numbered snags with photo on the left, details on the right.
Future<void> exportQuickPdf(QuickReport r, List<QuickSnag> snags) async {
  final doc = pw.Document();
  final logo = pw.MemoryImage((await rootBundle.load('assets/logo.png')).buffer.asUint8List());

  pw.TextStyle bold(double size) => pw.TextStyle(fontSize: size, fontWeight: pw.FontWeight.bold);

  pw.Widget kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(width: 55, child: pw.Text(k, style: bold(9))),
            pw.Expanded(child: pw.Text(v, style: const pw.TextStyle(fontSize: 9))),
          ],
        ),
      );

  final body = <pw.Widget>[];
  for (var i = 0; i < snags.length; i++) {
    final s = snags[i];
    final b = await _bytes(s.photo);
    body.add(pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(width: 26, child: pw.Text('(${i + 1})', style: bold(9))),
          pw.SizedBox(
            width: 200,
            height: 190,
            child: b == null ? pw.SizedBox() : pw.Image(pw.MemoryImage(b), fit: pw.BoxFit.contain),
          ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(s.description.isEmpty ? '(no description)' : s.description,
                    style: bold(13)),
                pw.SizedBox(height: 4),
                if (s.tower.isNotEmpty) kv('Tower:', s.tower),
                if (s.area.isNotEmpty) kv('Area:', s.area),
                if (s.location.isNotEmpty) kv('Location:', s.location),
                kv('Date:', fmtDT(s.date)),
              ],
            ),
          ),
        ],
      ),
    ));
  }
  if (body.isEmpty) body.add(pw.Text('No snags in this report.'));

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.symmetric(horizontal: 40, vertical: 32),
    header: (ctx) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'Title: ${r.title}     Created: ${fmtDate(r.created)}     No. Items: ${snags.length}',
          style: bold(10),
        ),
        if (Store.i.company.isNotEmpty)
          pw.Text(Store.i.company, style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 4),
        pw.Divider(thickness: 1),
        pw.SizedBox(height: 4),
      ],
    ),
    footer: (ctx) => pw.Column(
      children: [
        pw.Divider(thickness: 1),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Row(children: [
              pw.Image(logo, width: 26, height: 26),
              pw.SizedBox(width: 6),
              pw.Text("Generated by 'Hit and Run'", style: bold(9)),
            ]),
            pw.Text('page ${ctx.pageNumber} of ${ctx.pagesCount}', style: bold(9)),
          ],
        ),
      ],
    ),
    build: (_) => body,
  ));

  await _shareFile(r, 'pdf', await doc.save());
}
