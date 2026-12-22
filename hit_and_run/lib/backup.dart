import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart' show ArchiveFile, ZipDecoder;
import 'package:archive/archive_io.dart' show ZipFileEncoder, InputFileStream, extractFileToDisk;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';
import 'store.dart';

class BackupError implements Exception {
  final String message;
  BackupError(this.message);
  @override
  String toString() => message;
}

String _ts() {
  final d = DateTime.now();
  String t(int n) => n.toString().padLeft(2, '0');
  return '${d.year}${t(d.month)}${t(d.day)}_${t(d.hour)}${t(d.minute)}';
}

/// Zips data.json + every photo into one file inside HitAndRun/Exports.
Future<File> createBackupZip({String prefix = 'HitAndRun_Backup'}) async {
  await Store.i.save(); // make sure data.json is up to date
  final out = Store.i.exportsDir;
  await out.create(recursive: true);
  final zip = File('${out.path}/${prefix}_${_ts()}.zip');
  if (await zip.exists()) await zip.delete();

  var version = '';
  try {
    version = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
  final info = utf8.encode(jsonEncode({
    'app': 'HitAndRun',
    'format': 1,
    'appVersion': version,
    'created': DateTime.now().toIso8601String(),
  }));

  final enc = ZipFileEncoder();
  enc.create(zip.path);
  enc.addArchiveFile(ArchiveFile('backup_info.json', info.length, info));
  await enc.addFile(File('${Store.i.dir.path}/data.json'), 'data.json');
  final photos = Directory('${Store.i.dir.path}/photos');
  if (await photos.exists()) {
    await for (final e in photos.list()) {
      if (e is File) {
        await enc.addFile(e, 'photos/${e.uri.pathSegments.last}');
      }
    }
  }
  enc.close();
  return zip;
}

class _Parsed {
  final List<Folder> folders;
  final List<QuickReport> quick;
  final String company;
  _Parsed(this.folders, this.quick, this.company);

  factory _Parsed.from(Map<String, dynamic> j) => _Parsed(
        (j['folders'] as List? ?? [])
            .map((e) => Folder.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        (j['quick'] as List? ?? [])
            .map((e) => QuickReport.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        (j['company'] ?? '') as String,
      );

  int get reports => folders.fold(0, (a, f) => a + f.reports.length);
  int get items =>
      folders.fold(0, (a, f) => a + f.reports.fold(0, (b, r) => b + r.items.length));
  int get snags => quick.fold(0, (a, q) => a + q.snags.length);
}

class BackupPreview {
  final int folders, reports, items, quickReports, snags, photos;
  BackupPreview(this.folders, this.reports, this.items, this.quickReports, this.snags, this.photos);
}

/// Reads a backup zip (without changing anything) and says what is inside.
Future<BackupPreview> previewBackup(String path) async {
  final input = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeBuffer(input);
    for (final f in arc.files) {
      final n = f.name.replaceAll('\\', '/');
      if (n.startsWith('/') || n.split('/').contains('..')) {
        throw BackupError('This file looks unsafe, so it was not opened.');
      }
    }
    final f = arc.findFile('data.json');
    if (f == null) {
      throw BackupError('This is not a Run Snag backup (data.json is missing).');
    }
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(f.content as List<int>)) as Map<String, dynamic>;
    } catch (_) {
      throw BackupError('The data in this backup is damaged.');
    }
    final p = _Parsed.from(j);
    final photos = arc.files.where((e) => e.isFile && e.name.startsWith('photos/')).length;
    return BackupPreview(p.folders.length, p.reports, p.items, p.quick.length, p.snags, photos);
  } on BackupError {
    rethrow;
  } catch (_) {
    throw BackupError('This is not a valid backup file.');
  } finally {
    input.close();
  }
}

