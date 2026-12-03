import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_xlsio/xlsio.dart' as xio;
import 'models.dart';
import 'store.dart';

Future<Uint8List?> _bytes(String? name) async {
  if (name == null) return null;
  final f = File(Store.i.photoPath(name));
  return await f.exists() ? await f.readAsBytes() : null;
}

Future<Size> _size(Uint8List b) async {
  final img = await decodeImageFromList(b);
  final s = Size(img.width.toDouble(), img.height.toDouble());
  img.dispose();
  return s;
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');

Future<void> _share(Report r, String ext, List<int> data) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/${_safe(r.title)}.$ext');
  await f.writeAsBytes(data, flush: true);
  await Share.shareXFiles([XFile(f.path)], text: r.title);
}

/// Excel columns:
/// Sr No | Date | MEP/Civil | Photo 1..N (min 2) | Description | Priority |
/// De-snagging Photo | De-snagging Date | Remark
Future<void> exportExcel(Report r) async {
  final items = r.items;
  var np = 2;
  for (final i in items) {
    if (i.photos.length > np) np = i.photos.length;
  }

  final heads = <String>[
    'Sr No',
    'Date',
    'MEP/Civil',
    for (var p = 1; p <= np; p++) 'Photo $p',
    'Description',
    'Priority',
    'De-snagging Photo',
    'De-snagging Date',
    'Remark',
  ];
  final cDesc = 4 + np;
  final cPrio = 5 + np;
  final cDPhoto = 6 + np;
  final cDDate = 7 + np;
  final cRemark = 8 + np;

  final wb = xio.Workbook();
  final sh = wb.worksheets[0];
  sh.name = 'Snag List';

  final hdr = wb.styles.add('hdr');
  hdr.bold = true;
  hdr.backColor = '#D9E1F2';
  hdr.hAlign = xio.HAlignType.center;
  hdr.vAlign = xio.VAlignType.center;
  hdr.wrapText = true;
  hdr.borders.all.lineStyle = xio.LineStyle.thin;

  final cell = wb.styles.add('cell');
  cell.wrapText = true;
  cell.hAlign = xio.HAlignType.left;
  cell.vAlign = xio.VAlignType.top;
  cell.borders.all.lineStyle = xio.LineStyle.thin;

  for (var c = 0; c < heads.length; c++) {
    final rg = sh.getRangeByIndex(1, c + 1);
    rg.setText(heads[c]);
    rg.cellStyle = hdr;
  }
  sh.setRowHeightInPixels(1, 32);

  // column widths (pixels)
  sh.setColumnWidthInPixels(1, 50);
  sh.setColumnWidthInPixels(2, 90);
  sh.setColumnWidthInPixels(3, 90);
  for (var p = 0; p < np; p++) {
    sh.setColumnWidthInPixels(4 + p, 170);
  }
  sh.setColumnWidthInPixels(cDesc, 260);
  sh.setColumnWidthInPixels(cPrio, 80);
  sh.setColumnWidthInPixels(cDPhoto, 170);
  sh.setColumnWidthInPixels(cDDate, 100);
  sh.setColumnWidthInPixels(cRemark, 220);

  const boxW = 160.0, boxH = 120.0;

  Future<void> addPic(int row, int col, String? name) async {
    final b = await _bytes(name);
    if (b == null) return;
    final s = await _size(b);
    final k = (boxW / s.width < boxH / s.height) ? boxW / s.width : boxH / s.height;
    final pic = sh.pictures.addStream(row, col, b);
    pic.width = (s.width * k).round();
    pic.height = (s.height * k).round();
  }

  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final row = i + 2;
    sh.getRangeByIndex(row, 1, row, heads.length).cellStyle = cell;
    sh.setRowHeightInPixels(row, 130);
    sh.getRangeByIndex(row, 1).setNumber((i + 1).toDouble());
    sh.getRangeByIndex(row, 2).setText(fmtDate(it.date));
    sh.getRangeByIndex(row, 3).setText(it.trade);
    for (var p = 0; p < it.photos.length && p < np; p++) {
      await addPic(row, 4 + p, it.photos[p]);
    }
    sh.getRangeByIndex(row, cDesc).setText(it.description);
    sh.getRangeByIndex(row, cPrio).setText(it.priority);
    await addPic(row, cDPhoto, it.desnagPhoto);
    sh.getRangeByIndex(row, cDDate).setText(fmtDate(it.desnagDate));
    sh.getRangeByIndex(row, cRemark).setText(it.remark);
  }

  final data = wb.saveAsStream();
  wb.dispose();
  await _share(r, 'xlsx', data);
}

Future<void> exportPdf(Report r) async {
  final doc = pw.Document();

  pw.Widget t(String s, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.all(3),
        child: pw.Text(s,
            style: pw.TextStyle(
                fontSize: 9,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  final rows = <pw.TableRow>[
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: PdfColors.grey300),
      children: [
        t('Sr', bold: true),
        t('Date', bold: true),
        t('MEP/Civil', bold: true),
        t('Photos', bold: true),
        t('Description', bold: true),
        t('Priority', bold: true),
        t('De-snag Photo', bold: true),
        t('De-snag Date', bold: true),
        t('Remark', bold: true),
      ],
    ),
  ];

  for (var i = 0; i < r.items.length; i++) {
    final it = r.items[i];
    final pics = <pw.Widget>[];
    for (final p in it.photos) {
      final b = await _bytes(p);
      if (b != null) {
        pics.add(pw.Padding(
          padding: const pw.EdgeInsets.all(2),
          child: pw.Image(pw.MemoryImage(b), height: 80),
        ));
      }
    }
    final db = await _bytes(it.desnagPhoto);
    rows.add(pw.TableRow(
      verticalAlignment: pw.TableCellVerticalAlignment.top,
      children: [
        t('${i + 1}'),
        t(fmtDate(it.date)),
        t(it.trade),
        pw.Wrap(children: pics),
        t(it.description),
        t(it.priority),
        db == null
            ? pw.SizedBox()
            : pw.Padding(
                padding: const pw.EdgeInsets.all(2),
                child: pw.Image(pw.MemoryImage(db), height: 80)),
        t(fmtDate(it.desnagDate)),
        t(it.remark),
      ],
    ));
  }

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(24),
    header: (_) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Text(
        [if (Store.i.company.isNotEmpty) Store.i.company, r.title].join('  -  '),
        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
      ),
    ),
    build: (_) => [
      pw.Table(
        border: pw.TableBorder.all(width: 0.5),
        columnWidths: {
          0: const pw.FixedColumnWidth(24),
          1: const pw.FixedColumnWidth(52),
          2: const pw.FixedColumnWidth(44),
          3: const pw.FlexColumnWidth(3),
          4: const pw.FlexColumnWidth(2),
          5: const pw.FixedColumnWidth(44),
          6: const pw.FlexColumnWidth(1.5),
          7: const pw.FixedColumnWidth(52),
          8: const pw.FlexColumnWidth(1.5),
        },
        children: rows,
      ),
    ],
  ));

  await _share(r, 'pdf', await doc.save());
}
