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
      );
}

class Report {
  String id;
  String title;
  DateTime created;
  List<Item> items;

  Report({
    required this.id,
    required this.title,
    required this.created,
    List<Item>? items,
  }) : items = items ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created.toIso8601String(),
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: j['id'],
        title: j['title'],
        created: DateTime.parse(j['created']),
        items: (j['items'] as List)
            .map((e) => Item.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

String fmtDate(DateTime? d) => d == null
    ? ''
    : '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
