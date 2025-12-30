import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/recipe.dart';
import '../../core/models/ingredient.dart';

class RecipeDetailPage extends StatefulWidget {
  final Recipe recipe;
  const RecipeDetailPage({super.key, required this.recipe});

  @override
  State<RecipeDetailPage> createState() => _RecipeDetailPageState();
}

class _RecipeDetailPageState extends State<RecipeDetailPage>
    with SingleTickerProviderStateMixin {
  late final TabController tabC = TabController(length: 3, vsync: this);
  final supa = Supabase.instance.client;

  static const _bucketName = 'recipe-image';

  String _dateStr(DateTime d) => d.toIso8601String().substring(0, 10);

  String? _tryRecipeId(Recipe r) {
    try {
      final dr = r as dynamic;
      final v = dr.id ?? dr.recipeId ?? dr.recipe_id;
      if (v == null) return null;
      return v.toString();
    } catch (_) {
      return null;
    }
  }

  /// Ambil PATH (bukan link) dari model:
  /// recipe.imagePath / recipe.image_path / recipe.photoPath / dst
  String? _tryImagePath(Recipe r) {
    try {
      final dr = r as dynamic;
      final v =
          dr.imagePath ?? dr.image_path ?? dr.photoPath ?? dr.photo_path ?? dr.image;
      final s = (v ?? '').toString().trim();
      if (s.isEmpty) return null;
      return s;
    } catch (_) {
      return null;
    }
  }

  /// Convert storage path -> public URL
  String _publicUrlFromPath(String? path) {
    if (path == null || path.trim().isEmpty) return '';
    return supa.storage.from(_bucketName).getPublicUrl(path);
  }

  String _heroTag(Recipe r) {
    // pastikan unik & stabil
    final id = _tryRecipeId(r);
    return 'recipe_img_${id ?? r.title}';
  }

  @override
  void dispose() {
    tabC.dispose();
    super.dispose();
  }

  Future<void> _addToPlan() async {
    final user = supa.auth.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kamu harus login dulu.'), behavior: SnackBarBehavior.floating),
      );
      return;
    }

    final r = widget.recipe;
    final rid = _tryRecipeId(r);

    final input = await showModalBottomSheet<_PlanInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddToPlanSheet(
        recipeTitle: r.title,
        initialCalories: r.calories,
        initialDate: DateTime.now(),
      ),
    );

    if (input == null) return;

    // ⚠️ Sesuaikan nama tabel/kolom dengan punyamu.
    // Versi aman (minimal kolom):
    try {
      await supa.from('planner_items').insert({
        'user_id': user.id,
        'day': _dateStr(input.date),
        'meal_type': input.mealType,
        'recipe_id': rid, // kalau kolom ini ada
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added to ${input.mealType} • ${_dateStr(input.date)} ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal add to plan: $e'), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> _addIngredientsToGrocery() async {
    final user = supa.auth.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kamu harus login dulu.'), behavior: SnackBarBehavior.floating),
      );
      return;
    }

    final items = widget.recipe.ingredients;
    if (items.isEmpty) return;

    final payload = items.map((it) {
      return {
        'user_id': user.id,
        'name': it.name,
        'qty': it.qty,
        'unit': it.unit,
        'is_checked': false,
      };
    }).toList();

    try {
      await supa.from('grocery_items').insert(payload);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingredients added to Grocery ✅'), behavior: SnackBarBehavior.floating),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal add grocery: $e'), behavior: SnackBarBehavior.floating),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recipe;

    final path = _tryImagePath(r);
    final imageUrl = _publicUrlFromPath(path); // ✅ SAME IMAGE as input
    final heroTag = _heroTag(r);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // ===== HERO IMAGE / HEADER =====
          Positioned.fill(
            child: Hero(
              tag: heroTag,
              child: imageUrl.isEmpty
                  ? Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF0F766E), Color(0xFF22D3EE)],
                        ),
                      ),
                      child: const Center(
                        child: Icon(Icons.restaurant_rounded, color: Colors.white, size: 52),
                      ),
                    )
                  : Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF0F766E), Color(0xFF22D3EE)],
                          ),
                        ),
                        child: const Center(
                          child: Icon(Icons.broken_image_rounded, color: Colors.white, size: 44),
                        ),
                      ),
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return const Center(child: CircularProgressIndicator(strokeWidth: 2));
                      },
                    ),
            ),
          ),

          // overlay gradient biar teks kebaca
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.15),
                    Colors.black.withOpacity(0.75),
                  ],
                ),
              ),
            ),
          ),

          // Top buttons
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  _CircleButton(
                    icon: Icons.arrow_back_rounded,
                    onTap: () => Navigator.pop(context),
                  ),
                  const Spacer(),
                  _CircleButton(
                    icon: Icons.bookmark_border_rounded,
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Saved feature (optional)'), behavior: SnackBarBehavior.floating),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // ===== BOTTOM GLASS PANEL =====
          Align(
            alignment: Alignment.bottomCenter,
            child: _BottomPanel(
              tabC: tabC,
              recipe: r,
              onAddToPlan: _addToPlan,
              onAddIngredientsToGrocery: _addIngredientsToGrocery,
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  final TabController tabC;
  final Recipe recipe;
  final VoidCallback onAddToPlan;
  final VoidCallback onAddIngredientsToGrocery;

  const _BottomPanel({
    required this.tabC,
    required this.recipe,
    required this.onAddToPlan,
    required this.onAddIngredientsToGrocery,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0.0, end: 1.0),
      builder: (_, t, child) => Transform.translate(
        offset: Offset(0, (1 - t) * 40),
        child: Opacity(opacity: t, child: child),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            height: MediaQuery.of(context).size.height * 0.66,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            decoration: BoxDecoration(
              color: const Color(0xFFF6F8FB).withOpacity(0.96),
              border: Border(top: BorderSide(color: Colors.white.withOpacity(0.25))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: Text(
                        recipe.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F766E), Color(0xFF22D3EE)],
                        ),
                      ),
                      child: Text(
                        recipe.category,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _MetaChip(icon: Icons.timer_rounded, text: '${recipe.minutes} min'),
                    _MetaChip(icon: Icons.local_fire_department_rounded, text: '${recipe.calories} kcal'),
                    _MetaChip(icon: Icons.people_alt_rounded, text: '${recipe.servings} serving'),
                  ],
                ),

                const SizedBox(height: 14),

                TabBar(
                  controller: tabC,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w900),
                  indicatorSize: TabBarIndicatorSize.tab,
                  tabs: const [
                    Tab(text: 'Ingredients'),
                    Tab(text: 'Steps'),
                    Tab(text: 'Notes'),
                  ],
                ),

                const SizedBox(height: 10),

                Expanded(
                  child: TabBarView(
                    controller: tabC,
                    children: [
                      _IngredientsTab(
                        items: recipe.ingredients,
                        onAddAllToGrocery: onAddIngredientsToGrocery,
                      ),
                      _StepsTab(steps: recipe.steps),
                      _NotesTab(),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onAddIngredientsToGrocery,
                        icon: const Icon(Icons.shopping_basket_rounded),
                        label: const Text('To Grocery'),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: onAddToPlan,
                        icon: const Icon(Icons.add_task_rounded),
                        label: const Text('Add to Plan'),
                        style: ElevatedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IngredientsTab extends StatelessWidget {
  final List<Ingredient> items;
  final VoidCallback onAddAllToGrocery;
  const _IngredientsTab({required this.items, required this.onAddAllToGrocery});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return _EmptyBox(
        title: 'No ingredients',
        subtitle: 'Tambahkan ingredient di form recipe agar muncul di sini.',
      );
    }

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: onAddAllToGrocery,
            icon: const Icon(Icons.shopping_basket_rounded),
            label: const Text('Add all to Grocery'),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final it = items[i];
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.black.withOpacity(0.06)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: const Color(0xFF0F766E).withOpacity(0.10),
                      ),
                      child: const Icon(Icons.check_circle_outline_rounded),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(it.name, style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                    Text(
                      '${_fmt(it.qty)} ${it.unit}',
                      style: TextStyle(color: Colors.black.withOpacity(0.7), fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}

class _StepsTab extends StatelessWidget {
  final List<String> steps;
  const _StepsTab({required this.steps});

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) {
      return _EmptyBox(
        title: 'No steps yet',
        subtitle: 'Tambahkan langkah memasak di form recipe.',
      );
    }

    return ListView.separated(
      itemCount: steps.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.black.withOpacity(0.06)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: const Color(0xFFFFEDD5),
                  border: Border.all(color: Colors.black.withOpacity(0.06)),
                ),
                child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  steps[i],
                  style: TextStyle(height: 1.35, color: Colors.black.withOpacity(0.85), fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NotesTab extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _EmptyBox(
      title: 'Notes',
      subtitle: 'Bisa kamu kembangkan untuk tips, variasi bahan, atau catatan rasa.',
    );
  }
}

class _EmptyBox extends StatelessWidget {
  final String title;
  final String subtitle;
  const _EmptyBox({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(color: Colors.black.withOpacity(0.70), height: 1.35, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _MetaChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Colors.white,
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _CircleButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.16),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withOpacity(0.18)),
        ),
        child: Icon(icon, color: Colors.white),
      ),
    );
  }
}

/// ===== Add to Plan Sheet =====
class _PlanInput {
  final DateTime date;
  final String mealType;
  final int calories;

  const _PlanInput({
    required this.date,
    required this.mealType,
    required this.calories,
  });
}

class _AddToPlanSheet extends StatefulWidget {
  final String recipeTitle;
  final int initialCalories;
  final DateTime initialDate;

  const _AddToPlanSheet({
    required this.recipeTitle,
    required this.initialCalories,
    required this.initialDate,
  });

  @override
  State<_AddToPlanSheet> createState() => _AddToPlanSheetState();
}

class _AddToPlanSheetState extends State<_AddToPlanSheet> {
  late DateTime date = widget.initialDate;
  String mealType = 'Breakfast';
  late final TextEditingController caloriesC =
      TextEditingController(text: widget.initialCalories.toString());

  @override
  void dispose() {
    caloriesC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFF6F8FB),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.12),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.add_task_rounded),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Add to Plan', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                )
              ],
            ),
            const SizedBox(height: 10),
            _FieldCard(
              label: 'Date',
              child: InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: date,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => date = picked);
                },
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_month_rounded, size: 18),
                      const SizedBox(width: 10),
                      Text(date.toIso8601String().substring(0, 10), style: const TextStyle(fontWeight: FontWeight.w900)),
                      const Spacer(),
                      Icon(Icons.expand_more_rounded, color: Colors.black.withOpacity(0.45)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _FieldCard(
              label: 'Meal',
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: mealType,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'Breakfast', child: Text('Breakfast')),
                    DropdownMenuItem(value: 'Lunch', child: Text('Lunch')),
                    DropdownMenuItem(value: 'Dinner', child: Text('Dinner')),
                    DropdownMenuItem(value: 'Snack', child: Text('Snack')),
                  ],
                  onChanged: (v) => setState(() => mealType = v ?? 'Breakfast'),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _FieldCard(
              label: 'Calories (kcal)',
              child: TextField(
                controller: caloriesC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  prefixIcon: Icon(Icons.local_fire_department_rounded),
                  hintText: 'e.g. 320',
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () {
                  final calories = int.tryParse(caloriesC.text.trim()) ?? widget.initialCalories;
                  Navigator.pop(context, _PlanInput(date: date, mealType: mealType, calories: calories));
                },
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('Save to Planner'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldCard extends StatelessWidget {
  final String label;
  final Widget child;
  const _FieldCard({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: Colors.black.withOpacity(0.55), fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}
