import 'dart:convert';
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
import 'photo_tools.dart';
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
  if (s.category.trim().isNotEmpty) sb.writeln('${b('Category:')} ${s.category.trim()}');
  // building and floor first (e.g. "Tower A  •  7th Floor"), the exact spot under it
  final where = whereLine(s);
  if (where.isNotEmpty) sb.writeln(b(where));
  if (s.location.trim().isNotEmpty) sb.writeln('${b('Location:')} ${s.location.trim()}');
  sb.writeln('${b('Status:')} ${s.closed ? 'Closed' : 'Open'}');
  if (s.closed && s.closedDate != null) {
    sb.writeln('${b('Closed on:')} ${fmtDT(s.closedDate!)}');
  }
  if (s.remarks.isNotEmpty) {
    final r = s.remarks.last; // the latest one
    sb.writeln('${b('Latest remark (${fmtDate(r.date)}):')} ${r.text}');
  }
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

  final head = whereLine(s, sep: '  |  ');
  final lines = <String>[
    if (head.isNotEmpty) head,
    if (s.location.trim().isNotEmpty) 'Location: ${s.location.trim()}',
    if (s.description.trim().isNotEmpty) s.description.trim(),
    [if (s.category.trim().isNotEmpty) s.category.trim(), s.closed ? 'Closed' : 'Open', fmtDT(s.date)]
        .join('  |  '),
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

/// White card with black text, used when SEVERAL snags are shared at once:
/// photo on top, then a status badge, the description and the other details.
Future<File> _card(QuickSnag s, Directory outDir) async {
  const w = 1000.0;
  const m = 36.0;
  const innerW = w - 2 * m;

  ui.Image? img;
  final src = await _bytes(s.photo);
  if (src != null) {
    final codec = await ui.instantiateImageCodec(src);
    img = (await codec.getNextFrame()).image;
  }
  var photoW = 0.0, photoH = 0.0;
  if (img != null) {
    final k = math.min(innerW / img.width, 800 / img.height);
    photoW = img.width * k;
    photoH = img.height * k;
  }

  const black = Color(0xFF000000);
  TextPainter paint(InlineSpan span, {int lines = 6}) => TextPainter(
        text: span,
        textDirection: TextDirection.ltr,
        maxLines: lines,
        ellipsis: '...',
      )..layout(maxWidth: innerW);
  TextSpan kv(String k, String v) => TextSpan(
        style: const TextStyle(color: black, fontSize: 34),
        children: [
          TextSpan(text: '$k ', style: const TextStyle(fontWeight: FontWeight.bold)),
          TextSpan(text: v),
        ],
      );

  final badge = TextPainter(
    text: TextSpan(
      text: s.closed ? 'CLOSED' : 'OPEN',
      style: const TextStyle(
          color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 1),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final badgeW = badge.width + 36;
  final badgeH = badge.height + 16;
  final catText = s.category.trim();
  final cat = catText.isEmpty
      ? null
      : (TextPainter(
          text: TextSpan(
            text: catText,
            style: const TextStyle(color: black, fontSize: 28, fontWeight: FontWeight.bold),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '...',
        )..layout(maxWidth: innerW - badgeW - 14 - 36));

  final desc = paint(
    TextSpan(
      text: s.description.trim().isEmpty ? '(no description)' : s.description.trim(),
      style: const TextStyle(color: black, fontSize: 44, fontWeight: FontWeight.bold),
    ),
    lines: 8,
  );
  final details = <TextPainter>[
    if (whereLine(s).isNotEmpty)
      paint(
        TextSpan(
          text: whereLine(s),
          style: const TextStyle(color: black, fontSize: 36, fontWeight: FontWeight.bold),
        ),
        lines: 2,
      ),
    if (s.location.trim().isNotEmpty) paint(kv('Location:', s.location.trim()), lines: 3),
    paint(kv('Date:', fmtDT(s.date)), lines: 2),
  ];

  // remarks (latest 5, newest first), closing date and the closing photo
  final extras = <TextPainter>[];
  if (s.closed && s.closedDate != null) {
    extras.add(paint(kv('Closed on:', fmtDT(s.closedDate!)), lines: 2));
  }
  if (s.remarks.isNotEmpty) {
    extras.add(paint(
        const TextSpan(
            text: 'Remarks',
            style: TextStyle(color: black, fontSize: 34, fontWeight: FontWeight.bold)),
        lines: 1));
    for (final rm in s.remarks.reversed.take(5)) {
      extras.add(paint(kv('${fmtDate(rm.date)}:', rm.text), lines: 3));
    }
  }
  ui.Image? cimg;
  final csrc = await _bytes(s.closePhoto);
  if (csrc != null) {
    final ccodec = await ui.instantiateImageCodec(csrc);
    cimg = (await ccodec.getNextFrame()).image;
  }
  var cW = 0.0, cH = 0.0;
  if (cimg != null) {
    final k = math.min(innerW / cimg.width, 520 / cimg.height);
    cW = cimg.width * k;
    cH = cimg.height * k;
  }

  const gap = 12.0;
  final h = m +
      (img != null ? photoH + 24 : 0) +
      badgeH +
      16 +
      desc.height +
      16 +
      details.fold<double>(0, (a, t) => a + t.height) +
      (details.length - 1) * gap +
      (extras.isEmpty ? 0 : 16 + extras.fold<double>(0, (a, t) => a + t.height) + extras.length * gap) +
      (cimg != null ? 16 + cH : 0) +
      m;

  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
  c.drawRect(
    Rect.fromLTWH(1, 1, w - 2, h - 2),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFFBDBDBD),
  );

  var y = m;
  if (img != null) {
    final dst = Rect.fromLTWH(m + (innerW - photoW) / 2, y, photoW, photoH);
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(dst, const Radius.circular(14)));
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
    c.restore();
    y += photoH + 24;
  }
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(m, y, badgeW, badgeH), const Radius.circular(8)),
    Paint()..color = s.closed ? const Color(0xFF2E7D32) : const Color(0xFFC62828),
  );
  badge.paint(c, Offset(m + 18, y + 8));
  if (cat != null) {
    final cx = m + badgeW + 14;
    c.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(cx, y, cat.width + 36, badgeH), const Radius.circular(8)),
      Paint()..color = const Color(0xFFE0E0E0),
    );
    cat.paint(c, Offset(cx + 18, y + (badgeH - cat.height) / 2));
  }
  y += badgeH + 16;
  desc.paint(c, Offset(m, y));
  y += desc.height + 16;
  for (final t in details) {
    t.paint(c, Offset(m, y));
    y += t.height + gap;
  }
  if (extras.isNotEmpty) {
    y += 4;
    for (final t in extras) {
      t.paint(c, Offset(m, y));
      y += t.height + gap;
    }
  }
  if (cimg != null) {
    final dst = Rect.fromLTWH(m + (innerW - cW) / 2, y + 4, cW, cH);
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(dst, const Radius.circular(14)));
    c.drawImageRect(
      cimg,
      Rect.fromLTWH(0, 0, cimg.width.toDouble(), cimg.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
    c.restore();
    cimg.dispose();
  }

  final out = await rec.endRecording().toImage(w.toInt(), h.ceil());
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  img?.dispose();
  final f = File('${outDir.path}/qs_card_${_safe(s.id)}.png');
  await f.writeAsBytes(data!.buffer.asUint8List(), flush: true);
  return f;
}

