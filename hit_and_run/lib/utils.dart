import 'package:flutter/material.dart';

final RegExp _chunk = RegExp(r'\d+|\D+');

/// "Natural" order: numbers inside the text are compared as numbers, so
/// 1, 2, 3, 11, 12 (not 1, 11, 12, 2, 3) and "Floor 2" comes before "Floor 10".
int naturalCompare(String a, String b) {
  final x = _chunk.allMatches(a.trim().toLowerCase()).map((m) => m.group(0)!).toList();
  final y = _chunk.allMatches(b.trim().toLowerCase()).map((m) => m.group(0)!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = x[i], q = y[i];
    final pn = int.tryParse(p), qn = int.tryParse(q);
    if (pn != null && qn != null) {
      if (pn != qn) return pn.compareTo(qn);
    } else {
      final c = p.compareTo(q);
      if (c != 0) return c;
    }
  }
  return x.length.compareTo(y.length);
}

/// Natural order, with empty values at the end.
int naturalCompareBlankLast(String a, String b) {
  final ae = a.trim().isEmpty, be = b.trim().isEmpty;
  if (ae != be) return ae ? 1 : -1;
  return naturalCompare(a, b);
}

/// A date filter: Any, Today, Yesterday, Last 7 days, Last 30 days, This month or a range.
class DateFilter {
  final String kind; // any | today | yesterday | 7d | 30d | month | custom
  final DateTimeRange? range;
  const DateFilter(this.kind, [this.range]);
  static const DateFilter any = DateFilter('any');

  bool get active => kind != 'any';

  String get label {
    switch (kind) {
      case 'today':
        return 'Today';
      case 'yesterday':
        return 'Yesterday';
      case '7d':
        return 'Last 7 days';
      case '30d':
        return 'Last 30 days';
      case 'month':
        return 'This month';
      case 'custom':
        if (range == null) return 'Pick dates';
        String f(DateTime d) =>
            '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
        return range!.start == range!.end ? f(range!.start) : '${f(range!.start)} to ${f(range!.end)}';
      default:
        return 'Any date';
    }
  }

  bool matches(DateTime d) {
    if (!active) return true;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime start, end; // start included, end excluded
    switch (kind) {
      case 'today':
        start = today;
        end = today.add(const Duration(days: 1));
      case 'yesterday':
        start = today.subtract(const Duration(days: 1));
        end = today;
      case '7d':
        start = today.subtract(const Duration(days: 6));
        end = today.add(const Duration(days: 1));
      case '30d':
        start = today.subtract(const Duration(days: 29));
        end = today.add(const Duration(days: 1));
      case 'month':
        start = DateTime(now.year, now.month, 1);
        end = DateTime(now.year, now.month + 1, 1);
      default:
        if (range == null) return true;
        start = DateTime(range!.start.year, range!.start.month, range!.start.day);
        end = DateTime(range!.end.year, range!.end.month, range!.end.day)
            .add(const Duration(days: 1));
    }
    return !d.isBefore(start) && d.isBefore(end);
  }
}

/// Bottom sheet to choose a date filter. Returns null if closed without choosing.
Future<DateFilter?> pickDateFilter(BuildContext context, DateFilter current) async {
  const presets = [
    ['any', 'Any date'],
    ['today', 'Today'],
    ['yesterday', 'Yesterday'],
    ['7d', 'Last 7 days'],
    ['30d', 'Last 30 days'],
    ['month', 'This month'],
    ['custom', 'Choose dates...'],
  ];
  final pick = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
              title: Text('Filter by date', style: TextStyle(fontWeight: FontWeight.bold))),
          for (final p in presets)
            ListTile(
              leading: Icon(p[0] == 'custom' ? Icons.date_range : Icons.event,
                  color: current.kind == p[0] ? Theme.of(ctx).colorScheme.primary : null),
              title: Text(p[1]),
              trailing: current.kind == p[0] ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, p[0]),
            ),
        ],
      ),
    ),
  );
  if (pick == null) return null;
  if (pick != 'custom') return DateFilter(pick);
  if (!context.mounted) return null;
  final r = await showDateRangePicker(
    context: context,
    firstDate: DateTime(2020),
    lastDate: DateTime.now().add(const Duration(days: 365)),
    initialDateRange: current.range,
  );
  return r == null ? null : DateFilter('custom', r);
}

/// A small chip row used above lists: shows the active filters and lets you open them.
Widget filterChip(BuildContext context,
    {required String label, required bool active, required VoidCallback onTap, VoidCallback? onClear}) {
  return Padding(
    padding: const EdgeInsets.only(right: 6),
    child: InputChip(
      label: Text(label),
      selected: active,
      showCheckmark: false,
      onPressed: onTap,
      onDeleted: active ? onClear : null,
      deleteIcon: const Icon(Icons.close, size: 16),
    ),
  );
}
