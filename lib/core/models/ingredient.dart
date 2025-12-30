class Ingredient {
  final String name;
  final double qty;
  final String unit;

  const Ingredient({
    required this.name,
    required this.qty,
    required this.unit,
  });

  Ingredient copyWith({
    String? name,
    double? qty,
    String? unit,
  }) {
    return Ingredient(
      name: name ?? this.name,
      qty: qty ?? this.qty,
      unit: unit ?? this.unit,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'qty': qty,
        'unit': unit,
      };

  factory Ingredient.fromMap(Map<String, dynamic> map) {
    return Ingredient(
      name: (map['name'] ?? '').toString(),
      qty: (map['qty'] is num) ? (map['qty'] as num).toDouble() : double.tryParse('${map['qty']}') ?? 0,
      unit: (map['unit'] ?? '').toString(),
    );
  }
}
