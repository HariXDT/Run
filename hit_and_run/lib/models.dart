import 'utils.dart';
const String kUngrouped = 'Ungrouped Items';

class Item {
  String id;
  DateTime date;
  String trade; // 'MEP' or 'Civil'
  String description;
  String priority; // '', 'High', 'Medium', 'Low'
  List<String> photos;
  String? desnagPhoto;
  DateTime? desnagDate;
  String remark;
  String location;
  String folder; // '' = ungrouped

  Item({
    required this.id,
    required this.date,
    this.trade = 'Civil',
    this.description = '',
    this.priority = '',
    List<String>? photos,
    this.desnagPhoto,
    this.desnagDate,
    this.remark = '',
    this.location = '',
    this.folder = '',
  }) : photos = photos ?? [];

  bool get closed => desnagPhoto != null || desnagDate != null;

  Item copy() => Item.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'trade': trade,
        'description': description,
        'priority': priority,
        'photos': photos,
        'desnagPhoto': desnagPhoto,
        'desnagDate': desnagDate?.toIso8601String(),
        'remark': remark,
        'location': location,
        'folder': folder,
      };

  factory Item.fromJson(Map<String, dynamic> j) => Item(
        id: j['id'],
        date: DateTime.parse(j['date']),
        trade: j['trade'] ?? 'Civil',
        description: j['description'] ?? '',
        priority: j['priority'] ?? '',
        photos: List<String>.from(j['photos'] ?? []),
        desnagPhoto: j['desnagPhoto'],
        desnagDate:
            j['desnagDate'] == null ? null : DateTime.parse(j['desnagDate']),
        remark: j['remark'] ?? '',
        location: j['location'] ?? '',
        folder: j['folder'] ?? '',
      );
}

class Report {
  String id;
  String title;
  DateTime created;
  List<Item> items;
  List<String> folders;

  Report({
    required this.id,
    required this.title,
    required this.created,
    List<Item>? items,
    List<String>? folders,
  })  : items = items ?? [],
        folders = folders ?? [];

  /// Items grouped by folder (in folder order), ungrouped last.
  List<MapEntry<String, List<Item>>> groups({bool includeEmpty = false}) {
    final out = <MapEntry<String, List<Item>>>[];
    for (final f in folders) {
      final l = items.where((e) => e.folder == f).toList();
      if (l.isNotEmpty || includeEmpty) out.add(MapEntry(f, l));
    }
    final u = items
        .where((e) => e.folder.isEmpty || !folders.contains(e.folder))
        .toList();
    if (u.isNotEmpty) out.add(MapEntry(kUngrouped, u));
    return out;
  }

  /// All items in display / export order (folder by folder).
  List<Item> get ordered => [for (final g in groups()) ...g.value];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created.toIso8601String(),
        'items': items.map((e) => e.toJson()).toList(),
        'folders': folders,
      };

  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: j['id'],
        title: j['title'],
        created: DateTime.parse(j['created']),
        items: (j['items'] as List)
            .map((e) => Item.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        folders: List<String>.from(j['folders'] ?? []),
      );
}

String fmtDate(DateTime? d) => d == null
    ? ''
    : '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

/// Top-level folder that holds reports (project / site / building ...).
class Folder {
  String id;
  String name;
  DateTime created;
  List<Report> reports;

