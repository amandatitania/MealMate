import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/recipe.dart';
import 'recipe_detail_page.dart';
import 'recipe_form_sheet.dart';

class RecipesPage extends StatefulWidget {
  const RecipesPage({super.key});

  @override
  State<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends State<RecipesPage> {
  final searchC = TextEditingController();
  String filter = 'All';

  final filters = const ['All', 'Breakfast', 'Lunch', 'Dinner', 'Snack'];

  SupabaseClient get _client => Supabase.instance.client;

  static const _bucketName = 'recipe-image';

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  String? _recipeId(Recipe r) {
    try {
      final d = r as dynamic;
      final v = d.id ?? d.recipeId ?? d.recipe_id;
      return v?.toString();
    } catch (_) {
      return null;
    }
  }

  Stream<List<Recipe>> _recipesStream() {
    final user = _client.auth.currentUser;
    if (user == null) return const Stream.empty();

    return _client
        .from('recipes')
        .stream(primaryKey: ['id'])
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .map((rows) => rows
            .map((m) => Recipe.fromMap(Map<String, dynamic>.from(m)))
            .toList());
  }

  List<Recipe> _applySearchFilter(List<Recipe> recipes) {
    final q = searchC.text.trim().toLowerCase();

    return recipes.where((r) {
      final matchFilter = (filter == 'All') ? true : r.category == filter;

      final matchQuery = q.isEmpty
          ? true
          : (r.title.toLowerCase().contains(q) ||
              r.category.toLowerCase().contains(q) ||
              r.ingredients.any((i) => i.name.toLowerCase().contains(q)));

      return matchFilter && matchQuery;
    }).toList();
  }

  Future<String?> _insertRecipe(Recipe r) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Not logged in');

    final data = r.toMap();
    data.remove('id');
    data['user_id'] = user.id;

    final res = await _client.from('recipes').insert(data).select('id').single();
    return res['id']?.toString();
  }

  Future<void> _updateRecipe(String id, Recipe r) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Not logged in');

    final data = r.toMap();
    data.remove('id');
    data.remove('user_id');
    data.remove('created_at');

