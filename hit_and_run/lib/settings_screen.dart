import 'dart:io';
import 'package:flutter/material.dart';
import 'backup_screen.dart';
import 'photo_tools.dart';
import 'quick_settings.dart';
import 'store.dart';
import 'widgets.dart';

/// Settings: Backup, Storage, Saving and Export defaults in one place.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _photoCount = 0;
  int _photoBytes = 0;
  int _exportCount = 0;
  int _exportBytes = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _stats();
  }

  Future<void> _stats() async {
    var pc = 0, pb = 0, ec = 0, eb = 0;
    try {
      final d = Directory('${Store.i.dir.path}/photos');
      if (await d.exists()) {
        await for (final e in d.list()) {
          if (e is File) {
            pc++;
            pb += await e.length();
          }
        }
      }
      final x = Store.i.exportsDir;
      if (await x.exists()) {
        await for (final e in x.list()) {
          if (e is File && _isExport(e)) {
            ec++;
            eb += await e.length();
          }
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _photoCount = pc;
        _photoBytes = pb;
        _exportCount = ec;
        _exportBytes = eb;
      });
    }
  }

  // Excel and PDF files made by exporting (backup zips are never counted or deleted here)
  bool _isExport(File f) {
    final n = f.path.toLowerCase();
    return n.endsWith('.xlsx') || n.endsWith('.pdf');
  }

  String _mb(int b) => b < 1048576
      ? '${(b / 1024).toStringAsFixed(0)} KB'
      : '${(b / 1048576).toStringAsFixed(1)} MB';

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _deleteExports() async {
    if (_exportCount == 0) {
      _toast('No exported files to delete');
      return;
    }
    final ok = await confirm(context, 'Delete $_exportCount exported files?',
        body: 'Only the Excel and PDF files made by exporting are removed '
            '(${_mb(_exportBytes)}). Your snags, photos and backups are not touched.');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final x = Store.i.exportsDir;
      if (await x.exists()) {
        await for (final e in x.list()) {
          if (e is File && _isExport(e)) await e.delete();
        }
      }
      await ExportCache.clear();
    } catch (e) {
      if (mounted) _toast('Could not delete: $e');
    }
    await _stats();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _enableFolder() async {
    setState(() => _busy = true);
    final ok = await Store.i.enablePublicStorage();
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(ok
        ? 'A copy is now kept in the HitAndRun folder'
        : 'Permission not given - the folder copy stays off');
  }

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Text(t.toUpperCase(),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
                color: Theme.of(context).colorScheme.primary)),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Store.i, QuickSettings.i]),
      builder: (context, _) {
        final s = QuickSettings.i;
        final q = PhotoQualityInfo.parse(s.exportQuality);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Settings'),
            bottom: _busy
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(3), child: LinearProgressIndicator())
                : null,
          ),
          body: ListView(
            children: [
              _header('Backup'),
              ListTile(
                leading: const Icon(Icons.import_export),
                title: const Text('Backup & transfer'),
                subtitle: const Text(
                    'Export all data, import on another phone, safety copies, save to Drive'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.push(
                      context, MaterialPageRoute(builder: (_) => const BackupScreen()));
                  _stats();
                },
              ),
              _header('Storage'),
              ListTile(
                leading: const Icon(Icons.phone_android),
                title: const Text('Your data'),
                subtitle: const Text(
                    'Kept in the app\'s own storage. App updates never remove it.'),
              ),
              ListTile(
                leading: Icon(Store.i.external ? Icons.folder_special : Icons.warning_amber,
                    color: Store.i.external ? null : Colors.orange),
                title: const Text('HitAndRun folder copy'),
                subtitle: Text(Store.i.external
                    ? 'On. A copy is kept in ${Store.publicPath}, so your data also survives uninstalling the app.'
                    : 'Off. Tap to allow "All files access" so your data survives uninstalling the app.'),
                trailing: Store.i.external ? const Icon(Icons.check_circle, color: Colors.green) : null,
                onTap: Store.i.external || _busy ? null : _enableFolder,
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Photos'),
                subtitle: Text('$_photoCount photos  •  ${_mb(_photoBytes)}'),
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Exported Excel / PDF files'),
                subtitle: Text('$_exportCount files  •  ${_mb(_exportBytes)}'),
                trailing: TextButton(
                  onPressed: _busy ? null : _deleteExports,
                  child: const Text('Delete'),
                ),
              ),
              _header('Saving'),
              SwitchListTile(
                secondary: const Icon(Icons.save_outlined),
                title: const Text('Auto-save while typing'),
                subtitle: Text(s.autoSave
                    ? 'On: changes are saved as you type.'
                    : 'Off: use the Save button. You are asked before leaving with unsaved changes.'),
                value: s.autoSave,
                onChanged: (v) {
                  s.autoSave = v;
                  s.save();
                },
              ),
              _header('Export'),
              ListTile(
                leading: const Icon(Icons.compress),
                title: const Text('Default photo quality'),
                subtitle: Text('${q.label}  -  ${q.hint}'),
                trailing: PopupMenuButton<PhotoQuality>(
                  initialValue: q,
                  onSelected: (v) {
                    s.exportQuality = v.name;
                    s.save();
                  },
                  itemBuilder: (_) => [
                    for (final v in PhotoQuality.values)
                      PopupMenuItem(value: v, child: Text(v.label)),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 24),
                child: Text(
                  'Exporting the same report again, without changes, reuses the file already made '
                  'instead of building it again.',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
