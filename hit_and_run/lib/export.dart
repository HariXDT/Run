import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/painting.dart' show Size, decodeImageFromList;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:syncfusion_flutter_xlsio/xlsio.dart' as xio;
import 'models.dart';
import 'photo_tools.dart';
import 'store.dart';

// photo quality of the export that is running (exports run one at a time)
PhotoQuality _q = PhotoQuality.original;

Future<Uint8List?> _bytes(String? name) => exportPhotoBytes(name, _q);

/// Only one area of a report (for "export this area"). null = the whole report.
Report _scope(Report r, String? area) {
  if (area == null) return r;
  final g = r.groups(includeEmpty: true).where((e) => e.key == area).firstOrNull;
  return Report(
    id: r.id,
    title: '${r.title} - $area',
    created: r.created,
    items: g?.value ?? [],
    folders: area == kUngrouped ? [] : [area],
  );
}

Future<String> _signature(Report r, ExportOptions o, {bool fitout = false}) => exportSignature(
      '${fitout ? 'fitout|' : ''}${jsonEncode(r.toJson())}',
      [for (final i in r.items) ...[...i.photos, i.desnagPhoto]],
      o.quality,
    );

Future<Size> _size(Uint8List b) async {
  final img = await decodeImageFromList(b);
  final s = Size(img.width.toDouble(), img.height.toDouble());
  img.dispose();
  return s;
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');

String _area(Item it, Report r) =>
    (it.folder.isEmpty || !r.folders.contains(it.folder)) ? kUngrouped : it.folder;

/// Excel columns:
/// Sr No | Date | MEP/Civil | Status | Area | Location | Photo 1..N (min 2) |
/// Description | Priority | De-snagging Photo | De-snagging Date | Remark
Future<bool> exportExcel(Report r, ExportOptions o, {String? area, bool fitout = false}) async {
  r = _scope(r, area);
  _q = o.quality;
  final sig = await _signature(r, o, fitout: fitout);
  final out = await exportFile(r.title, 'xlsx', prefix: fitout ? 'Fitout_' : '');
  if (await ExportCache.isFresh(out.path, sig)) {
    return deliverExport(out, r.title, o); // nothing changed: reuse the file
  }
  final items = r.ordered; // folder by folder
  var np = 2;
  for (final i in items) {
    if (i.photos.length > np) np = i.photos.length;
  }

  final heads = <String>[
    'Sr No',
    'Date',
    'MEP/Civil',
    'Status',
    'Area',
    'Location',
    for (var p = 1; p <= np; p++) '${fitout ? 'Before Photo' : 'Photo'} $p',
    'Description',
    'Priority',
    fitout ? 'After Photo' : 'De-snagging Photo',
    fitout ? 'After Date' : 'De-snagging Date',
    'Remark',
  ];
  final cPhoto0 = 7;
  final cDesc = 7 + np;
  final cPrio = 8 + np;
  final cDPhoto = 9 + np;
  final cDDate = 10 + np;
  final cRemark = 11 + np;

  final wb = xio.Workbook();
  final sh = wb.worksheets[0];
  sh.name = fitout ? 'Fitout' : 'Snag List';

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

  // Status colours: Open = red, Closed = green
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
  // cell sizes in pixels (the library converts them to Excel units itself)
  const photoBoxW = 159; // photo box: 159 px wide
  const photoBoxH = 200; // photo box: 200 px high
  const photoColPx = 165; // cell a little wider than the photo box
  const rowPx = 206; // cell a little taller than the photo box

  sh.setRowHeightInPixels(1, 32);
  sh.setColumnWidthInPixels(1, 50);
  sh.setColumnWidthInPixels(2, 95);
  sh.setColumnWidthInPixels(3, 95);
  sh.setColumnWidthInPixels(4, 80);
  sh.setColumnWidthInPixels(5, 120);
  sh.setColumnWidthInPixels(6, 120);
  for (var p = 0; p < np; p++) {
    sh.setColumnWidthInPixels(cPhoto0 + p, photoColPx);
  }
  sh.setColumnWidthInPixels(cDesc, 260);
  sh.setColumnWidthInPixels(cPrio, 85);
  sh.setColumnWidthInPixels(cDPhoto, photoColPx);
  sh.setColumnWidthInPixels(cDDate, 105);
  sh.setColumnWidthInPixels(cRemark, 220);

  // Scale each photo to fit inside the photo box, keeping its own proportions.
  Future<void> addPic(int row, int col, String? name) async {
    final b = await _bytes(name);
    if (b == null) return;
    final sz = await _size(b);
    final k = math.min(photoBoxW / sz.width, photoBoxH / sz.height);
    final pic = sh.pictures.addStream(row, col, b);
    pic.width = math.max(1, (sz.width * k).round());
    pic.height = math.max(1, (sz.height * k).round());
  }

  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final row = i + 2;
    sh.getRangeByIndex(row, 1, row, heads.length).cellStyle = cell;
    sh.setRowHeightInPixels(row, rowPx.toDouble());
    sh.getRangeByIndex(row, 1).setNumber((i + 1).toDouble());
    sh.getRangeByIndex(row, 2).setText(fmtDate(it.date));
    sh.getRangeByIndex(row, 3).setText(it.trade);
    final stat = sh.getRangeByIndex(row, 4);
    stat.setText(fitout ? (it.closed ? 'Done' : 'Pending') : (it.closed ? 'Closed' : 'Open'));
    stat.cellStyle = it.closed ? stClosed : stOpen;
    sh.getRangeByIndex(row, 5).setText(_area(it, r));
    sh.getRangeByIndex(row, 6).setText(it.location);
    for (var p = 0; p < it.photos.length && p < np; p++) {
      await addPic(row, cPhoto0 + p, it.photos[p]);
    }
    sh.getRangeByIndex(row, cDesc).setText(it.description);
    sh.getRangeByIndex(row, cPrio).setText(it.priority);
    await addPic(row, cDPhoto, it.desnagPhoto);
    sh.getRangeByIndex(row, cDDate).setText(fmtDate(it.desnagDate));
    sh.getRangeByIndex(row, cRemark).setText(it.remark);
  }

  // fit all columns to one page width (landscape) when viewed/printed
  sh.pageSetup.orientation = xio.ExcelPageOrientation.landscape;
  sh.pageSetup.isFitToPage = true;
  sh.pageSetup.fitToPagesWide = 1;
  sh.pageSetup.fitToPagesTall = 0;

  final data = wb.saveAsStream();
  wb.dispose();
  await out.writeAsBytes(data, flush: true);
  await ExportCache.mark(out.path, sig);
  return deliverExport(out, r.title, o);
}