    await _client.from('recipes').update(data).eq('id', id).eq('user_id', user.id);
  }

  Future<void> _deleteRecipe(Recipe r) async {
  final user = _client.auth.currentUser;
  if (user == null) throw const AuthException('Not logged in');

  final id = _recipeId(r);
  if (id == null) throw Exception('Recipe id tidak ditemukan');

  final deleted = await _client
      .from('recipes')
      .delete()
      .eq('id', id)
      .eq('user_id', user.id)
      .select('id'); // ✅ cek row yang bener-bener kehapus

  if (deleted.isEmpty) {
    throw Exception('Tidak ada data yang terhapus. Cek user_id dan RLS policy delete.');
  }

  final path = r.imagePath;
  if (path != null && path.trim().isNotEmpty) {
    try {
      await _client.storage.from('recipe-image').remove([path]);
    } catch (_) {}
  }
}


  void _openDetail(Recipe r) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RecipeDetailPage(recipe: r)),
    );
  }

  String? _photoUrl(Recipe r) {
    final path = r.imagePath;
    if (path == null || path.trim().isEmpty) return null;
    try {
      return _client.storage.from(_bucketName).getPublicUrl(path);
    } catch (_) {
      return null;
    }
  }

  void _openAddRecipe() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RecipeFormSheet(
        initial: null,
        onSave: (recipe) async {
          await _insertRecipe(recipe);
          _snack('Recipe saved ✅');
        },
      ),
    );
  }

  void _openEditRecipe(Recipe r) {
    final id = _recipeId(r);
    if (id == null) {
      _snack('Tidak bisa edit: Recipe id tidak ditemukan (cek model Recipe).');
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RecipeFormSheet(
        initial: r,
        onSave: (updated) async {
          await _updateRecipe(id, updated);
          _snack('Recipe updated ✅');
        },
      ),
    );
  }

  Future<void> _confirmDelete(Recipe r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete recipe?'),
        content: Text('Hapus "${r.title}"? Tindakan ini tidak bisa dibatalkan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _deleteRecipe(r);
      _snack('Recipe deleted ✅');
    } on PostgrestException catch (e) {
      _snack('DB error: ${e.message}');
    } catch (e) {
      _snack('Failed delete: $e');
    }
  }

  @override
  void dispose() {
    searchC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _client.auth.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      body: SafeArea(
        child: user == null
            ? const Center(child: Text('Please login first'))
            : StreamBuilder<List<Recipe>>(
                stream: _recipesStream(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text('Error: ${snapshot.error}'));
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final all = snapshot.data!;
                  final list = _applySearchFilter(all);

                  return CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                          child: _TopHeader(
                            controller: searchC,
                            onChanged: (_) => setState(() {}),
                            onClear: () {
                              searchC.clear();
                              setState(() {});
                            },
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 42,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            scrollDirection: Axis.horizontal,
                            itemCount: filters.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final f = filters[i];
                              final isOn = f == filter;
                              return ChoiceChip(
                                label: Text(f),
                                selected: isOn,
                                onSelected: (_) => setState(() => filter = f),
                              );
                            },
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: const [
                              Text(
                                'Popular Recipes',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      if (list.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: _EmptyState(onAdd: _openAddRecipe),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                          sliver: SliverList.separated(
                            itemCount: list.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 12),
                            itemBuilder: (_, i) {
                              final r = list[i];
                              final photo = _photoUrl(r);
                              final tag = 'recipe_img_${_recipeId(r) ?? r.title}';

                              return _RecipeListCard(
                                recipe: r,
                                photoUrl: photo,
                                heroTag: tag,
                                onTap: () => _openDetail(r),
                                onEdit: () => _openEditRecipe(r),
                                onDelete: () => _confirmDelete(r),
                              );
                            },
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddRecipe,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add recipe'),
      ),
    );
  }
}

/* =======================
   UI
======================= */

class _TopHeader extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _TopHeader({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F766E), Color(0xFF10B981), Color(0xFF0EA5E9)],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.12),
            blurRadius: 22,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Discover new meals 👋',
            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            'Search recipes, plan weekly meals, auto-generate grocery list.',
            style: TextStyle(color: Colors.white.withOpacity(0.9), fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: 'Search recipes, categories, ingredients...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(onPressed: onClear, icon: const Icon(Icons.close_rounded)),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipeListCard extends StatelessWidget {
  final Recipe recipe;
  final String? photoUrl;
  final String heroTag;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _RecipeListCard({
    required this.recipe,
    required this.photoUrl,
    required this.heroTag,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: Colors.white,
          border: Border.all(color: Colors.black.withOpacity(0.06)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                width: 88,
                height: 88,
                child: Hero(
                  tag: heroTag,
                  child: (photoUrl == null)
                      ? Container(
                          color: Colors.black.withOpacity(0.06),
                          child: const Icon(Icons.image_rounded),
                        )
                      : Image.network(
                          photoUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: Colors.black.withOpacity(0.06),
                            child: const Icon(Icons.image_not_supported_outlined),
                          ),
                          loadingBuilder: (context, child, progress) {
                            if (progress == null) return child;
                            return Container(
                              color: Colors.black.withOpacity(0.06),
                              child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            );
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(recipe.title,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                  const SizedBox(height: 6),
                  Text(
                    '${recipe.category} • ${recipe.minutes} min • ${recipe.calories} kcal',
                    style: TextStyle(color: Colors.black.withOpacity(0.65), fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      _Pill(icon: Icons.people_alt_rounded, text: '${recipe.servings} serving'),
                      _Pill(icon: Icons.local_fire_department_rounded, text: '${recipe.calories} kcal'),
                    ],
                  )
                ],
              ),
            ),
            const SizedBox(width: 10),

            // ✅ MENU EDIT / DELETE
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) {
                if (v == 'edit') onEdit();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.black.withOpacity(0.05),
                  border: Border.all(color: Colors.black.withOpacity(0.06)),
                ),
                child: const Icon(Icons.more_horiz_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Pill({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Colors.black.withOpacity(0.05),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onAdd;
  const _EmptyState({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
        color: Colors.white,
      ),
      child: Column(
        children: [
          const Icon(Icons.menu_book_outlined, size: 38),
          const SizedBox(height: 10),
          const Text('No recipes found',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 6),
          Text(
            'Add your first recipe and it will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.black.withOpacity(0.65),
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add recipe'),
            ),
          ),
        ],
      ),
    );
  }
}