/// Brings the backup into this phone.
/// replace = true: everything here is replaced by the backup.
/// replace = false: the backup is merged in; nothing here is removed.
/// Your current data is saved to HitAndRun/Exports first as a safety copy.
Future<String> applyBackup(String path, {required bool replace}) async {
  if (Store.i.folders.isNotEmpty || Store.i.quickReports.isNotEmpty) {
    await createBackupZip(prefix: 'HitAndRun_BeforeImport');
  }

  final tmp = await getTemporaryDirectory();
  final work = Directory('${tmp.path}/hr_import');
  if (await work.exists()) await work.delete(recursive: true);
  await work.create(recursive: true);

  try {
    await extractFileToDisk(path, work.path);

    final dataFile = File('${work.path}/data.json');
    if (!await dataFile.exists()) {
      throw BackupError('This is not a Run Snag backup (data.json is missing).');
    }

    // photos
    var photosCopied = 0;
    final srcPhotos = Directory('${work.path}/photos');
    if (await srcPhotos.exists()) {
      await Directory('${Store.i.dir.path}/photos').create(recursive: true);
      await for (final e in srcPhotos.list()) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        final dest = File(Store.i.photoPath(name));
        if (!replace && await dest.exists()) continue;
        await e.copy(dest.path);
        photosCopied++;
      }
    }

    // data
    final raw = jsonDecode(await dataFile.readAsString()) as Map<String, dynamic>;
    final p = _Parsed.from(raw);
    if (replace) {
      await Store.i.replaceData(dataFile);
      return 'Done. Everything was replaced with the backup: ${p.folders.length} folders, '
          '${p.reports} reports, ${p.items} items, ${p.quick.length} quick reports '
          '(${p.snags} snags) and $photosCopied photos.';
    }

    var addedReports = 0, addedItems = 0, addedQuick = 0, addedSnags = 0;
    for (final nf in p.folders) {
      final ef = Store.i.folders.where((f) => f.id == nf.id).firstOrNull;
      if (ef == null) {
        Store.i.folders.add(nf);
        addedReports += nf.reports.length;
        for (final r in nf.reports) {
          addedItems += r.items.length;
        }
        continue;
      }
      for (final nr in nf.reports) {
        final er = ef.reports.where((r) => r.id == nr.id).firstOrNull;
        if (er == null) {
          ef.reports.add(nr);
          addedReports++;
          addedItems += nr.items.length;
        } else {
          for (final area in nr.folders) {
            if (!er.folders.contains(area)) er.folders.add(area);
          }
          for (final ni in nr.items) {
            if (!er.items.any((i) => i.id == ni.id)) {
              er.items.add(ni);
              addedItems++;
            }
          }
        }
      }
    }
    for (final tj in (raw['trackers'] as List? ?? [])) {
      try {
        final nt = Tracker.fromJson(Map<String, dynamic>.from(tj));
        final et = Store.i.trackers.where((e) => e.id == nt.id).firstOrNull;
        if (et == null) {
          Store.i.trackers.add(nt);
        } else {
          for (final c in nt.columns) {
            if (et.col(c.id) == null) et.columns.add(c);
          }
          for (final r in nt.rows) {
            if (!et.rows.any((e) => e.id == r.id)) et.rows.add(r);
          }
        }
      } catch (_) {}
    }
    for (final nj in (raw['notes'] as List? ?? [])) {
      try {
        final nn = NoteItem.fromJson(Map<String, dynamic>.from(nj));
        if (!Store.i.notes.any((e) => e.id == nn.id)) Store.i.notes.add(nn);
      } catch (_) {}
    }
    for (final f in (raw['quickFolders'] as List? ?? [])) {
      try {
        final nf = QuickFolder.fromJson(Map<String, dynamic>.from(f));
        if (!Store.i.quickFolders.any((e) => e.id == nf.id)) Store.i.quickFolders.add(nf);
      } catch (_) {}
    }
    for (final nq in p.quick) {
      final eq = Store.i.quickReports.where((q) => q.id == nq.id).firstOrNull;
      if (eq == null) {
        Store.i.quickReports.add(nq);
        addedQuick++;
        addedSnags += nq.snags.length;
      } else {
        for (final ns in nq.snags) {
          if (!eq.snags.any((s) => s.id == ns.id)) {
            eq.snags.add(ns);
            addedSnags++;
          }
        }
      }
    }
    for (final l in ((raw['quickCategories'] ?? raw['quickLocations']) as List? ?? [])) {
      if (!Store.i.quickCategories.contains(l)) Store.i.quickCategories.add(l.toString());
    }
    for (final t in (raw['quickTowers'] as List? ?? [])) {
      if (!Store.i.quickTowers.contains(t)) Store.i.quickTowers.add(t.toString());
    }
    Store.i.migrateQuick();
    if (Store.i.company.isEmpty) Store.i.company = p.company;
    await Store.i.save();
    return 'Done. Merged in $addedReports reports, $addedItems items, $addedQuick quick reports '
        '($addedSnags snags) and $photosCopied photos. Nothing on this phone was removed.';
  } finally {
    try {
      if (await work.exists()) await work.delete(recursive: true);
    } catch (_) {}
  }
}
