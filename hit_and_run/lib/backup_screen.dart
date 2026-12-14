import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:typed_data';
import 'backup.dart';
import 'quick_export.dart' show fmtDT;
import 'store.dart';

/// Export all app data to one file, and import it on another phone.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  String _status = '';
  int _photoCount = 0;
  int _photoBytes = 0;

  @override
  void initState() {
    super.initState();
    _stats();
  }

  Future<void> _stats() async {
    var n = 0, bytes = 0;
    try {
      final d = Directory('${Store.i.dir.path}/photos');
      if (await d.exists()) {
        await for (final e in d.list()) {
          if (e is File) {
            n++;
            bytes += await e.length();
          }
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _photoCount = n;
        _photoBytes = bytes;
      });
    }
  }

  String _mb(int b) => '${(b / 1048576).toStringAsFixed(1)} MB';

  Future<void> _message(String title, String body) => showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );

  Future<void> _export({bool drive = false}) async {
    setState(() {
      _busy = true;
      _status = 'Packing your data...';
    });
    try {
      final zip = await createBackupZip();
      final size = await zip.length();
      if (!mounted) return;
      setState(() => _status = 'Backup ready (${_mb(size)})');
      if (drive) {
        // the phone's own "save" screen: pick Google Drive or any folder
        if (size > 150 * 1048576) {
          if (mounted) {
            await _message('Large backup',
                'This backup is ${_mb(size)}. Use "Export & share" and choose Drive in the share list - it handles big files better.');
          }
        } else {
          final saved = await FilePicker.platform.saveFile(
            dialogTitle: 'Save backup to Google Drive or a folder',
            fileName: zip.uri.pathSegments.last,
            bytes: Uint8List.fromList(await zip.readAsBytes()),
          );
          if (mounted) setState(() => _status = saved == null ? 'Not saved' : 'Backup saved');
        }
      } else {
        await Share.shareXFiles([XFile(zip.path)], text: 'Run Snag backup');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _status = '');
        await _message('Export failed', '$e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final pick = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    final path = pick?.files.single.path;
    if (path == null) return;

    setState(() {
      _busy = true;
      _status = 'Checking the backup...';
    });
    try {
      final pv = await previewBackup(path);
      if (!mounted) return;
      setState(() => _busy = false);

      final choice = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Import this backup?'),
          content: Text(
            'The backup has ${pv.folders} folders, ${pv.reports} reports, ${pv.items} items, '
            '${pv.quickReports} quick reports (${pv.snags} snags), ${pv.fitout} fitout reports and ${pv.photos} photos.\n\n'
            'Merge: adds the backup to what is already on this phone. Nothing is removed.\n\n'
            'Replace: this phone will have exactly what is in the backup.\n\n'
            'A safety copy of the current data is saved in HitAndRun/Exports first.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            OutlinedButton(onPressed: () => Navigator.pop(context, 'merge'), child: const Text('Merge')),
            FilledButton(onPressed: () => Navigator.pop(context, 'replace'), child: const Text('Replace')),
          ],
        ),
      );
      if (choice == null) {
        setState(() => _status = '');
        return;
      }

      setState(() {
        _busy = true;
        _status = 'Importing... please wait';
      });
      final msg = await applyBackup(path, replace: choice == 'replace');
      if (!mounted) return;
      setState(() => _status = '');
      await _stats();
      await _message('Import complete', msg);
    } catch (e) {
      if (mounted) {
        setState(() => _status = '');
        await _message('Import failed', '$e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreCopy() async {
    final copies = await Store.i.safetyCopies();
    if (!mounted) return;
    if (copies.isEmpty) {
      await _message('No safety copies yet', 'Safety copies are made automatically every day you use the app.');
      return;
    }
    final pick = await showDialog<File>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Restore which copy?'),
        children: [
          for (final f in copies.take(15))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, f),
              child: Text(
                '${fmtDT(f.lastModifiedSync())}\n${f.uri.pathSegments.last}  (${(f.lengthSync() / 1024).toStringAsFixed(0)} KB)',
                style: const TextStyle(fontSize: 13),
              ),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Replace current data?'),
        content: const Text('Everything in the app will be replaced by this copy. '
            'Your current data is kept as another safety copy first.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restore')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await Store.i.replaceData(pick);
      if (mounted) await _message('Restored', 'Your data was restored from that copy.');
    } catch (e) {
      if (mounted) await _message('Restore failed', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recoverPhotos() async {
    setState(() => _busy = true);
    try {
      final n = await Store.i.recoverOrphanPhotos();
      if (!mounted) return;
      await _message(
          n == 0 ? 'Nothing to recover' : 'Photos recovered',
          n == 0
              ? 'Every photo in the HitAndRun/photos folder already belongs to a snag.'
              : '$n photos that were not in any report were put into a new Quick snag report called "Recovered photos". Open Quick snag to sort them.');
      await _stats();
    } catch (e) {
      if (mounted) await _message('Recovery failed', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & transfer')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_status.isNotEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_status)),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Export all data',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('Packs every folder, report, snag and photo into one file '
                      '($_photoCount photos, ${_mb(_photoBytes)}). Send it to your other phone '
                      'by WhatsApp, Drive or Bluetooth, then import it there.'),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _export(),
                      icon: const Icon(Icons.upload),
                      label: const Text('Export & share'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _export(drive: true),
                      icon: const Icon(Icons.add_to_drive),
                      label: const Text('Save to Drive / folder'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Import data',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text('Choose a backup file made by Run Snag. You can merge it into this '
                      "phone's data or replace everything."),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _import,
                      icon: const Icon(Icons.download),
                      label: const Text('Choose backup file'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Safety copies & recovery',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text('The app keeps automatic copies of your data in HitAndRun/AutoBackup. '
                      'If something looks wrong, go back to one of them, or pull every saved photo '
                      'back into a report.'),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _restoreCopy,
                      icon: const Icon(Icons.history),
                      label: const Text('Restore from a safety copy'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _recoverPhotos,
                      icon: const Icon(Icons.photo_library),
                      label: const Text('Recover photos not in any report'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Tip: install the same Run Snag app on the new phone first. Backups are kept in '
            'the HitAndRun/Exports folder.',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
