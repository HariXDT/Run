import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, WidgetsBindingObserver, AppLifecycleState;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'models.dart';

class Store extends ChangeNotifier {
  static final Store i = Store._();
  Store._();

  /// Public folder that survives app updates / uninstall / reinstall.
  static const String publicPath = '/storage/emulated/0/HitAndRun';

  /// Your data always lives here, in the app's own storage. It is never lost by an
  /// app UPDATE, and it does not depend on any permission.
  late Directory dir;

  /// When "All files access" is on, a second copy is kept in /storage/emulated/0/HitAndRun
  /// so your data also survives UNINSTALLING the app.
  Directory? pub;
  bool external = false; // true = the HitAndRun folder copy is active
  List<Folder> folders = [];
  List<QuickReport> quickReports = [];
  List<QuickFolder> quickFolders = []; // folders that group quick reports
  List<NoteItem> notes = []; // the notepad
  List<Tracker> trackers = []; // flexible tables, e.g. fitout status per wing
  // one-tap category presets for Quick snag (editable, saved with the data)
  List<String> quickCategories = ['NTA', 'House Keeping', 'Lobby'];
  // one-tap tower presets, added and removed by you (empty until you add some)
  List<String> quickTowers = [];
  String company = '';
  int _n = 0;
  final ImagePicker _picker = ImagePicker();

  Directory get exportsDir => Directory('${(pub ?? dir).path}/Exports');

  /// Safety copies of data.json (daily copies and "just before something big").
  Directory get backupDir => Directory('${dir.path}/AutoBackup');

  /// True when the app has nothing of its own yet, but your data is waiting in the
  /// HitAndRun folder and the phone's "All files access" is off.
  bool blockedByPermission = false;

  /// A short message to show once at start-up (for example "restored your last copy").
  String? loadNote;

  Timer? _mirrorTimer;
  bool _mirroring = false;
  bool _mirrorAgain = false;
  bool _mirroredOnce = false;