/// PDF in the Report & Run style: header, folder headings, numbered items with
/// photo(s) scaled to their own aspect ratio, and Date / Area / Location / Description.
Future<bool> exportPdf(Report r, ExportOptions o, {String? area, bool fitout = false}) async {
  r = _scope(r, area);
  _q = o.quality;
  final sig = await _signature(r, o, fitout: fitout);
  final out = await exportFile(r.title, 'pdf', prefix: fitout ? 'Fitout_' : '');
  if (await ExportCache.isFresh(out.path, sig)) {
    return deliverExport(out, r.title, o); // nothing changed: reuse the file
  }
  final doc = pw.Document();
  final logo = pw.MemoryImage(
      (await rootBundle.load('assets/logo.png')).buffer.asUint8List());

  pw.TextStyle bold(double size) =>
      pw.TextStyle(fontSize: size, fontWeight: pw.FontWeight.bold);

  pw.Widget kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(width: 50, child: pw.Text(k, style: bold(9))),
            pw.Expanded(child: pw.Text(v, style: const pw.TextStyle(fontSize: 9))),
          ],
        ),
      );

  // coloured status badge: Open = red, Closed = green
  pw.Widget statusRow(bool closed) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.Row(
          children: [
            pw.SizedBox(width: 50, child: pw.Text('Status:', style: bold(9))),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: pw.BoxDecoration(
                color: closed ? PdfColors.green700 : PdfColors.red700,
                borderRadius: pw.BorderRadius.circular(3),
              ),
              child: pw.Text(
                fitout ? (closed ? 'DONE' : 'PENDING') : (closed ? 'CLOSED' : 'OPEN'),
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              ),
            ),
          ],
        ),
      );

  final nClosed = r.items.where((e) => e.closed).length;
  final nOpen = r.items.length - nClosed;

  final body = <pw.Widget>[];
  var n = 0;
  for (final g in r.groups()) {
    body.add(pw.Padding(
      padding: const pw.EdgeInsets.only(top: 6, bottom: 6),
      child: pw.Text(g.key, style: bold(16)),
    ));
    for (final it in g.value) {
      n++;
      final imgs = <pw.MemoryImage>[];
      for (final p in it.photos) {
        final b = await _bytes(p);
        if (b != null) imgs.add(pw.MemoryImage(b));
      }

      final text = pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(it.description.isEmpty ? '(no description)' : it.description,
              style: bold(13)),
          pw.SizedBox(height: 4),
          statusRow(it.closed),
          kv('Area:', g.key),
          kv('Date:', fmtDate(it.date)),
          if (it.location.isNotEmpty) kv('Location:', it.location),
          if (fitout && it.desnagDate != null) kv('Done on:', fmtDate(it.desnagDate)),
          if (fitout && it.remark.isNotEmpty) kv('Remark:', it.remark),
        ],
      );

      // Fitout: BEFORE photo on the left, AFTER photo beside it, details on the right
      if (fitout) {
        final ab = it.desnagPhoto == null ? null : await _bytes(it.desnagPhoto);
        final after = ab == null ? null : pw.MemoryImage(ab);
        pw.Widget shot(String label, pw.MemoryImage? im) => pw.SizedBox(
              width: 152,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(label, style: bold(8)),
                  pw.SizedBox(height: 2),
                  pw.SizedBox(
                    width: 152,
                    height: 175,
                    child: im == null
                        ? pw.Container(
                            decoration: pw.BoxDecoration(
                                border: pw.Border.all(color: PdfColors.grey400)),
                            alignment: pw.Alignment.center,
                            child: pw.Text('no photo',
                                style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                          )
                        : pw.Image(im, fit: pw.BoxFit.contain),
                  ),
                ],
              ),
            );
        final rows = imgs.isEmpty ? 1 : imgs.length;
        for (var k = 0; k < rows; k++) {
          body.add(pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(width: 26, child: pw.Text(k == 0 ? '($n)' : '', style: bold(9))),
                shot(k == 0 ? 'BEFORE' : 'BEFORE (${k + 1})', imgs.isEmpty ? null : imgs[k]),
                pw.SizedBox(width: 8),
                k == 0 ? shot('AFTER', after) : pw.SizedBox(width: 152),
                pw.SizedBox(width: 10),
                pw.Expanded(child: k == 0 ? text : pw.SizedBox()),
              ],
            ),
          ));
        }
        continue;
      }

      // max 4 photos per block so a block never gets taller than a page
      final chunks = <List<pw.MemoryImage>>[];
      for (var i = 0; i < imgs.length; i += 4) {
        chunks.add(imgs.sublist(i, math.min(i + 4, imgs.length)));
      }
      if (chunks.isEmpty) chunks.add(<pw.MemoryImage>[]);

      for (var c = 0; c < chunks.length; c++) {
        body.add(pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 26,
                child: pw.Text(c == 0 ? '($n)' : '', style: bold(9)),
              ),
              pw.SizedBox(
                width: 310,
                child: pw.Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final im in chunks[c])
                      pw.SizedBox(
                        width: 152,
                        height: 190,
                        child: pw.Image(im, fit: pw.BoxFit.contain),
                      ),
                  ],
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Expanded(child: c == 0 ? text : pw.SizedBox()),
            ],
          ),
        ));
      }
    }
  }
  if (body.isEmpty) body.add(pw.Text('No items in this report.'));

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
                      'Title: ${r.title}     Created: ${fmtDate(r.created)}     No. Items: ${r.items.length}     '),
              pw.TextSpan(
                  text: '${fitout ? 'Pending' : 'Open'}: $nOpen',
                  style: pw.TextStyle(
                      fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.red700)),
              pw.TextSpan(text: '     '),
              pw.TextSpan(
                  text: '${fitout ? 'Done' : 'Closed'}: $nClosed',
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
