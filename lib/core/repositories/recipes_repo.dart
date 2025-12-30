import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/recipe.dart';
import '../models/ingredient.dart';

class RecipesRepo {
  final SupabaseClient _c = Supabase.instance.client;

  Stream<List<Recipe>> streamMine() {
    final user = _c.auth.currentUser;
    if (user == null) return const Stream.empty();

    return _c
        .from('recipes')
        .stream(primaryKey: ['id'])
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .map((rows) {
          return rows.map((r) {
            final map = Map<String, dynamic>.from(r);

            final ingredientsRaw = (map['ingredients'] as List? ?? const []);
            final ingredients = ingredientsRaw
                .map((e) => Ingredient(
                      name: (e['name'] ?? '').toString(),
                      qty: (e['qty'] as num?)?.toDouble() ?? 1.0,
                      unit: (e['unit'] ?? 'pcs').toString(),
                    ))
                .toList();

            final stepsRaw = (map['steps'] as List? ?? const []);
            final steps = stepsRaw.map((e) => e.toString()).toList();

            return Recipe(
              title: (map['title'] ?? '').toString(),
              category: (map['category'] ?? 'Breakfast').toString(),
              calories: (map['calories'] ?? 0) as int,
              minutes: (map['minutes'] ?? 0) as int,
              servings: (map['servings'] ?? 1) as int,
              imagePath: map['image_path']?.toString(),
              ingredients: ingredients,
              steps: steps,
            );
          }).toList();
        });
  }

  Future<void> add(Recipe recipe) async {
    final user = _c.auth.currentUser;
    if (user == null) throw Exception('Not logged in');

    final payload = {
      'user_id': user.id,
      'title': recipe.title,
      'category': recipe.category,
      'calories': recipe.calories,
      'minutes': recipe.minutes,
      'servings': recipe.servings,
      'image_path': recipe.imagePath,
      'ingredients': recipe.ingredients
          .map((i) => {'name': i.name, 'qty': i.qty, 'unit': i.unit})
          .toList(),
      'steps': recipe.steps,
    };

    await _c.from('recipes').insert(payload);
  }
}
