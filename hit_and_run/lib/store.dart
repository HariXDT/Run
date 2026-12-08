import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'models.dart';

class Store extends ChangeNotifier {
  static final Store i = Store._();
  Store._();

  /// Public folder that survives app updates / uninstall / reinstall.
  static const String publicPath = '/storage/emulated/0/HitAndRun';

  late Directory dir;
  bool external = false; // true = data lives in /storage/emulated/0/HitAndRun
  List<Folder> folders = [];
  List<QuickReport> quickReports = [];
  // one-tap category presets for Quick snag (editable, saved with the data)
  List<String> quickCategories = ['NTA', 'House Keeping', 'Lobby'];
  // one-tap tower presets, added and removed by you (empty until you add some)
  List<String> quickTowers = [];
  String company = '';
  int _n = 0;
  final ImagePicker _picker = ImagePicker();

  Directory get exportsDir => Directory('${dir.path}/Exports');

  Future<void> init() async {
    await _chooseDir(ask: true);
    await _load();
  }

  /// Picks the storage folder. With "All files access" granted the data goes to
  /// /storage/emulated/0/HitAndRun (kept even if the app is removed); otherwise
  /// it falls back to the private app folder.
  Future<void> _chooseDir({required bool ask}) async {
    final appDir = await getApplicationDocumentsDirectory();
    external = false;
    dir = appDir;
    if (Platform.isAndroid) {
      try {
        var st = await Permission.manageExternalStorage.status;
        if (!st.isGranted && ask) st = await Permission.manageExternalStorage.request();
        if (st.isGranted) {
          final pub = Directory(publicPath);
          await pub.create(recursive: true);
          await Directory('${pub.path}/photos').create(recursive: true);
          await Directory('${pub.path}/Exports').create(recursive: true);
          external = true;
          dir = pub;
          await _migrate(appDir, pub);
        }
      } catch (_) {
        external = false;
        dir = appDir;
      }
    }
    await Directory('${dir.path}/photos').create(recursive: true);
  }

  /// Copies data from the old private folder into the public folder (once).
  Future<void> _migrate(Directory from, Directory to) async {
    final oldData = File('${from.path}/data.json');
    final newData = File('${to.path}/data.json');
    if (!await oldData.exists() || await newData.exists()) return;
    await oldData.copy(newData.path);
    final oldPhotos = Directory('${from.path}/photos');
    if (await oldPhotos.exists()) {
      await for (final e in oldPhotos.list()) {
        if (e is File) {
          final name = e.uri.pathSegments.last;
          final t = File('${to.path}/photos/$name');
          if (!await t.exists()) await e.copy(t.path);
        }
      }
    }
  }

  /// Called from the home screen when storage permission was not given earlier.
  Future<bool> enablePublicStorage() async {
    await _chooseDir(ask: true);
    folders = [];
    quickReports = [];
    company = '';
    await _load();
    notifyListeners();
    return external;
  }

  /// Re-reads data.json (used after importing a backup).
  Future<void> reload() async {
    folders = [];
    quickReports = [];
    company = '';
    await _load();
    notifyListeners();
  }

  /// Replaces all app data with the given data.json file.
  Future<void> replaceData(File src) async {
    final tmp = File('${dir.path}/data.json.tmp');
    await src.copy(tmp.path);
    await tmp.rename('${dir.path}/data.json');
    await reload();
  }

  /// Older quick snags kept NTA / House Keeping / Lobby in the Location field.
  /// Move those into Category so the location can be the exact spot.
  void migrateQuick() {
    for (final q in quickReports) {
      for (final sn in q.snags) {
        if (sn.category.isEmpty && sn.location.trim().isNotEmpty) {
          final hit = quickCategories
              .where((c) => c.toLowerCase() == sn.location.trim().toLowerCase())
              .firstOrNull;
          if (hit != null) {
            sn.category = hit;
            sn.location = '';
          }
        }
      }
    }
  }

  Future<void> _load() async {
    final f = File('${dir.path}/data.json');
    if (await f.exists()) {
      try {
        final j = jsonDecode(await f.readAsString());
        company = j['company'] ?? '';
        // (older versions called the same list "quickLocations")
        final cats = j['quickCategories'] ?? j['quickLocations'];
        if (cats is List) quickCategories = List<String>.from(cats);
        if (j['quickTowers'] is List) quickTowers = List<String>.from(j['quickTowers']);
        quickReports = (j['quick'] as List? ?? [])
            .map((e) => QuickReport.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        migrateQuick();
        if (j['folders'] != null) {
          folders = (j['folders'] as List)
              .map((e) => Folder.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        } else if (j['reports'] != null) {
          // data from an older version: move the reports into a "General" folder
          final old = (j['reports'] as List)
              .map((e) => Report.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          if (old.isNotEmpty) {
            folders = [
              Folder(id: newId(), name: 'General', created: DateTime.now(), reports: old)
            ];
          }
        }
      } catch (_) {}
    }
  }

  Future<void> _saveChain = Future.value();

  /// Saves are queued one after another, so quick successive auto-saves never
  /// collide while writing the file.
  Future<void> save() {
    _saveChain = _saveChain.then((_) => _doSave()).catchError((_) {});
    return _saveChain;
  }

  Future<void> _doSave() async {
    // write to a temp file first so a crash never leaves a half-written data.json
    final tmp = File('${dir.path}/data.json.tmp');
    await tmp.writeAsString(jsonEncode({
      'company': company,
      'folders': folders.map((e) => e.toJson()).toList(),
      'quick': quickReports.map((e) => e.toJson()).toList(),
      'quickCategories': quickCategories,
      'quickTowers': quickTowers,
    }), flush: true);
    await tmp.rename('${dir.path}/data.json');
    notifyListeners();
  }

  String newId() => '${DateTime.now().microsecondsSinceEpoch}_${_n++}';

  String photoPath(String name) => '${dir.path}/photos/$name';

  void deletePhotoFile(String? name) {
    if (name == null) return;
    try {
      final f = File(photoPath(name));
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  Future<String> importPhoto(String src) async {
    final name = '${newId()}.jpg';
    await File(src).copy(photoPath(name));
    return name;
  }

  /// Returns the stored photo file names.
  Future<List<String>> pickPhotos({required bool camera, bool multi = false}) async {
    if (camera) {
      final x = await _picker.pickImage(
          source: ImageSource.camera, maxWidth: 1600, imageQuality: 85);
      if (x == null) return [];
      return [await importPhoto(x.path)];
    }
    if (multi) {
      final xs = await _picker.pickMultiImage(maxWidth: 1600, imageQuality: 85);
      return [for (final x in xs) await importPhoto(x.path)];
    }
    final x = await _picker.pickImage(
        source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
    if (x == null) return [];
    return [await importPhoto(x.path)];
  }
}