  String _stamp() {
    final d = DateTime.now();
    String t(int n) => n.toString().padLeft(2, '0');
    return '${d.year}${t(d.month)}${t(d.day)}_${t(d.hour)}${t(d.minute)}${t(d.second)}';
  }

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(_Lifecycle(this));
    final appDir = await getApplicationDocumentsDirectory();
    final asked = File('${appDir.path}/asked_storage.flag');
    final firstTime = !await asked.exists();
    // the phone's permission page is opened only once, not on every start
    await _chooseDir(ask: firstTime);
    if (firstTime) {
      try {
        await asked.writeAsString('1');
      } catch (_) {}
    }
    if (!blockedByPermission) await _load();
  }

  /// Own storage first; HitAndRun folder copy when the permission is on.
  Future<void> _chooseDir({required bool ask}) async {
    final appDir = await getApplicationDocumentsDirectory();
    final usedPublicBefore = await File('${appDir.path}/uses_public.flag').exists();
    dir = appDir;
    external = false;
    pub = null;
    await Directory('${dir.path}/photos').create(recursive: true);
    if (Platform.isAndroid) {
      try {
        var st = await Permission.manageExternalStorage.status;
        if (!st.isGranted && ask) st = await Permission.manageExternalStorage.request();
        if (st.isGranted) {
          final p = Directory(publicPath);
          await p.create(recursive: true);
          await Directory('${p.path}/photos').create(recursive: true);
          await Directory('${p.path}/Exports').create(recursive: true);
          pub = p;
          external = true;
          await File('${appDir.path}/uses_public.flag').writeAsString('1');
          await _reconcileWithPublic();
        }
      } catch (_) {
        pub = null;
        external = false;
      }
    }
    final priv = File('${dir.path}/data.json');
    final privEmpty = !await priv.exists() || await _score(priv) <= 0;
    blockedByPermission = !external && usedPublicBefore && privEmpty;
    if (external) _scheduleMirror();
  }

  /// How much real content a data file has (-1 = unreadable).
  Future<int> _score(File f) async {
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      var n = 0;
      for (final fo in (j['folders'] as List? ?? [])) {
        for (final r in ((fo as Map)['reports'] as List? ?? [])) {
          n += ((r as Map)['items'] as List? ?? []).length + 1;
        }
      }
      for (final r in (j['reports'] as List? ?? [])) {
        n += ((r as Map)['items'] as List? ?? []).length + 1;
      }
      for (final q in (j['quick'] as List? ?? [])) {
        n += ((q as Map)['snags'] as List? ?? []).length + 1;
      }
      n += (j['notes'] as List? ?? []).length;
      for (final t in (j['trackers'] as List? ?? [])) {
        n += ((t as Map)['rows'] as List? ?? []).length + 1;
      }
      return n;
    } catch (_) {
      return -1;
    }
  }

  /// Copies photos that exist in [from] but not in [to].
  Future<void> _copyMissingPhotos(Directory from, Directory to) async {
    if (!await from.exists()) return;
    await to.create(recursive: true);
    await for (final e in from.list()) {
      if (e is! File) continue;
      final t = File('${to.path}/${e.uri.pathSegments.last}');
      if (!await t.exists()) await e.copy(t.path);
    }
  }

  /// After a re-install (or when the app's own storage is empty) the data is
  /// brought back from the HitAndRun folder. Nothing is ever overwritten blindly.
  Future<void> _reconcileWithPublic() async {
    final p = pub;
    if (p == null) return;
    final priv = File('${dir.path}/data.json');
    final pubData = File('${p.path}/data.json');
    final privScore = await priv.exists() ? await _score(priv) : -1;
    final pubScore = await pubData.exists() ? await _score(pubData) : -1;
    if (pubScore <= 0) return;
    if (privScore <= 0) {
      if (await priv.exists()) await _snapshot(priv, 'before_restore_from_folder_${_stamp()}');
      await pubData.copy(priv.path);
      await _copyMissingPhotos(Directory('${p.path}/photos'), Directory('${dir.path}/photos'));
      loadNote = 'Your data was restored from the HitAndRun folder.';
    } else if (pubScore > privScore) {
      // the folder holds more than the app does: keep it safe and tell the person
      await _snapshot(pubData, 'folder_copy_with_more_data_${_stamp()}');
      await _copyMissingPhotos(Directory('${p.path}/photos'), Directory('${dir.path}/photos'));
      loadNote = 'The HitAndRun folder holds older data with more entries. '
          'Backup & transfer > Restore from a safety copy can bring it back.';
    }
  }

  void _scheduleMirror() {
    if (pub == null) return;
    _mirrorTimer?.cancel();
    _mirrorTimer = Timer(const Duration(seconds: 2), _mirror);
  }

  void flushMirrorSoon() {
    if (pub == null) return;
    if (_mirrorTimer?.isActive ?? false) {
      _mirrorTimer!.cancel();
      _mirror();
    }
  }

  /// Keeps the HitAndRun folder copy up to date (data.json and photos).
  Future<void> _mirror() async {
    final p = pub;
    if (p == null) return;
    if (_mirroring) {
      _mirrorAgain = true;
      return;
    }
    _mirroring = true;
    try {
      final src = File('${dir.path}/data.json');
      if (await src.exists()) {
        final dst = File('${p.path}/data.json');
        if (!_mirroredOnce && await dst.exists()) {
          await _snapshot(dst, 'folder_copy_at_start_${_stamp()}');
        }
        _mirroredOnce = true;
        final tmp = File('${p.path}/data.json.tmp');
        await src.copy(tmp.path);
        await tmp.rename(dst.path);
      }
      final pp = Directory('${p.path}/photos');
      await pp.create(recursive: true);
      final have = <String, FileStat>{};
      await for (final e in pp.list()) {
        if (e is File) have[e.uri.pathSegments.last] = await e.stat();
      }
      await for (final e in Directory('${dir.path}/photos').list()) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        final st = await e.stat();
        final h = have[name];
        if (h == null || h.size != st.size || st.modified.isAfter(h.modified)) {
          await e.copy('${pp.path}/$name');
        }
      }
    } catch (_) {
      // the HitAndRun folder is only a second copy - never stop the app for it
    } finally {
      _mirroring = false;
      if (_mirrorAgain) {
        _mirrorAgain = false;
        _scheduleMirror();
      }
    }
  }

  /// Called when storage permission was not given earlier (home warning icon / gate).
  Future<bool> enablePublicStorage({bool ask = true}) async {
    await _chooseDir(ask: ask);
    if (blockedByPermission) return false;
    folders = [];
    quickReports = [];
    quickFolders = [];
    notes = [];
    trackers = [];
    company = '';
    await _load();
    notifyListeners();
    return external;
  }

  /// Re-reads data.json (used after importing a backup).
  Future<void> reload() async {
    folders = [];
    quickReports = [];
    quickFolders = [];
    notes = [];
    trackers = [];
    company = '';
    await _load();
    notifyListeners();
  }

  /// Replaces all app data with the given data.json file (current data is kept as a safety copy).
  Future<void> replaceData(File src) async {
    final cur = File('${dir.path}/data.json');
    await _snapshot(cur, 'before_restore_${_stamp()}');
    final tmp = File('${dir.path}/data.json.tmp');
    await src.copy(tmp.path);
    await tmp.rename('${dir.path}/data.json');
    await reload();
    _scheduleMirror();
  }

  Future<void> _snapshot(File src, String tag) async {
    try {
      if (!await src.exists()) return;
      await backupDir.create(recursive: true);
      await src.copy('${backupDir.path}/data_$tag.json');
    } catch (_) {}
  }

  /// Older quick snags kept NTA / House Keeping / Lobby in the Location field.
  /// Move those into Category so the location can be the exact spot.
  void migrateQuick() {
    for (final q in quickReports) {
      for (final sn in q.snags) {
        if (sn.categories.isEmpty && sn.location.trim().isNotEmpty) {
          final hit = quickCategories
              .where((c) => c.toLowerCase() == sn.location.trim().toLowerCase())
              .firstOrNull;
          if (hit != null) {
            sn.categories = [hit];
            sn.location = '';
          }
        }
      }
    }
  }

  Future<Map<String, dynamic>?> _readJson(File f) async {
    try {
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final f = File('${dir.path}/data.json');
    final bak = File('${dir.path}/data.json.bak');
    Map<String, dynamic>? j;

    if (await f.exists()) {
      j = await _readJson(f);
      if (j == null) {
        // damaged file: keep it, then fall back to the previous good copy
        await _snapshot(f, 'unreadable_${_stamp()}');
        j = await _readJson(bak);
        loadNote = j != null
            ? 'Your data file was damaged, so the last good copy was restored.'
            : 'Your data file could not be read. A copy is kept in HitAndRun/AutoBackup.';
      }
    } else if (await bak.exists()) {
      // data.json went missing: bring the last good copy back
      j = await _readJson(bak);
      if (j != null) loadNote = 'Your data file was missing, so the last good copy was restored.';
    }
    if (j == null) return;

    var bad = 0;
    List<T> parse<T>(dynamic raw, T Function(Map<String, dynamic>) make) {
      final out = <T>[];
      if (raw is List) {
        for (final e in raw) {
          try {
            out.add(make(Map<String, dynamic>.from(e as Map)));
          } catch (_) {
            bad++;
          }
        }
      }
      return out;
    }

    try {
      company = (j['company'] ?? '').toString();
      // (older versions called the same list "quickLocations")
      final cats = j['quickCategories'] ?? j['quickLocations'];
      if (cats is List) quickCategories = List<String>.from(cats);
      if (j['quickTowers'] is List) quickTowers = List<String>.from(j['quickTowers']);
    } catch (_) {}

    quickReports = parse<QuickReport>(j['quick'], QuickReport.fromJson);
    quickFolders = parse<QuickFolder>(j['quickFolders'], QuickFolder.fromJson);
    notes = parse<NoteItem>(j['notes'], NoteItem.fromJson);
    trackers = parse<Tracker>(j['trackers'], Tracker.fromJson);
    migrateQuick();
    if (j['folders'] != null) {
      folders = parse<Folder>(j['folders'], Folder.fromJson);
    } else if (j['reports'] != null) {
      // data from an older version: move the reports into a "General" folder
      final old = parse<Report>(j['reports'], Report.fromJson);
      if (old.isNotEmpty) {
        folders = [Folder(id: newId(), name: 'General', created: DateTime.now(), reports: old)];
      }
    }
    if (bad > 0) {
      await _snapshot(f, 'partly_unreadable_${_stamp()}');
      loadNote = '$bad entries could not be read. The original file is kept in HitAndRun/AutoBackup.';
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
    if (blockedByPermission) return; // never write while the real data is out of reach
    final text = jsonEncode({
      'company': company,
      'folders': folders.map((e) => e.toJson()).toList(),
      'quick': quickReports.map((e) => e.toJson()).toList(),
      'quickFolders': quickFolders.map((e) => e.toJson()).toList(),
      'notes': notes.map((e) => e.toJson()).toList(),
      'trackers': trackers.map((e) => e.toJson()).toList(),
      'quickCategories': quickCategories,
      'quickTowers': quickTowers,
    });
    final cur = File('${dir.path}/data.json');
    if (await cur.exists()) {
      final oldLen = await cur.length();
      // a sudden big shrink is suspicious: keep the old file first
      if (oldLen > 600 && text.length < oldLen * 0.5) {
        await _snapshot(cur, 'shrink_${_stamp()}');
      }
      // one safety copy per day
      final d = DateTime.now();
      final day = '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
      final daily = File('${backupDir.path}/data_daily_$day.json');
      if (!await daily.exists()) await _snapshot(cur, 'daily_$day');
      // the version before this save
      try {
        await cur.copy('${dir.path}/data.json.bak');
      } catch (_) {}
    }
    final tmp = File('${dir.path}/data.json.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename('${dir.path}/data.json');
    await _pruneBackups();
    _scheduleMirror();
    notifyListeners();
  }

  /// Keeps the 25 newest safety copies.
  Future<void> _pruneBackups() async {
    try {
      if (!await backupDir.exists()) return;
      final files = <File>[];
      await for (final e in backupDir.list()) {
        if (e is File) files.add(e);
      }
      if (files.length <= 25) return;
      files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      for (final f in files.sublist(25)) {
        await f.delete();
      }
    } catch (_) {}
  }

  /// Safety copies you can restore from (newest first).
  Future<List<File>> safetyCopies() async {
    final out = <File>[];
    final bak = File('${dir.path}/data.json.bak');
    if (await bak.exists()) out.add(bak);
    if (await backupDir.exists()) {
      await for (final e in backupDir.list()) {
        if (e is File && e.path.endsWith('.json')) out.add(e);
      }
    }
    out.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return out;
  }

  /// Finds photos in the photos folder that no snag uses and puts them into a
  /// new quick report, so a lost data file never means lost photos.
  Future<int> recoverOrphanPhotos() async {
    final used = <String>{};
    for (final fo in folders) {
      for (final r in fo.reports) {
        for (final it in r.items) {
          used.addAll(it.photos);
          if (it.desnagPhoto != null) used.add(it.desnagPhoto!);
        }
      }
    }
    for (final q in quickReports) {
      for (final sn in q.snags) {
        if (sn.photo != null) used.add(sn.photo!);
        if (sn.closePhoto != null) used.add(sn.closePhoto!);
      }
    }
    final photos = Directory('${dir.path}/photos');
    if (!await photos.exists()) return 0;
    final orphans = <File>[];
    await for (final e in photos.list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last.toLowerCase();
      final isPic = name.endsWith('.jpg') || name.endsWith('.jpeg') || name.endsWith('.png');
      if (isPic && !used.contains(e.uri.pathSegments.last)) orphans.add(e);
    }
    if (orphans.isEmpty) return 0;
    orphans.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    final now = DateTime.now();
    final rep = QuickReport(id: newId(), title: 'Recovered photos ${fmtDate(now)}', created: now);
    for (final o in orphans) {
      rep.snags.add(QuickSnag(
        id: newId(),
        date: o.lastModifiedSync(),
        description: 'Recovered photo',
        photo: o.uri.pathSegments.last,
      ));
    }
    quickReports.insert(0, rep);
    await save();
    return orphans.length;
  }

  String newId() => '${DateTime.now().microsecondsSinceEpoch}_${_n++}';

  String photoPath(String name) => '${dir.path}/photos/$name';

  void deletePhotoFile(String? name) {
    if (name == null) return;
    try {
      final f = File(photoPath(name));
      if (f.existsSync()) f.deleteSync();
      final p = pub;
      if (p != null) {
        final c = File('${p.path}/photos/$name');
        if (c.existsSync()) c.deleteSync();
      }
    } catch (_) {}
  }

  Future<String> importPhoto(String src) async {
    final name = '${newId()}.jpg';
    await File(src).copy(photoPath(name));
    _scheduleMirror();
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

/// Makes the HitAndRun folder copy catch up when the app goes to the background.
class _Lifecycle with WidgetsBindingObserver {
  final Store store;
  _Lifecycle(this.store);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) store.flushMirrorSoon();
  }
}
