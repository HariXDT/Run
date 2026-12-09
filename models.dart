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
class QuickSnag {
  String id;
  DateTime date;
  String category; // type of snag, e.g. NTA / House Keeping / Lobby
  String tower; // building, e.g. A or Tower A
  String area; // floor / area inside the tower
  String location; // the exact spot, e.g. Flat 704 bathroom
  String description;
  String? photo; // file name inside the photos folder
  bool closed; // false = Open, true = Closed

  QuickSnag({
    required this.id,
    required this.date,
    this.category = '',
    this.tower = '',
    this.area = '',
    this.location = '',
    this.description = '',
    this.photo,
    this.closed = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'category': category,
        'tower': tower,
        'area': area,
        'location': location,
        'description': description,
        'photo': photo,
        'closed': closed,
      };

  factory QuickSnag.fromJson(Map<String, dynamic> j) => QuickSnag(
        id: j['id'],
        date: DateTime.parse(j['date']),
        category: j['category'] ?? '',
        tower: j['tower'] ?? '',
        area: j['area'] ?? '',
        location: j['location'] ?? '',
        description: j['description'] ?? '',
        photo: j['photo'],
        closed: j['closed'] == true,
      );
}

/// A named list of quick snags (e.g. "Tower B walk 06-12-2026").
class QuickReport {
  String id;
  String title;
  DateTime created;
  List<QuickSnag> snags;

  QuickReport({
    required this.id,
    required this.title,
    required this.created,
    List<QuickSnag>? snags,
  }) : snags = snags ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created.toIso8601String(),
        'snags': snags.map((e) => e.toJson()).toList(),
      };

  factory QuickReport.fromJson(Map<String, dynamic> j) => QuickReport(
        id: j['id'],
        title: j['title'],
        created: DateTime.parse(j['created']),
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