/// Opens the share sheet for WhatsApp.
/// One snag  -> photo with the details bar + normal text message.
/// Many snags -> one white card (black text) per snag, no extra text.
/// Returns false if the person closed the share sheet without sending.
Future<bool> shareQuickWhatsApp(List<QuickSnag> snags) async {
  final tmp = await getTemporaryDirectory();
  if (snags.length == 1) {
    final s = snags.first;
    final f = await _stamped(s, tmp);
    final text = quickTemplate(s, bold: true);
    final res = f == null
        ? await Share.share(text)
        : await Share.shareXFiles([XFile(f.path)], text: text);
    return res.status != ShareResultStatus.dismissed;
  }
  final files = <XFile>[];
  for (final s in snags) {
    files.add(XFile((await _card(s, tmp)).path));
  }
  final res = await Share.shareXFiles(files);
  return res.status != ShareResultStatus.dismissed;
}

Future<String> _quickSignature(QuickReport r, List<QuickSnag> snags, ExportOptions o) =>
    exportSignature(
      jsonEncode({
        't': r.title,
        'c': r.created.toIso8601String(),
        's': snags.map((e) => e.toJson()).toList(),
      }),
      [for (final e in snags) ...[e.photo, e.closePhoto]],
      o.quality,
    );

/// Excel: Sr No | Date | Tower | Area | Location | Photo | Description
Future<bool> exportQuickExcel(QuickReport r, List<QuickSnag> snags, ExportOptions o) async {
  final sig = await _quickSignature(r, snags, o);
  final out = await exportFile(r.title, 'xlsx', prefix: 'Quick_');
  if (await ExportCache.isFresh(out.path, sig)) {
    return deliverExport(out, r.title, o); // nothing changed: reuse the file
  }
  final heads = [
    'Sr No',
    'Date',
    'Status',
    'Category',
    'Tower',
    'Area / Floor',
    'Location',
    'Photo',
    'Description',
    'Remarks',
    'Closed on',
    'Closing Photo',
  ];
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

  xio.Style statusStyle(String name, String bg, String fg) {
    final st = wb.styles.add(name);
    st.backColor = bg;
    st.fontColor = fg;
    st.bold = true;
    st.wrapText = true;
    st.hAlign = xio.HAlignType.center;
    st.vAlign = xio.VAlignType.center;
    st.borders.all.lineStyle = xio.LineStyle.thin;
    return st;
  }

  final stOpen = statusStyle('stOpen', '#FFC7CE', '#9C0006');
  final stClosed = statusStyle('stClosed', '#C6EFCE', '#006100');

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
  sh.setColumnWidthInPixels(5, 90);
  sh.setColumnWidthInPixels(6, 110);
  sh.setColumnWidthInPixels(7, 140);
  sh.setColumnWidthInPixels(8, 165);
  sh.setColumnWidthInPixels(9, 300);
  sh.setColumnWidthInPixels(10, 320);
  sh.setColumnWidthInPixels(11, 125);
  sh.setColumnWidthInPixels(12, 165);

  for (var i = 0; i < snags.length; i++) {
    final s = snags[i];
    final row = i + 2;
    sh.getRangeByIndex(row, 1, row, heads.length).cellStyle = cell;
    sh.setRowHeightInPixels(row, rowPx.toDouble()); // same fixed row as the main snag Excel
    sh.getRangeByIndex(row, 1).setNumber((i + 1).toDouble());
    sh.getRangeByIndex(row, 2).setText(fmtDT(s.date));
    final stat = sh.getRangeByIndex(row, 3);
    stat.setText(s.closed ? 'Closed' : 'Open');
    stat.cellStyle = s.closed ? stClosed : stOpen;
    sh.getRangeByIndex(row, 4).setText(s.category);
    sh.getRangeByIndex(row, 5).setText(towerLabel(s.tower));
    sh.getRangeByIndex(row, 6).setText(s.area);
    sh.getRangeByIndex(row, 7).setText(s.location);
    sh.getRangeByIndex(row, 9).setText(s.description);
    // the row stays one fixed height, so long histories show their latest remarks here
    // and the full list is on the "Remarks" sheet
    const maxShown = 6;
    final shown = s.remarks.length > maxShown
        ? s.remarks.sublist(s.remarks.length - maxShown)
        : s.remarks;
    sh.getRangeByIndex(row, 10).setText([
      if (s.remarks.length > maxShown)
        '(${s.remarks.length - maxShown} earlier remarks are on the Remarks sheet)',
      ...shown.map((rm) => '${fmtDT(rm.date)}: ${rm.text}'),
    ].join('\n'));
    if (s.closedDate != null) sh.getRangeByIndex(row, 11).setText(fmtDT(s.closedDate!));
    final cb = await exportPhotoBytes(s.closePhoto, o.quality);
    if (cb != null) {
      final cim = await decodeImageFromList(cb);
      final ck = math.min(boxW / cim.width, boxH / cim.height);
      final cpic = sh.pictures.addStream(row, 12, cb);
      cpic.width = math.max(1, (cim.width * ck).round());
      cpic.height = math.max(1, (cim.height * ck).round());
      cim.dispose();
    }
    final b = await exportPhotoBytes(s.photo, o.quality);
    if (b != null) {
      final im = await decodeImageFromList(b);
      final k = math.min(boxW / im.width, boxH / im.height);
      final pic = sh.pictures.addStream(row, 8, b);
      pic.width = math.max(1, (im.width * k).round());
      pic.height = math.max(1, (im.height * k).round());
      im.dispose();
    }
  }
  // One empty spare row under the data: the Excel library otherwise reads the wrong row
  // size for the last row and shrinks that row's photo to a thin strip.
  sh.setRowHeightInPixels(snags.length + 2, 20);
  sh.pageSetup.orientation = xio.ExcelPageOrientation.landscape;
  sh.pageSetup.isFitToPage = true;
  sh.pageSetup.fitToPagesWide = 1;
  sh.pageSetup.fitToPagesTall = 0;

  // second sheet: every remark on its own row, nothing cut off
  if (snags.any((e) => e.remarks.isNotEmpty)) {
    final rs = wb.worksheets.addWithName('Remarks');
    const rHeads = ['Sr No', 'Snag', 'Date & time', 'Remark'];
    for (var c = 0; c < rHeads.length; c++) {
      final rg = rs.getRangeByIndex(1, c + 1);
      rg.setText(rHeads[c]);
      rg.cellStyle = hdr;
    }
    rs.setRowHeightInPixels(1, 32);
    rs.setColumnWidthInPixels(1, 50);
    rs.setColumnWidthInPixels(2, 280);
    rs.setColumnWidthInPixels(3, 140);
    rs.setColumnWidthInPixels(4, 520);
    var rr = 2;
    for (var i = 0; i < snags.length; i++) {
      for (final rm in snags[i].remarks) {
        rs.getRangeByIndex(rr, 1, rr, 4).cellStyle = cell;
        rs.getRangeByIndex(rr, 1).setNumber((i + 1).toDouble());
        rs.getRangeByIndex(rr, 2).setText(snags[i].description);
        rs.getRangeByIndex(rr, 3).setText(fmtDT(rm.date));
        rs.getRangeByIndex(rr, 4).setText(rm.text);
        final lines = math.max(
            1, math.max((rm.text.length / 70).ceil(), (snags[i].description.length / 38).ceil()));
        rs.setRowHeightInPixels(rr, math.max(26, lines * 19 + 6).toDouble());
        rr++;
      }
    }
    rs.pageSetup.orientation = xio.ExcelPageOrientation.landscape;
    rs.pageSetup.isFitToPage = true;
    rs.pageSetup.fitToPagesWide = 1;
    rs.pageSetup.fitToPagesTall = 0;
  }

  final data = wb.saveAsStream();
  wb.dispose();
  await out.writeAsBytes(data, flush: true);
  await ExportCache.mark(out.path, sig);
  return deliverExport(out, r.title, o);
}

