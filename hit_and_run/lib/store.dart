import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';

class Store extends ChangeNotifier {
  static final Store i = Store._();
  Store._();

  late Directory dir;
  List<Folder> folders = [];
  String company = '';
  int _n = 0;
  final ImagePicker _picker = ImagePicker();

  Future<void> init() async {
    dir = await getApplicationDocumentsDirectory();
    await Directory('${dir.path}/photos').create(recursive: true);
    final f = File('${dir.path}/data.json');
    if (await f.exists()) {
      try {
        final j = jsonDecode(await f.readAsString());
        company = j['company'] ?? '';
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

  Future<void> save() async {
    final f = File('${dir.path}/data.json');
    await f.writeAsString(jsonEncode({
      'company': company,
      'folders': folders.map((e) => e.toJson()).toList(),
    }));
    notifyListeners();
  }

  String newId() => '${DateTime.now().microsecondsSinceEpoch}_${_n++}';

  String photoPath(String name) => '${dir.path}/photos/$name';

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
