import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Settings for the technician "Quick snag" feature.
/// Kept in the PRIVATE app folder (not the public HitAndRun folder) because it
/// holds the Telegram bot token.
class QuickSettings extends ChangeNotifier {
  QuickSettings._();
  static final QuickSettings i = QuickSettings._();

  String botToken = '';
  String chatId = '';
  String techName = '';
  String mode = 'whatsapp'; // whatsapp | telegram | both
  String lastTower = '';
  String lastArea = '';
  List<String> towers = [];

  bool get telegramReady => botToken.isNotEmpty && chatId.isNotEmpty;

  Future<File> _file() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/quick_settings.json');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      botToken = (m['botToken'] ?? '') as String;
      chatId = (m['chatId'] ?? '') as String;
      techName = (m['techName'] ?? '') as String;
      mode = (m['mode'] ?? 'whatsapp') as String;
      lastTower = (m['lastTower'] ?? '') as String;
      lastArea = (m['lastArea'] ?? '') as String;
      towers = ((m['towers'] ?? []) as List).map((e) => e.toString()).toList();
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      final f = await _file();
      await f.writeAsString(
          jsonEncode({
            'botToken': botToken,
            'chatId': chatId,
            'techName': techName,
            'mode': mode,
            'lastTower': lastTower,
            'lastArea': lastArea,
            'towers': towers,
          }),
          flush: true);
    } catch (_) {}
    notifyListeners();
  }

  void rememberTower(String t) {
    t = t.trim();
    if (t.isEmpty) return;
    towers.remove(t);
    towers.insert(0, t);
    if (towers.length > 8) towers = towers.sublist(0, 8);
  }
}
