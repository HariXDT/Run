import 'package:flutter/material.dart';
import 'store.dart';

/// Result of asking for the (optional) closing photo.
class ClosingChoice {
  final bool ok; // false = the person cancelled, do not close
  final String? photo; // photo file name, or null when skipped
  const ClosingChoice(this.ok, this.photo);
}

/// When a snag is closed: offers a closing photo, which can be skipped.
Future<ClosingChoice> askClosingPhoto(BuildContext context) async {
  final act = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            title: Text('Close this snag', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Add a closing photo? You can skip it.'),
          ),
          ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Take a closing photo'),
              onTap: () => Navigator.pop(ctx, 'camera')),
          ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, 'gallery')),
          ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: const Text('Close without a photo'),
              onTap: () => Navigator.pop(ctx, 'skip')),
          ListTile(
              leading: const Icon(Icons.close),
              title: const Text('Cancel'),
              onTap: () => Navigator.pop(ctx, null)),
        ],
      ),
    ),
  );
  if (act == null) return const ClosingChoice(false, null);
  if (act == 'skip') return const ClosingChoice(true, null);
  final names = await Store.i.pickPhotos(camera: act == 'camera');
  if (names.isEmpty) return const ClosingChoice(false, null); // photo screen was cancelled
  return ClosingChoice(true, names.first);
}