/// PDF: numbered snags with photo on the left, details on the right.
Future<bool> exportQuickPdf(QuickReport r, List<QuickSnag> snags, ExportOptions o) async {
  final sig = await _quickSignature(r, snags, o);
  final out = await exportFile(r.title, 'pdf', prefix: 'Quick_');
  if (await ExportCache.isFresh(out.path, sig)) {
    return deliverExport(out, r.title, o); // nothing changed: reuse the file
  }
  final doc = pw.Document(theme: await pdfTheme());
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

  // coloured status badge: Open = red, Closed = green
  pw.Widget statusRow(bool closed) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.Row(
          children: [
            pw.SizedBox(width: 55, child: pw.Text('Status:', style: bold(9))),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: pw.BoxDecoration(
                color: closed ? PdfColors.green700 : PdfColors.red700,
                borderRadius: pw.BorderRadius.circular(3),
              ),
              child: pw.Text(
                closed ? 'CLOSED' : 'OPEN',
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              ),
            ),
          ],
        ),
      );

  final nClosed = snags.where((e) => e.closed).length;
  final nOpen = snags.length - nClosed;

  final body = <pw.Widget>[];
  for (var i = 0; i < snags.length; i++) {
    final s = snags[i];
    final b = await exportPhotoBytes(s.photo, o.quality);
    final cb = await exportPhotoBytes(s.closePhoto, o.quality);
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
                statusRow(s.closed),
                if (s.category.isNotEmpty) kv('Category:', s.category),
                if (whereLine(s).isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 2, top: 2),
                    child: pw.Text(whereLine(s), style: bold(10)),
                  ),
                if (s.location.isNotEmpty) kv('Location:', s.location),
                if (s.closed && s.closedDate != null) kv('Closed on:', fmtDT(s.closedDate!)),
                kv('Date:', fmtDT(s.date)),
                if (cb != null) ...[
                  pw.SizedBox(height: 6),
                  pw.Text('Closing photo', style: bold(9)),
                  pw.SizedBox(height: 2),
                  pw.SizedBox(
                    height: 110,
                    child: pw.Image(pw.MemoryImage(cb), fit: pw.BoxFit.contain),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ));
    // remarks go below the snag, one line each, so a long history can run over pages
    if (s.remarks.isNotEmpty) {
      body.add(pw.Padding(
        padding: const pw.EdgeInsets.only(left: 26, bottom: 2),
        child: pw.Text('Remarks (${s.remarks.length})', style: bold(9)),
      ));
      for (final rm in s.remarks) {
        body.add(pw.Padding(
          padding: const pw.EdgeInsets.only(left: 26, bottom: 2),
          child: pw.Text('${fmtDT(rm.date)}: ${rm.text}',
              style: const pw.TextStyle(fontSize: 9)),
        ));
      }
      body.add(pw.SizedBox(height: 8));
    }
  }
  if (body.isEmpty) body.add(pw.Text('No snags in this report.'));

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.symmetric(horizontal: 40, vertical: 32),
    header: (ctx) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.RichText(
          text: pw.TextSpan(
            style: bold(10),
            children: [
              pw.TextSpan(
                  text:
                      'Title: ${r.title}     Created: ${fmtDate(r.created)}     No. Items: ${snags.length}     '),
              pw.TextSpan(
                  text: 'Open: $nOpen',
                  style: pw.TextStyle(
                      fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.red700)),
              pw.TextSpan(text: '     '),
              pw.TextSpan(
                  text: 'Closed: $nClosed',
                  style: pw.TextStyle(
                      fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.green700)),
            ],
          ),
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
              pw.Text("Generated by 'Run Snag'", style: bold(9)),
            ]),
            pw.Text('page ${ctx.pageNumber} of ${ctx.pagesCount}', style: bold(9)),
          ],
        ),
      ],
    ),
    build: (_) => body,
  ));

  await out.writeAsBytes(await doc.save(), flush: true);
  await ExportCache.mark(out.path, sig);
  return deliverExport(out, r.title, o);
}
