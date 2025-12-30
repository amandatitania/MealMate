import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PlannerPage extends StatefulWidget {
  const PlannerPage({super.key});

  @override
  State<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends State<PlannerPage> {
  final _client = Supabase.instance.client;

  DateTime selectedDay = DateTime.now();
  bool loading = true;
  String? error;

  // ✅ sekarang sumber planner dari planner_meals
  List<Map<String, dynamic>> planned = []; // planner_meals join recipes
  List<Map<String, dynamic>> recipes = []; // recipes list for picker

  final mealTypes = const ['Breakfast', 'Lunch', 'Dinner', 'Snack'];
  static const _bucketName = 'recipe-image';

  @override
  void initState() {
    super.initState();
    selectedDay = _dayOnly(DateTime.now());
    _loadAll();
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t), behavior: SnackBarBehavior.floating),
    );
  }

  DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  List<DateTime> _weekDaysFrom(DateTime anchor) {
    final start = _dayOnly(anchor);
    return List.generate(7, (i) => start.add(Duration(days: i)));
  }

  int _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse((v ?? '').toString()) ?? 0;
  }

  Future<void> _loadAll() async {
    setState(() {
      loading = true;
      error = null;
    });

    try {
      final user = _client.auth.currentUser;
      if (user == null) {
        setState(() {
          loading = false;
          error = 'Not logged in';
        });
        return;
      }

      // recipes (punya kamu)
      final r = await _client
          .from('recipes')
          .select(
            'id,title,category,calories_per_serving,minutes,servings,image_path,created_at',
          )
          .eq('user_id', user.id)
          .order('created_at', ascending: false);

      recipes = (r as List).map((e) => Map<String, dynamic>.from(e)).toList();

      await _loadPlannerForWeek(selectedDay);

      setState(() => loading = false);
    } catch (e) {
      setState(() {
        loading = false;
        error = e.toString();
      });
    }
  }

  Future<void> _loadPlannerForWeek(DateTime anchor) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    final start = _dayOnly(anchor);
    final end = start.add(const Duration(days: 7));

    // ✅ AMBIL dari planner_meals (date = DATE)
    // join recipes untuk tampil title/minutes/image di planner page
    final p = await _client
        .from('planner_meals')
        .select(
          'id, date, meal_type, calories, recipe_id, recipe_title, recipes (id,title,calories_per_serving,minutes,category,image_path,servings)',
        )
        .eq('user_id', user.id)
        .gte('date', _dateKey(start))
        .lt('date', _dateKey(end))
        .order('date', ascending: true);

    planned = (p as List).map((e) => Map<String, dynamic>.from(e)).toList();
    if (mounted) setState(() {});
  }

  int _caloriesFromRecipeMap(Map<String, dynamic> rec) {
    final v = rec['calories_per_serving'];
    if (v is num) return v.toInt();
    return 0;
  }

  String? _imageUrlFromRecipeMap(Map<String, dynamic> rec) {
    final path = rec['image_path']?.toString();
    if (path == null || path.trim().isEmpty) return null;
    try {
      return _client.storage.from(_bucketName).getPublicUrl(path);
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> _plannedForDay(DateTime day) {
    final key = _dateKey(_dayOnly(day));
    return planned.where((x) {
      final d = (x['date'] ?? '').toString();
      final dk = d.length >= 10 ? d.substring(0, 10) : d;
      return dk == key;
    }).toList();
  }

  List<Map<String, dynamic>> _plannedForMeal(DateTime day, String mealType) {
    return _plannedForDay(day)
        .where((x) => (x['meal_type']?.toString() ?? '') == mealType)
        .toList();
  }

  int _totalCaloriesForDay(DateTime day) {
    final items = _plannedForDay(day);
    int sum = 0;

    for (final it in items) {
      // ✅ pakai calories yang disimpan di planner_meals
      final c = _toInt(it['calories']);
      if (c > 0) {
        sum += c;
        continue;
      }

      // fallback kalau calories kosong
      final rec = it['recipes'];
      if (rec is Map) {
        sum += _caloriesFromRecipeMap(Map<String, dynamic>.from(rec));
      }
    }

    return sum;
  }

  int _totalCaloriesForWeek(DateTime anchor) {
    final days = _weekDaysFrom(anchor);
    return days.fold<int>(0, (acc, d) => acc + _totalCaloriesForDay(d));
  }

  // ✅ recipeId sekarang String (UUID), BUKAN int
  Future<void> _addPlan({
    required DateTime day,
    required String mealType,
    required String recipeId, // UUID
    required String recipeTitle, // ✅ WAJIB (kolom NOT NULL)
    required int calories,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    await _client.from('planner_meals').insert({
      'user_id': user.id,
      'date': _dateKey(_dayOnly(day)), // DATE
      'meal_type': mealType,
      'recipe_id': recipeId, // ✅ UUID string
      'recipe_title': recipeTitle, // ✅ FIX NOT NULL
      'calories': calories,
    }).select('id');

    await _loadPlannerForWeek(day);
  }

  // ✅ recipeId sekarang String (UUID), BUKAN int
  Future<void> _updatePlan({
    required String plannerMealId,
    required DateTime day,
    required String mealType,
    required String recipeId, // UUID
    required String recipeTitle, // ✅ WAJIB (kolom NOT NULL)
    required int calories,
  }) async {
    await _client.from('planner_meals').update({
      'meal_type': mealType,
      'recipe_id': recipeId, // ✅ UUID string
      'recipe_title': recipeTitle, // ✅ FIX NOT NULL
      'calories': calories,
    }).eq('id', plannerMealId);

    await _loadPlannerForWeek(day);
  }

  Future<void> _deletePlan(String id) async {
    await _client.from('planner_meals').delete().eq('id', id).select('id');
    await _loadPlannerForWeek(selectedDay);
  }

  String _prettyDate(DateTime d) {
    const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final wd = w[d.weekday - 1];
    return '$wd • ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  }

  String _dayLabel(DateTime d) {
    const w = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return '${w[d.weekday - 1]} ${d.day}';
  }

  void _prevWeek() {
    final prev = selectedDay.subtract(const Duration(days: 7));
    setState(() => selectedDay = _dayOnly(prev));
    _loadPlannerForWeek(selectedDay);
  }

  void _nextWeek() {
    final next = selectedDay.add(const Duration(days: 7));
    setState(() => selectedDay = _dayOnly(next));
    _loadPlannerForWeek(selectedDay);
  }

  // ✅ Add + Edit sheet (no auto check for Add)
  void _openPlanSheet({
    required DateTime day,
    String? presetMealType,
    String? initialPlannerId,
    String? initialRecipeId,
  }) {
    if (recipes.isEmpty) {
      _snack('Belum ada recipe. Tambahkan recipe dulu ya.');
      return;
    }

    final isEdit =
        (initialPlannerId != null && initialPlannerId.trim().isNotEmpty);

    String mealType = presetMealType ?? 'Lunch';
    String? selectedRecipeId = isEdit ? initialRecipeId : null;

    if (selectedRecipeId != null &&
        !recipes.any((r) => r['id'].toString() == selectedRecipeId)) {
      selectedRecipeId = null;
    }

    String query = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return DraggableScrollableSheet(
          initialChildSize: 0.92,
          minChildSize: 0.55,
          maxChildSize: 0.95,
          builder: (ctx, scrollCtrl) {
            return StatefulBuilder(
              builder: (context, setLocal) {
                final filtered = recipes.where((r) {
                  if (query.trim().isEmpty) return true;
                  final t = (r['title'] ?? '').toString().toLowerCase();
                  final c = (r['category'] ?? '').toString().toLowerCase();
                  return t.contains(query.toLowerCase()) ||
                      c.contains(query.toLowerCase());
                }).toList();

                Map<String, dynamic>? selectedRecipe;
                if (selectedRecipeId != null) {
                  selectedRecipe = recipes.firstWhere(
                    (e) => e['id'].toString() == selectedRecipeId,
                    orElse: () => <String, dynamic>{},
                  );
                  if (selectedRecipe.isEmpty) selectedRecipe = null;
                }

                final canSave =
                    selectedRecipeId != null && selectedRecipe != null;

                return Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF6F8FB),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            isEdit ? 'Edit meal plan' : 'Plan a meal',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _prettyDate(day),
                          style: TextStyle(
                            color: Colors.black.withOpacity(0.65),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          children: mealTypes.map((m) {
                            final on = m == mealType;
                            return ChoiceChip(
                              label: Text(m),
                              selected: on,
                              onSelected: (_) => setLocal(() => mealType = m),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 12),

                      TextField(
                        onChanged: (v) => setLocal(() => query = v),
                        decoration: InputDecoration(
                          hintText: 'Search recipe...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (selectedRecipe != null) ...[
                        _SelectedRecipePreview(
                          title: selectedRecipe['title']?.toString() ?? '-',
                          meta:
                              '${selectedRecipe['category'] ?? '-'} • ${(selectedRecipe['minutes'] ?? 0)} min • ${_caloriesFromRecipeMap(selectedRecipe)} kcal',
                          imageUrl: _imageUrlFromRecipeMap(selectedRecipe),
                        ),
                        const SizedBox(height: 10),
                      ],

                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Material(
                            color: Colors.white,
                            child: ListView.separated(
                              controller: scrollCtrl,
                              padding: const EdgeInsets.all(10),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => Divider(
                                height: 1,
                                color: Colors.black.withOpacity(0.06),
                              ),
                              itemBuilder: (_, i) {
                                final r = filtered[i];
                                final id = r['id'].toString(); // ✅ UUID string
                                final title = r['title']?.toString() ?? '-';
                                final meta =
                                    '${r['category'] ?? '-'} • ${(r['minutes'] ?? 0)} min • ${_caloriesFromRecipeMap(r)} kcal';
                                final img = _imageUrlFromRecipeMap(r);
                                final selected = id == selectedRecipeId;

                                return ListTile(
                                  onTap: () =>
                                      setLocal(() => selectedRecipeId = id),
                                  leading: _Thumb(url: img),
                                  title: Text(
                                    title,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900),
                                  ),
                                  subtitle: Text(meta),
                                  trailing: selected
                                      ? const Icon(Icons.check_circle_rounded,
                                          color: Color(0xFF10B981))
                                      : const Icon(Icons.circle_outlined),
                                );
                              },
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton.icon(
                          onPressed: !canSave
                              ? null
                              : () async {
                                  Navigator.pop(context);

                                  try {
                                    final rid = selectedRecipeId!.trim(); // ✅ UUID
                                    if (rid.isEmpty) {
                                      _snack('Pilih recipe dulu.');
                                      return;
                                    }

                                    final title = (selectedRecipe!['title'] ?? '')
                                        .toString()
                                        .trim();
                                    if (title.isEmpty) {
                                      _snack('Judul recipe kosong.');
                                      return;
                                    }

                                    final calories =
                                        _caloriesFromRecipeMap(selectedRecipe!);

                                    if (isEdit) {
                                      await _updatePlan(
                                        plannerMealId: initialPlannerId!,
                                        day: day,
                                        mealType: mealType,
                                        recipeId: rid, // ✅ UUID string
                                        recipeTitle: title, // ✅ FIX NOT NULL
                                        calories: calories,
                                      );
                                      _snack('Updated ✅');
                                    } else {
                                      await _addPlan(
                                        day: day,
                                        mealType: mealType,
                                        recipeId: rid, // ✅ UUID string
                                        recipeTitle: title, // ✅ FIX NOT NULL
                                        calories: calories,
                                      );
                                      _snack('Planned ✅');
                                    }
                                  } catch (e) {
                                    _snack('Failed: $e');
                                  }
                                },
                          icon: Icon(
                              isEdit ? Icons.save_rounded : Icons.add_rounded),
                          label: Text(isEdit ? 'Save' : 'Add'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _openAddSheet(DateTime day, {String? presetMealType}) {
    _openPlanSheet(day: day, presetMealType: presetMealType);
  }

  void _openEditSheet({
    required DateTime day,
    required Map<String, dynamic> plannerRow,
  }) {
    _openPlanSheet(
      day: day,
      presetMealType: plannerRow['meal_type']?.toString(),
      initialPlannerId: plannerRow['id']?.toString(),
      initialRecipeId: plannerRow['recipe_id']?.toString(), // ✅ UUID
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Planner Error\n$error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _loadAll,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              )
            ],
          ),
        ),
      );
    }

    final weekDays = _weekDaysFrom(selectedDay);
    final weekTotal = _totalCaloriesForWeek(selectedDay);

    final dayCalories = weekDays.map((d) => _totalCaloriesForDay(d)).toList();
    final maxCal = (dayCalories.isEmpty)
        ? 1
        : (dayCalories.reduce((a, b) => a > b ? a : b)).clamp(1, 100000);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          children: [
            // HERO
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0F766E),
                    Color(0xFF10B981),
                    Color(0xFF0EA5E9),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.12),
                    blurRadius: 22,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white.withOpacity(0.18)),
                    ),
                    child: const Icon(Icons.calendar_month_rounded,
                        color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Weekly Planner',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 16),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Plan meals • Track calories • Stay consistent',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _loadAll,
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                  )
                ],
              ),
            ),
            const SizedBox(height: 12),

            // WEEK SUMMARY + CHART
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: Colors.white,
                border: Border.all(color: Colors.black.withOpacity(0.06)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 18,
                    offset: const Offset(0, 10),
                  )
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: _prevWeek,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            '${_prettyDate(weekDays.first)}  —  ${_prettyDate(weekDays.last)}',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _nextWeek,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Text(
                        'Weekly calories',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 14),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: const Color(0xFF10B981).withOpacity(0.12),
                        ),
                        child: Text(
                          '$weekTotal kcal',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F766E)),
                        ),
                      )
                    ],
                  ),
                  const SizedBox(height: 10),

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List.generate(7, (i) {
                      final h = (dayCalories[i] / maxCal).clamp(0.0, 1.0);
                      final isSel =
                          _dayOnly(weekDays[i]) == _dayOnly(selectedDay);

                      return Expanded(
                        child: GestureDetector(
                          onTap: () => setState(
                              () => selectedDay = _dayOnly(weekDays[i])),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 250),
                                  height: 62 * h + 8,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    gradient: LinearGradient(
                                      begin: Alignment.bottomCenter,
                                      end: Alignment.topCenter,
                                      colors: isSel
                                          ? const [
                                              Color(0xFF10B981),
                                              Color(0xFF0EA5E9)
                                            ]
                                          : [
                                              Colors.black.withOpacity(0.08),
                                              Colors.black.withOpacity(0.03),
                                            ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _dayLabel(weekDays[i]),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                    color: isSel
                                        ? const Color(0xFF0F766E)
                                        : Colors.black.withOpacity(0.6),
                                  ),
                                )
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // DAY DETAIL
            _DayDetail(
              day: selectedDay,
              title: _prettyDate(selectedDay),
              totalCalories: _totalCaloriesForDay(selectedDay),
              mealTypes: mealTypes,
              plannedForMeal: (m) => _plannedForMeal(selectedDay, m),
              caloriesFromRecipeMap: _caloriesFromRecipeMap,
              imageUrlFromRecipeMap: _imageUrlFromRecipeMap,
              onAdd: (mealType) =>
                  _openAddSheet(selectedDay, presetMealType: mealType),
              onEdit: (plannerRow) =>
                  _openEditSheet(day: selectedDay, plannerRow: plannerRow),
              onDeleteItem: (id) async {
                try {
                  await _deletePlan(id);
                  _snack('Deleted ✅');
                } catch (e) {
                  _snack('Failed: $e');
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/* =======================
   UI COMPONENTS
======================= */

class _DayDetail extends StatelessWidget {
  final DateTime day;
  final String title;
  final int totalCalories;
  final List<String> mealTypes;

  final List<Map<String, dynamic>> Function(String mealType) plannedForMeal;
  final int Function(Map<String, dynamic> rec) caloriesFromRecipeMap;
  final String? Function(Map<String, dynamic> rec) imageUrlFromRecipeMap;

  final void Function(String mealType) onAdd;
  final void Function(Map<String, dynamic> plannerRow) onEdit;
  final Future<void> Function(String plannerItemId) onDeleteItem;

  const _DayDetail({
    required this.day,
    required this.title,
    required this.totalCalories,
    required this.mealTypes,
    required this.plannedForMeal,
    required this.caloriesFromRecipeMap,
    required this.imageUrlFromRecipeMap,
    required this.onAdd,
    required this.onEdit,
    required this.onDeleteItem,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: Colors.white,
        border: Border.all(color: Colors.black.withOpacity(0.06)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 18,
            offset: const Offset(0, 10),
          )
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 16)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: Colors.black.withOpacity(0.05),
                ),
                child: Text('$totalCalories kcal',
                    style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...mealTypes.map((meal) {
            final items = plannedForMeal(meal);

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text(meal,
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                      const Spacer(),
                      InkWell(
                        onTap: () => onAdd(meal),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: const Color(0xFF10B981).withOpacity(0.12),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.add_rounded,
                                  size: 18, color: Color(0xFF0F766E)),
                              SizedBox(width: 6),
                              Text('Add',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF0F766E))),
                            ],
                          ),
                        ),
                      )
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: Colors.black.withOpacity(0.04),
                      ),
                      child: Text(
                        'No meals planned',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Colors.black.withOpacity(0.6),
                        ),
                      ),
                    )
                  else
                    Column(
                      children: items.map((row) {
                        final recAny = row['recipes'];
                        final rec = (recAny is Map)
                            ? Map<String, dynamic>.from(recAny)
                            : <String, dynamic>{};

                        // ✅ fallback ke recipe_title kalau join recipes kosong
                        final title = (rec['title']?.toString().trim().isNotEmpty ??
                                false)
                            ? rec['title'].toString()
                            : (row['recipe_title']?.toString().trim().isNotEmpty ??
                                    false)
                                ? row['recipe_title'].toString()
                                : '-';

                        final minutes = (rec['minutes'] is num)
                            ? (rec['minutes'] as num).toInt()
                            : 0;

                        final cal = (row['calories'] is num)
                            ? (row['calories'] as num).toInt()
                            : caloriesFromRecipeMap(rec);

                        final img = imageUrlFromRecipeMap(rec);

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _PlannedTile(
                            title: title,
                            subtitle: '$meal • $minutes min • $cal kcal',
                            imageUrl: img,
                            onEdit: () => onEdit(row),
                            onDelete: () => onDeleteItem(row['id'].toString()),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _PlannedTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? imageUrl;
  final VoidCallback onEdit;
  final Future<void> Function() onDelete;

  const _PlannedTile({
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _Thumb(url: imageUrl, size: 54),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 14)),
                    const SizedBox(height: 3),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.black.withOpacity(0.6),
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'edit') {
                    onEdit();
                  } else if (v == 'delete') {
                    await onDelete();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
                icon: const Icon(Icons.more_horiz_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedRecipePreview extends StatelessWidget {
  final String title;
  final String meta;
  final String? imageUrl;

  const _SelectedRecipePreview({
    required this.title,
    required this.meta,
    required this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Colors.white,
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Row(
        children: [
          _Thumb(url: imageUrl, size: 54),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14)),
                const SizedBox(height: 4),
                Text(meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.black.withOpacity(0.6),
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final String? url;
  final double size;

  const _Thumb({super.key, this.url, this.size = 46});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(14);
    final u = url?.trim();

    if (u == null || u.isEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: r,
          color: Colors.black.withOpacity(0.06),
        ),
        child: Icon(Icons.image_rounded, color: Colors.black.withOpacity(0.35)),
      );
    }

    return ClipRRect(
      borderRadius: r,
      child: Image.network(
        u,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) {
          return Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: r,
              color: Colors.black.withOpacity(0.06),
            ),
            child: Icon(Icons.broken_image_rounded,
                color: Colors.black.withOpacity(0.35)),
          );
        },
      ),
    );
  }
}
