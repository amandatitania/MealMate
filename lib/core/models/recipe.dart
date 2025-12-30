import 'ingredient.dart';

class Recipe {
  final String? id;
  final String title;
  final String category;
  final int calories;
  final int minutes;
  final int servings;
  final String? imagePath; // ✅ path di storage
  final List<Ingredient> ingredients;
  final List<String> steps;

  const Recipe({
    this.id,
    required this.title,
    required this.category,
    required this.calories,
    required this.minutes,
    required this.servings,
    this.imagePath,
    required this.ingredients,
    required this.steps,
  });

  factory Recipe.fromMap(Map<String, dynamic> map) {
    final ingredientsRaw = (map['ingredients'] as List? ?? const []);
    final stepsRaw = (map['steps'] as List? ?? const []);

    return Recipe(
      id: map['id']?.toString(),
      title: (map['title'] ?? '') as String,
      category: (map['category'] ?? 'Breakfast') as String,
      calories: (map['calories'] ?? 0) as int,
      minutes: (map['minutes'] ?? 0) as int,
      servings: (map['servings'] ?? 1) as int,
      imagePath: map['image_path'] as String?,
      ingredients: ingredientsRaw
          .map((e) => Ingredient.fromMap(Map<String, dynamic>.from(e)))
          .toList()
          .cast(),
      steps: stepsRaw.map((e) => e.toString()).toList(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'category': category,
        'calories': calories,
        'minutes': minutes,
        'servings': servings,
        'image_path': imagePath,
        'ingredients': ingredients.map((e) => e.toMap()).toList(),
        'steps': steps,
      };
}
