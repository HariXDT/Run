import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Small helper memory for Quick snag: the last tower / area used (pre-filled
/// in the next snag) and the list/box view choice. Kept in the private app folder.
class QuickSettings extends ChangeNotifier {
  QuickSettings._();
  static final QuickSettings i = QuickSettings._();

  String lastTower = '';
  String lastArea = '';
  bool gridView = false; // false = list, true = box (grid) preview
  String exportQuality = 'high'; // original | high | medium | low
  bool autoSave = false; // false = Save button (asks before leaving unsaved changes)

  Future<File> _file() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/quick_settings.json');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      lastTower = (m['lastTower'] ?? '') as String;
      lastArea = (m['lastArea'] ?? '') as String;
      gridView = m['gridView'] == true;
      autoSave = m['autoSave'] == true;
      exportQuality = (m['exportQuality'] ?? 'high') as String;
      // older versions stored a Telegram token here: rewrite the file without it
      if (m.containsKey('botToken') || m.containsKey('chatId')) await save();
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      final f = await _file();
      await f.writeAsString(
          jsonEncode({
            'lastTower': lastTower,
            'lastArea': lastArea,
            'gridView': gridView,
            'autoSave': autoSave,
            'exportQuality': exportQuality,
          }),
          flush: true);
    } catch (_) {}
    notifyListeners();
  }

  void remember(String tower, String area) {
    lastTower = tower.trim();
    lastArea = area.trim();
  }
}
