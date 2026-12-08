import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Small helper memory for Quick snag: the last tower / area used, and recent
/// towers for one-tap chips. Kept in the private app folder.
class QuickSettings extends ChangeNotifier {
  QuickSettings._();
  static final QuickSettings i = QuickSettings._();

  String lastTower = '';
  String lastArea = '';
  List<String> towers = [];
  bool gridView = false; // false = list, true = box (grid) preview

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
      towers = ((m['towers'] ?? []) as List).map((e) => e.toString()).toList();
      gridView = m['gridView'] == true;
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
            'towers': towers,
            'gridView': gridView,
          }),
          flush: true);
    } catch (_) {}
    notifyListeners();
  }

  void remember(String tower, String area) {
    lastTower = tower.trim();
    lastArea = area.trim();
    if (lastTower.isNotEmpty) {
      towers.remove(lastTower);
      towers.insert(0, lastTower);
      if (towers.length > 8) towers = towers.sublist(0, 8);
    }
  }
}
