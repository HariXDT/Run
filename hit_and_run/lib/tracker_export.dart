import 'dart:convert';
import 'dart:math' as math;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:syncfusion_flutter_xlsio/xlsio.dart' as xio;
import 'models.dart';
import 'photo_tools.dart';

/// A tracker and the rows to export (all of them, or only the ones you filtered).
class TrackerSheet {
  final Tracker tracker;
  final List<TrackerRow> rows;
  TrackerSheet(this.tracker, this.rows);
}

String _fmtCell(TrackerColumn c, String v) {
  if (v.isEmpty) return '';
  if (c.type == 'date') {
    final d = DateTime.tryParse(v);
    return d == null ? v : fmtDate(d);
  }
  return v;
}

double _colPx(TrackerColumn c, bool isKey) {
  if (isKey) return 95;
  switch (c.type) {
    case 'date':
      return 115;
    case 'text':
      return 250;
    case 'number':
      return 95;
    default:
      return 135; // mark
  }
}

String _sheetName(String title, Set<String> used) {
  var n = title.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  if (n.isEmpty) n = 'Sheet';
  if (n.length > 31) n = n.substring(0, 31);
  var out = n, i = 2;
  while (used.contains(out.toLowerCase())) {
    final suffix = ' ($i)';
    out = (n.length + suffix.length > 31 ? n.substring(0, 31 - suffix.length) : n) + suffix;
    i++;
  }
  used.add(out.toLowerCase());
  return out;
}

Future<String> _sig(List<TrackerSheet> sheets) => exportSignature(
      jsonEncode([
        for (final s in sheets)
          {
            ...s.tracker.toJson()..remove('rows'),
            'rows': [for (final r in s.rows) r.toJson()],
          }
      ]),
      const [],
      PhotoQuality.original,
    );

String _fileTitle(List<TrackerSheet> sheets) =>
    sheets.length == 1 ? sheets.first.tracker.title : 'All wings';

/// Excel in the paper layout: bold merged title, bordered header row, bordered rows.
Future<bool> exportTrackerExcel(List<TrackerSheet> sheets, ExportOptions o) async {
  final sig = await _sig(sheets);
  final out = await exportFile(_fileTitle(sheets), 'xlsx', prefix: 'Tracker_');
  if (await ExportCache.isFresh(out.path, sig)) return deliverExport(out, _fileTitle(sheets), o);

  final wb = xio.Workbook();
  xio.Style mk(String name,
      {bool bold = false, bool wrap = true, String? back, double? size, bool left = false}) {
    final st = wb.styles.add(name);
    st.bold = bold;
    st.wrapText = wrap;
    if (back != null) st.backColor = back;
    if (size != null) st.fontSize = size;
    st.hAlign = left ? xio.HAlignType.left : xio.HAlignType.center;
    st.vAlign = xio.VAlignType.center;
    st.borders.all.lineStyle = xio.LineStyle.thin;
    return st;
  }

  final title = mk('t_title', bold: true, size: 13);
  final head = mk('t_head', bold: true, back: '#D9E1F2');
  final cellC = mk('t_cellc');
  final cellL = mk('t_celll', left: true);

  final used = <String>{};
  for (var si = 0; si < sheets.length; si++) {
    final t = sheets[si].tracker;
    final rows = sheets[si].rows;
    final sh = si == 0 ? wb.worksheets[0] : wb.worksheets.add();
    sh.name = _sheetName(t.title, used);

    final cols = t.columns;
    final n = cols.length + (t.showSrNo ? 1 : 0);
    if (n == 0) continue;
    var c0 = 1; // first data column

    // title row, merged across the whole table
    final titleRange = sh.getRangeByIndex(1, 1, 1, n);
    titleRange.cellStyle = title;
    titleRange.merge();
    sh.getRangeByIndex(1, 1).setText(t.title);
    sh.setRowHeightInPixels(1, 32);

    // header row
    if (t.showSrNo) {
      sh.getRangeByIndex(2, 1).setText('Sr. No.');
      sh.setColumnWidthInPixels(1, 50);
      c0 = 2;
    }
    for (var c = 0; c < cols.length; c++) {
      sh.getRangeByIndex(2, c0 + c).setText(cols[c].name);
      sh.setColumnWidthInPixels(c0 + c, _colPx(cols[c], c == 0).round().toDouble());
    }
    sh.getRangeByIndex(2, 1, 2, n).cellStyle = head;
    sh.setRowHeightInPixels(2, 44);

    // data rows
    for (var i = 0; i < rows.length; i++) {
      final row = 3 + i;
      sh.getRangeByIndex(row, 1, row, n).cellStyle = cellC;
      var lines = 1;
      if (t.showSrNo) sh.getRangeByIndex(row, 1).setNumber((i + 1).toDouble());
      for (var c = 0; c < cols.length; c++) {
        final col = cols[c];
        final v = _fmtCell(col, t.cell(rows[i], col.id));
        final rg = sh.getRangeByIndex(row, c0 + c);
        if (v.isEmpty) continue;
        if (col.type == 'number' && double.tryParse(v) != null) {
          rg.setNumber(double.parse(v));
        } else {
          rg.setText(v);
        }
        if (col.type == 'text' && c != 0) {
          rg.cellStyle = cellL;
          final perLine = math.max(8, (_colPx(col, false) / 7).floor());
          lines = math.max(lines, (v.length / perLine).ceil());
        }
      }
      sh.setRowHeightInPixels(row, math.max(26, lines * 18 + 8).toDouble());
    }
    // (the Excel library mis-sizes the last row's pictures; there are none here,
    // but a spare row keeps the sheets identical in behaviour)
    sh.setRowHeightInPixels(3 + rows.length, 20);

    sh.pageSetup.orientation = xio.ExcelPageOrientation.landscape;
    sh.pageSetup.isFitToPage = true;
    sh.pageSetup.fitToPagesWide = 1;
    sh.pageSetup.fitToPagesTall = 0;
  }

  final data = wb.saveAsStream();
  wb.dispose();
  await out.writeAsBytes(data, flush: true);
  await ExportCache.mark(out.path, sig);
  return deliverExport(out, _fileTitle(sheets), o);
}

