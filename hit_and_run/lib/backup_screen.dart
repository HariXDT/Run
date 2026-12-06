import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'backup.dart';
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

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _status = 'Packing your data...';
    });
    try {
      final zip = await createBackupZip();
      final size = await zip.length();
      if (!mounted) return;
      setState(() => _status = 'Backup ready (${_mb(size)})');
      await Share.shareXFiles([XFile(zip.path)], text: 'Hit and Run backup');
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
            '${pv.quickReports} quick reports (${pv.snags} snags) and ${pv.photos} photos.\n\n'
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
                      onPressed: _busy ? null : _export,
                      icon: const Icon(Icons.upload),
                      label: const Text('Export & share'),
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
                  const Text('Choose a backup file made by this app. You can merge it into this '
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
          const Text(
            'Tip: install the same Hit and Run app on the new phone first. Backups are kept in '
            'the HitAndRun/Exports folder.',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
