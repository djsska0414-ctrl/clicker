import 'model_values.dart';

final class Setlist {
  const Setlist({
required this.id,
required this.name,
this.sortOrder = 0,
this.createdAt = 0,
this.updatedAt = 0,
});

final String id;
final String name;
final int sortOrder;
final int createdAt;
final int updatedAt;

RowMap toMap() => {
'id': id,
'name': name,
'sort_order': sortOrder,
'created_at': createdAt,
'updated_at': updatedAt,
};

RowMap toJson() => toMap();

factory Setlist.fromMap(RowMap row) => Setlist(
id: row['id'] as String,
name: row['name'] as String,
sortOrder: row['sort_order'] as int,
createdAt: row['created_at'] as int,
updatedAt: row['updated_at'] as int,
);

factory Setlist.fromJson(RowMap json) => Setlist.fromMap(json);

Setlist copyWith({
String? id,
String? name,
int? sortOrder,
int? createdAt,
int? updatedAt,
}) => Setlist(
id: id ?? this.id,
name: name ?? this.name,
sortOrder: sortOrder ?? this.sortOrder,
createdAt: createdAt ?? this.createdAt,
updatedAt: updatedAt ?? this.updatedAt,
);
}