/// PDF in the same layout (landscape A4, header row repeats on every page).
Future<bool> exportTrackerPdf(List<TrackerSheet> sheets, ExportOptions o) async {
  final sig = await _sig(sheets);
  final out = await exportFile(_fileTitle(sheets), 'pdf', prefix: 'Tracker_');
  if (await ExportCache.isFresh(out.path, sig)) return deliverExport(out, _fileTitle(sheets), o);

  final doc = pw.Document(theme: await pdfTheme());
  for (final sh in sheets) {
    final t = sh.tracker;
    final cols = t.columns;
    final n = cols.length + (t.showSrNo ? 1 : 0);
    if (n == 0) continue;

    // column widths in points, scaled to the page
    final px = <double>[
      if (t.showSrNo) 42,
      for (var c = 0; c < cols.length; c++) _colPx(cols[c], c == 0),
    ];
    const pageW = 842.0 - 48; // A4 landscape minus margins
    final scale = pageW / px.fold<double>(0, (a, b) => a + b);
    final widths = {for (var i = 0; i < n; i++) i: pw.FixedColumnWidth(px[i] * scale)};
    final fs = n > 10 ? 7.0 : (n > 7 ? 8.0 : 9.0);

    pw.Widget cell(String text, {bool bold = false, bool left = false}) => pw.Padding(
          padding: const pw.EdgeInsets.all(3),
          child: pw.Text(
            text,
            textAlign: left ? pw.TextAlign.left : pw.TextAlign.center,
            style: pw.TextStyle(
                fontSize: fs, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
          ),
        );

    final header = pw.TableRow(
      repeat: true,
      decoration: const pw.BoxDecoration(color: PdfColors.blue50),
      children: [
        if (t.showSrNo) cell('Sr. No.', bold: true),
        for (final c in cols) cell(c.name, bold: true),
      ],
    );
    final body = <pw.TableRow>[];
    for (var i = 0; i < sh.rows.length; i++) {
      body.add(pw.TableRow(children: [
        if (t.showSrNo) cell('${i + 1}'),
        for (var c = 0; c < cols.length; c++)
          cell(_fmtCell(cols[c], t.cell(sh.rows[i], cols[c].id)),
              left: cols[c].type == 'text' && c != 0),
      ]));
    }

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8)),
      ),
      build: (_) => [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(vertical: 6),
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
          child: pw.Text(t.title,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        ),
        pw.Table(
          border: pw.TableBorder.all(width: 0.6),
          columnWidths: widths,
          children: [header, ...body],
        ),
      ],
    ));
  }
  if (sheets.every((s) => s.tracker.columns.isEmpty)) {
    doc.addPage(pw.Page(build: (_) => pw.Text('Nothing to export.')));
  }

  await out.writeAsBytes(await doc.save(), flush: true);
  await ExportCache.mark(out.path, sig);
  return deliverExport(out, _fileTitle(sheets), o);
}
