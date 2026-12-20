import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'quick_settings.dart';
import 'store.dart';

/// How much the photos are shrunk when they go into an Excel or PDF file.
enum PhotoQuality { original, high, medium, low }

extension PhotoQualityInfo on PhotoQuality {
  String get label => switch (this) {
        PhotoQuality.original => 'Original',
        PhotoQuality.high => 'High',
        PhotoQuality.medium => 'Medium',
        PhotoQuality.low => 'Small file',
      };

  String get hint => switch (this) {
        PhotoQuality.original => 'Full size, best quality. Biggest file.',
        PhotoQuality.high => 'Sharp on screen and print. About 2-3x smaller.',
        PhotoQuality.medium => 'Good for sharing on WhatsApp or email. About 5x smaller.',
        PhotoQuality.low => 'Smallest file, photos still readable. About 10x smaller.',
      };

  /// Longest side in pixels (0 = leave as it is).
  int get edge => switch (this) {
        PhotoQuality.original => 0,
        PhotoQuality.high => 1600,
        PhotoQuality.medium => 1200,
        PhotoQuality.low => 800,
      };

  int get jpeg => switch (this) {
        PhotoQuality.original => 95,
        PhotoQuality.high => 82,
        PhotoQuality.medium => 70,
        PhotoQuality.low => 58,
      };

  static PhotoQuality parse(String s) =>
      PhotoQuality.values.firstWhere((e) => e.name == s, orElse: () => PhotoQuality.high);
}

class ExportOptions {
  final PhotoQuality quality;
  final bool saveAs; // true = save to Google Drive / a folder instead of the share sheet
  const ExportOptions(this.quality, {this.saveAs = false});
}

/// Photo bytes for an export, as an upright JPEG whose longest side is at most
/// the chosen size. The size reported by the picture is always its real size, so
/// Excel and PDF can fit it into its cell exactly.
Future<Uint8List?> exportPhotoBytes(String? name, PhotoQuality q) async {
  if (name == null) return null;
  final f = File(Store.i.photoPath(name));
  if (!await f.exists()) return null;
  final src = await f.readAsBytes();
  try {
    // decode (turns the photo upright) and shrink it
    var codec = await ui.instantiateImageCodec(src);
    var img = (await codec.getNextFrame()).image;
    if (q.edge > 0 && math.max(img.width, img.height) > q.edge) {
      final wide = img.width >= img.height;
      img.dispose();
      codec = await ui.instantiateImageCodec(src,
          targetWidth: wide ? q.edge : null, targetHeight: wide ? null : q.edge);
      img = (await codec.getNextFrame()).image;
    }
    final w = img.width, h = img.height;
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (png != null) {
      final jpg = await FlutterImageCompress.compressWithList(
        png.buffer.asUint8List(),
        minWidth: w,
        minHeight: h,
        quality: q.jpeg,
        format: CompressFormat.jpeg,
      );
      if (jpg.isNotEmpty) return jpg;
    }
  } catch (_) {}
  return src; // if anything fails, use the photo as it is
}

/// Asks how to export: photo quality, then Share or Save to Drive / folder.
Future<ExportOptions?> askExportOptions(BuildContext context,
    {required String title, String? subtitle}) {
  var q = PhotoQualityInfo.parse(QuickSettings.i.exportQuality);
  return showDialog<ExportOptions>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle != null)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(subtitle)),
              const Text('Photo quality', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final v in PhotoQuality.values)
                    ChoiceChip(
                      label: Text(v.label),
                      selected: q == v,
                      onSelected: (_) => setS(() => q = v),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(q.hint, style: TextStyle(color: Theme.of(ctx).hintColor, fontSize: 13)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(ctx, ExportOptions(q, saveAs: true)),
            icon: const Icon(Icons.add_to_drive),
            label: const Text('Drive / folder'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, ExportOptions(q)),
            icon: const Icon(Icons.share),
            label: const Text('Share'),
          ),
        ],
      ),
    ),
  );
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');

/// Where an export file is kept. The same report always uses the same file name,
/// so exporting again replaces it instead of piling up copies.
Future<File> exportFile(String title, String ext, {String prefix = ''}) async {
  Directory dir;
  try {
    dir = Store.i.exportsDir;
    await dir.create(recursive: true);
  } catch (_) {
    dir = await getTemporaryDirectory();
  }
  return File('${dir.path}/$prefix${_safe(title)}.$ext');
}

/// Shares the file, or lets the person save it to Google Drive / any folder.
/// Returns false if they closed the save screen without saving.
Future<bool> deliverExport(File f, String title, ExportOptions o) async {
  if (o.saveAs) {
    final saved = await FilePicker.platform.saveFile(
      dialogTitle: 'Save to Google Drive or a folder',
      fileName: f.uri.pathSegments.last,
      bytes: await f.readAsBytes(),
    );
    return saved != null;
  }
  await Share.shareXFiles([XFile(f.path)], text: title);
  return true;
}

/// A short fingerprint of what an export would contain (data, photos, quality).
/// If it is the same as last time, the file already exported is reused.
Future<String> exportSignature(String json, Iterable<String?> photos, PhotoQuality q) async {
  var h = 0x811c9dc5;
  void add(String s) {
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
  }

  add('v3|${q.name}|'); // bump this number whenever the Excel/PDF layout changes
  add(json);
  for (final n in photos) {
    if (n == null) continue;
    final f = File(Store.i.photoPath(n));
    if (await f.exists()) {
      final st = await f.stat();
      add('$n:${st.size}:${st.modified.millisecondsSinceEpoch};');
    } else {
      add('$n:missing;');
    }
  }
  return h.toRadixString(16);
}

class ExportCache {
  static Future<File> _file() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/export_cache.json');
  }

  static Future<Map<String, dynamic>> _read() async {
    try {
      final f = await _file();
      if (await f.exists()) return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {}
    return {};
  }

  /// True when [path] still holds the export made for [signature].
  static Future<bool> isFresh(String path, String signature) async {
    if (!await File(path).exists()) return false;
    return (await _read())[path] == signature;
  }

  static Future<void> mark(String path, String signature) async {
    try {
      final m = await _read();
      m[path] = signature;
      await (await _file()).writeAsString(jsonEncode(m), flush: true);
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// A PDF font that has the "•" bullet, curly quotes, dashes and accented letters.
/// (The PDF's built-in font does not, and shows an empty box with a cross instead.)
Future<pw.ThemeData?> pdfTheme() async {
  try {
    final base = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    return pw.ThemeData.withFont(base: base, bold: bold);
  } catch (_) {
    return null; // fall back to the built-in font
  }
}