  Folder({
    required this.id,
    required this.name,
    required this.created,
    List<Report>? reports,
  }) : reports = reports ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'created': created.toIso8601String(),
        'reports': reports.map((e) => e.toJson()).toList(),
      };

  factory Folder.fromJson(Map<String, dynamic> j) => Folder(
        id: j['id'],
        name: j['name'],
        created: DateTime.parse(j['created']),
        reports: (j['reports'] as List? ?? [])
            .map((e) => Report.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// One snag captured in Quick snag (technician mode).
/// One daily remark on a quick snag, stamped with the moment it was added.
class SnagRemark {
  DateTime date;
  String text;
  SnagRemark({required this.date, required this.text});

  Map<String, dynamic> toJson() => {'date': date.toIso8601String(), 'text': text};

  factory SnagRemark.fromJson(Map<String, dynamic> j) =>
      SnagRemark(date: DateTime.parse(j['date']), text: (j['text'] ?? '').toString());
}

class QuickSnag {
  String id;
  DateTime date;
  List<String> categories; // e.g. NTA, Lobby (a snag can have several)
  String tower; // building, e.g. A or Tower A
  String area; // floor / area inside the tower
  String location; // the exact spot, e.g. Flat 704 bathroom
  String description;
  String? photo; // file name inside the photos folder
  bool closed; // false = Open, true = Closed
  String? closePhoto; // optional photo taken when the snag was closed
  DateTime? closedDate;
  List<SnagRemark> remarks; // daily remarks, oldest first

  QuickSnag({
    required this.id,
    required this.date,
    List<String>? categories,
    this.tower = '',
    this.area = '',
    this.location = '',
    this.description = '',
    this.photo,
    this.closed = false,
    this.closePhoto,
    this.closedDate,
    List<SnagRemark>? remarks,
  })  : categories = categories ?? [],
        remarks = remarks ?? [];

  /// "NTA, Lobby" - the categories as one line of text.
  String get category => categories.join(', ');

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'categories': categories,
        'tower': tower,
        'area': area,
        'location': location,
        'description': description,
        'photo': photo,
        'closed': closed,
        'closePhoto': closePhoto,
        'closedDate': closedDate?.toIso8601String(),
        'remarks': remarks.map((e) => e.toJson()).toList(),
      };

  factory QuickSnag.fromJson(Map<String, dynamic> j) {
    // older versions kept a single "category" text
    final cats = j['categories'] is List
        ? List<String>.from(j['categories'])
        : ((j['category'] ?? '').toString().trim().isEmpty
            ? <String>[]
            : [(j['category']).toString().trim()]);
    return QuickSnag(
      id: j['id'],
      date: DateTime.parse(j['date']),
      categories: cats,
      tower: j['tower'] ?? '',
      area: j['area'] ?? '',
      location: j['location'] ?? '',
      description: j['description'] ?? '',
      photo: j['photo'],
      closed: j['closed'] == true,
      closePhoto: j['closePhoto'],
      closedDate: j['closedDate'] == null ? null : DateTime.parse(j['closedDate']),
      remarks: (j['remarks'] as List? ?? [])
          .map((e) => SnagRemark.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

/// A folder that groups quick reports (one level).
class QuickFolder {
  String id;
  String name;
  DateTime created;
  QuickFolder({required this.id, required this.name, required this.created});

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'created': created.toIso8601String()};

  factory QuickFolder.fromJson(Map<String, dynamic> j) => QuickFolder(
        id: j['id'],
        name: (j['name'] ?? '').toString(),
        created: DateTime.parse(j['created']),
      );
}

/// A named list of quick snags (e.g. "Tower B walk 06-12-2026").
class QuickReport {
  String id;
  String title;
  DateTime created;
  String folderId; // '' = not in a folder
  List<QuickSnag> snags;

  QuickReport({
    required this.id,
    required this.title,
    required this.created,
    this.folderId = '',
    List<QuickSnag>? snags,
  }) : snags = snags ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created.toIso8601String(),
        'folderId': folderId,
        'snags': snags.map((e) => e.toJson()).toList(),
      };

  factory QuickReport.fromJson(Map<String, dynamic> j) => QuickReport(
        id: j['id'],
        title: j['title'],
        created: DateTime.parse(j['created']),
        folderId: (j['folderId'] ?? '').toString(),
        snags: (j['snags'] as List? ?? [])
            .map((e) => QuickSnag.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// "A" -> "Tower A". Already-complete names ("Tower B", "Block C") stay as typed.
String towerLabel(String t) {
  t = t.trim();
  if (t.isEmpty) return '';
  final l = t.toLowerCase();
  if (l.contains('tower') || l.contains('block') || l.contains('wing')) return t;
  return 'Tower $t';
}

/// "Tower A  •  7th Floor" - the building and floor, shown above the exact location.
String whereLine(QuickSnag s, {String sep = '  •  '}) =>
    [towerLabel(s.tower), s.area.trim()].where((e) => e.isNotEmpty).join(sep);

/// A note in the notepad. It can also be ticked off like a to-do item.
class NoteItem {
  String id;
  String text;
  bool done;
  DateTime created;
  DateTime updated;
  NoteItem({
    required this.id,
    required this.text,
    required this.created,
    required this.updated,
    this.done = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'done': done,
        'created': created.toIso8601String(),
        'updated': updated.toIso8601String(),
      };

  factory NoteItem.fromJson(Map<String, dynamic> j) => NoteItem(
        id: j['id'],
        text: (j['text'] ?? '').toString(),
        done: j['done'] == true,
        created: DateTime.parse(j['created']),
        updated: DateTime.parse(j['updated']),
      );
}

/// One column of a tracker. type: mark | date | text | number.
/// A "mark" cell starts blank and you decide what to mark it with
/// (Yes, Done, In progress, ...). The marks you have used are kept as quick choices.
class TrackerColumn {
  String id;
  String name;
  String type;
  List<String> choices;
  TrackerColumn({required this.id, required this.name, this.type = 'mark', List<String>? choices})
      : choices = choices ?? [];

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'type': type, 'choices': choices};

  factory TrackerColumn.fromJson(Map<String, dynamic> j) => TrackerColumn(
        id: j['id'],
        name: (j['name'] ?? '').toString(),
        type: (j['type'] ?? 'mark').toString(),
        choices: List<String>.from(j['choices'] ?? []),
      );
}

class TrackerRow {
  String id;
  Map<String, String> cells; // column id -> value (dates are yyyy-mm-dd)
  TrackerRow({required this.id, Map<String, String>? cells}) : cells = cells ?? {};

  Map<String, dynamic> toJson() => {'id': id, 'cells': cells};

  factory TrackerRow.fromJson(Map<String, dynamic> j) => TrackerRow(
        id: j['id'],
        cells: {
          for (final e in Map<String, dynamic>.from(j['cells'] ?? {}).entries)
            e.key: (e.value ?? '').toString()
        },
      );
}

/// A flexible table, for example the fitout status of one wing.
class Tracker {
  String id;
  String title;
  DateTime created;
  bool showSrNo;
  String sortColId; // '' = the first column
  bool sortDesc;
  List<TrackerColumn> columns;
  List<TrackerRow> rows;

  Tracker({
    required this.id,
    required this.title,
    required this.created,
    this.showSrNo = true,
    this.sortColId = '',
    this.sortDesc = false,
    List<TrackerColumn>? columns,
    List<TrackerRow>? rows,
  })  : columns = columns ?? [],
        rows = rows ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created.toIso8601String(),
        'showSrNo': showSrNo,
        'sortColId': sortColId,
        'sortDesc': sortDesc,
        'columns': columns.map((e) => e.toJson()).toList(),
        'rows': rows.map((e) => e.toJson()).toList(),
      };

  factory Tracker.fromJson(Map<String, dynamic> j) => Tracker(
        id: j['id'],
        title: (j['title'] ?? '').toString(),
        created: DateTime.parse(j['created']),
        showSrNo: j['showSrNo'] != false,
        sortColId: (j['sortColId'] ?? '').toString(),
        sortDesc: j['sortDesc'] == true,
        columns: (j['columns'] as List? ?? [])
            .map((e) => TrackerColumn.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        rows: (j['rows'] as List? ?? [])
            .map((e) => TrackerRow.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );

  TrackerColumn? col(String id) => columns.where((c) => c.id == id).firstOrNull;

  String cell(TrackerRow r, String colId) => (r.cells[colId] ?? '').trim();

  /// Rows in the chosen order (default: first column, natural order 1, 2, 3 ... 11, 12).
  List<TrackerRow> sortedRows(Iterable<TrackerRow> src) {
    final l = src.toList();
    if (columns.isEmpty) return l;
    final c = col(sortColId) ?? columns.first;
    l.sort((a, b) {
      final x = cell(a, c.id), y = cell(b, c.id);
      int r;
      if (c.type == 'number') {
        final p = double.tryParse(x), q = double.tryParse(y);
        r = (p != null && q != null) ? p.compareTo(q) : naturalCompareBlankLast(x, y);
      } else {
        r = naturalCompareBlankLast(x, y); // dates (yyyy-mm-dd) sort correctly as text
      }
      return sortDesc ? -r : r;
    });
    return l;
  }

  /// A new tracker with the same columns as [t] and no flats (marks are kept as choices).
  factory Tracker.copyOf(Tracker t, String newId, String newTitle, String Function() nid) {
    final map = <String, String>{};
    final cols = <TrackerColumn>[];
    for (final c in t.columns) {
      final id = nid();
      map[c.id] = id;
      cols.add(TrackerColumn(id: id, name: c.name, type: c.type, choices: List.of(c.choices)));
    }
    return Tracker(
      id: newId,
      title: newTitle,
      created: DateTime.now(),
      showSrNo: t.showSrNo,
      sortColId: map[t.sortColId] ?? '',
      sortDesc: t.sortDesc,
      columns: cols,
    );
  }

  /// The paper "fitout status" sheet: flat number, work statuses, end date, remarks.
  factory Tracker.fitoutTemplate(String id, String title, String Function() nid) => Tracker(
        id: id,
        title: title,
        created: DateTime.now(),
        columns: [
          TrackerColumn(id: nid(), name: 'Flat No.', type: 'text'),
          TrackerColumn(id: nid(), name: 'Document status'),
          TrackerColumn(id: nid(), name: 'Carpentry work status'),
          TrackerColumn(id: nid(), name: 'Civil changes'),
          TrackerColumn(id: nid(), name: 'POP/Falls ceiling status'),
          TrackerColumn(id: nid(), name: 'Electrical changes'),
          TrackerColumn(id: nid(), name: 'Painting status'),
          TrackerColumn(id: nid(), name: 'Fitout work End Date', type: 'date'),
          TrackerColumn(id: nid(), name: 'Remarks', type: 'text'),
        ],
      );
}
