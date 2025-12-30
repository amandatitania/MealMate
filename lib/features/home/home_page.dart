import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../recipes/recipes_page.dart';
import '../planner/planner_page.dart';
import '../grocery/grocery_page.dart';
import '../profile/profile_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int index = 0;

  final _dashKey = GlobalKey<_DashboardTabState>();

  String _displayName(User? user) {
    final meta = user?.userMetadata;
    final fullName = (meta?['full_name'] ??
            meta?['fullName'] ??
            meta?['name'] ??
            meta?['username'] ??
            '')
        .toString()
        .trim();
    if (fullName.isNotEmpty) return fullName;

    final email = user?.email ?? '';
    if (email.contains('@')) return email.split('@').first;
    return 'Friend';
  }

  void _onTapNav(int i) {
    setState(() => index = i);

    // refresh dashboard setiap balik ke Home
    if (i == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _dashKey.currentState?.refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    final name = _displayName(user);

    final tabs = [
      _DashboardTab(
        key: _dashKey,
        name: name,
        onGoRecipes: () => _onTapNav(1),
        onGoPlanner: () => _onTapNav(2),
        onGoGrocery: () => _onTapNav(3),
        onGoProfile: () => _onTapNav(4),
      ),
      const RecipesPage(),
      const PlannerPage(),
      const GroceryPage(),
      const ProfilePage(),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      body: SafeArea(
        child: IndexedStack(
          index: index,
          children: tabs,
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: index,
        onTap: _onTapNav,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Home'),
          BottomNavigationBarItem(
              icon: Icon(Icons.menu_book_rounded), label: 'Recipes'),
          BottomNavigationBarItem(
              icon: Icon(Icons.calendar_month_rounded), label: 'Planner'),
          BottomNavigationBarItem(
              icon: Icon(Icons.shopping_cart_rounded), label: 'Grocery'),
          BottomNavigationBarItem(
              icon: Icon(Icons.person_rounded), label: 'Profile'),
        ],
      ),
    );
  }
}

class _DashboardTab extends StatefulWidget {
  final String name;
  final VoidCallback onGoRecipes;
  final VoidCallback onGoPlanner;
  final VoidCallback onGoGrocery;
  final VoidCallback onGoProfile;

  const _DashboardTab({
    super.key,
    required this.name,
    required this.onGoRecipes,
    required this.onGoPlanner,
    required this.onGoGrocery,
    required this.onGoProfile,
  });

  @override
  State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab> {
  final _client = Supabase.instance.client;

  bool loading = true;
  String? error;

  final _searchC = TextEditingController();
  String category = 'All';

  int caloriesToday = 0;
  int goalToday = 2000;
  int recipesSaved = 0;
  int mealsPlanned = 0;
  int groceryPending = 0;

  List<double> weeklyCalories = const [0, 0, 0, 0, 0, 0, 0];

  List<Map<String, dynamic>> recommended = [];
  List<Map<String, dynamic>> todayPlan = [];
  List<_ActivityItem> activities = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchC.dispose();
    super.dispose();
  }

  Future<void> refresh() async => _load(showLoader: false);

  String _dateKey(DateTime d) =>
      DateTime(d.year, d.month, d.day).toIso8601String().substring(0, 10);

  DateTime _startOfWeek(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    final diff = (day.weekday - DateTime.monday);
    return day.subtract(Duration(days: diff));
  }

  String? _publicUrl(String? path) {
    if (path == null) return null;
    final p = path.trim();
    if (p.isEmpty) return null;
    try {
      return _client.storage.from('recipe-image').getPublicUrl(p);
    } catch (_) {
      return null;
    }
  }

  int _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    final s = (v ?? '').toString();
    return int.tryParse(s) ?? 0;
  }

  Future<void> _load({bool showLoader = true}) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    if (showLoader) {
      setState(() {
        loading = true;
        error = null;
      });
    } else {
      error = null;
    }

    try {
      final now = DateTime.now();
      final today = _dateKey(now);
      final startWeek = _startOfWeek(now);
      final endWeek = startWeek.add(const Duration(days: 6));

      // recipes count
      final recipeRows =
          await _client.from('recipes').select('id').eq('user_id', user.id);
      recipesSaved = (recipeRows as List).length;

      // grocery pending
      final gRows = await _client
          .from('grocery_items')
          .select('id, done')
          .eq('user_id', user.id);
      groceryPending =
          (gRows as List).where((e) => (e['done'] ?? false) != true).length;

      // planner meals this week
      final planWeekRows = await _client
          .from('planner_meals')
          .select('id, date')
          .eq('user_id', user.id)
          .gte('date', _dateKey(startWeek))
          .lte('date', _dateKey(endWeek));
      mealsPlanned = (planWeekRows as List).length;

      // today plan + calories today
      final todayRows = await _client
          .from('planner_meals')
          .select('id, meal_type, date, recipes(title, calories, image_path)')
          .eq('user_id', user.id)
          .eq('date', today);

      todayPlan = (todayRows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      int totalToday = 0;
      for (final it in todayPlan) {
        final rec = it['recipes'];
        if (rec is Map) totalToday += _toInt(rec['calories']);
      }
      caloriesToday = totalToday;

      // weekly calories
      final weekRows = await _client
          .from('planner_meals')
          .select('date, recipes(calories)')
          .eq('user_id', user.id)
          .gte('date', _dateKey(startWeek))
          .lte('date', _dateKey(endWeek));

      final map = <String, int>{};
      for (final row in (weekRows as List)) {
        final m = Map<String, dynamic>.from(row as Map);
        final d = (m['date'] ?? '').toString().substring(0, 10);
        final rec = m['recipes'];
        final kcal = (rec is Map) ? _toInt(rec['calories']) : 0;
        map[d] = (map[d] ?? 0) + kcal;
      }

      final w = <double>[];
      for (int i = 0; i < 7; i++) {
        final day = startWeek.add(Duration(days: i));
        final key = _dateKey(day);
        w.add((map[key] ?? 0).toDouble());
      }
      weeklyCalories = w;

      // recommended recipes
      dynamic q = _client
          .from('recipes')
          .select('id, title, calories, category, image_path')
          .eq('user_id', user.id)
          .order('created_at', ascending: false)
          .limit(12);

      final keyword = _searchC.text.trim();
      if (category != 'All') q = q.eq('category', category);
      if (keyword.isNotEmpty) q = q.ilike('title', '%$keyword%');

      final recRows = await q;
      recommended = (recRows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      // recent activity
      final recentPlan = await _client
          .from('planner_meals')
          .select('created_at, meal_type, date, recipes(title, calories)')
          .eq('user_id', user.id)
          .order('created_at', ascending: false)
          .limit(5);

      final recentGro = await _client
          .from('grocery_items')
          .select('created_at, name, qty, unit, done')
          .eq('user_id', user.id)
          .order('created_at', ascending: false)
          .limit(5);

      final acts = <_ActivityItem>[];

      for (final r in (recentPlan as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final mealType = (m['meal_type'] ?? 'Meal').toString();
        final date = (m['date'] ?? '').toString().substring(0, 10);
        final rec = m['recipes'];
        final title =
            (rec is Map ? (rec['title'] ?? 'Recipe') : 'Recipe').toString();
        final kcal = (rec is Map) ? _toInt(rec['calories']) : 0;

        acts.add(_ActivityItem(
          icon: Icons.calendar_month_rounded,
          title: 'Planned $mealType',
          subtitle: '$title • $kcal kcal • $date',
          ts: _tryParseDate(m['created_at']) ?? DateTime.now(),
        ));
      }

      for (final r in (recentGro as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final name = (m['name'] ?? 'Item').toString();
        final qty = (m['qty'] is num) ? (m['qty'] as num).toDouble() : 1.0;
        final unit = (m['unit'] ?? 'pcs').toString();
        final done = (m['done'] ?? false) == true;

        acts.add(_ActivityItem(
          icon: done ? Icons.check_circle_rounded : Icons.shopping_cart_rounded,
          title: done ? 'Purchased' : 'Added to grocery',
          subtitle: '$name • ${_fmtQty(qty)} $unit',
          ts: _tryParseDate(m['created_at']) ?? DateTime.now(),
        ));
      }

      acts.sort((a, b) => b.ts.compareTo(a.ts));
      activities = acts.take(6).toList();

      setState(() {
        loading = false;
        error = null;
      });
    } catch (e) {
      setState(() {
        loading = false;
        error = e.toString();
      });
    }
  }

  DateTime? _tryParseDate(dynamic v) {
    if (v == null) return null;
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  static String _fmtQty(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        children: [
          _HeaderPro(
            name: widget.name,
            onLogout: () async => _client.auth.signOut(),
          ),
          const SizedBox(height: 14),

          if (loading) ...[
            _SkeletonDashboard(),
            const SizedBox(height: 12),
          ] else if (error != null) ...[
            _ErrorCard(
              title: 'Dashboard Error',
              message: error!,
              onRetry: () => _load(),
            ),
            const SizedBox(height: 12),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: _KpiCard(
                    title: 'Today',
                    value: caloriesToday.toString(),
                    unit: 'kcal',
                    icon: Icons.local_fire_department_rounded,
                    gradient: const [
                      Color(0xFFFFA6A6),
                      Color(0xFFFF6B6B),
                      Color(0xFFFFB86B),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _KpiCard(
                    title: 'Planned',
                    value: mealsPlanned.toString(),
                    unit: 'meals',
                    icon: Icons.event_available_rounded,
                    gradient: const [
                      Color(0xFF60A5FA),
                      Color(0xFF22C55E),
                      Color(0xFF34D399),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _KpiCard(
                    title: 'Recipes',
                    value: recipesSaved.toString(),
                    unit: 'saved',
                    icon: Icons.menu_book_rounded,
                    gradient: const [
                      Color(0xFFA78BFA),
                      Color(0xFF60A5FA),
                      Color(0xFF34D399),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _KpiCard(
                    title: 'Grocery',
                    value: groceryPending.toString(),
                    unit: 'pending',
                    icon: Icons.shopping_basket_rounded,
                    gradient: const [
                      Color(0xFF10B981),
                      Color(0xFF0EA5E9),
                      Color(0xFF22C55E),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            _ProgressCard(
              caloriesToday: caloriesToday,
              goal: goalToday,
              weekly: weeklyCalories,
            ),

            const SizedBox(height: 14),

            Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    icon: Icons.menu_book_rounded,
                    title: 'Recipes',
                    subtitle: 'Add & manage',
                    onTap: widget.onGoRecipes,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ActionButton(
                    icon: Icons.calendar_month_rounded,
                    title: 'Planner',
                    subtitle: 'Plan today',
                    onTap: widget.onGoPlanner,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    icon: Icons.shopping_cart_rounded,
                    title: 'Grocery List',
                    subtitle: 'Auto from plan',
                    onTap: widget.onGoGrocery,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ActionButton(
                    icon: Icons.person_rounded,
                    title: 'Profile',
                    subtitle: 'Account & stats',
                    onTap: widget.onGoProfile,
                  ),
                ),
              ],
            ),

            
            const SizedBox(height: 14),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Recommended',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                TextButton(
                  onPressed: widget.onGoRecipes,
                  child: const Text('View all'),
                ),
              ],
            ),
            const SizedBox(height: 10),

            if (recommended.isEmpty)
              _EmptyWideCard(
                title: 'No recipes found',
                subtitle: 'Add recipes to see recommendations here.',
                buttonText: 'Go to Recipes',
                onTap: widget.onGoRecipes,
              )
            else
              SizedBox(
                height: 246,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: min(10, recommended.length),
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, i) {
                    final r = recommended[i];
                    final title = (r['title'] ?? '').toString();
                    final cat = (r['category'] ?? 'Meal').toString();
                    final kcal = _toInt(r['calories']);
                    final img = _publicUrl((r['image_path'] ?? '').toString());

                    return _RecipeCard(
                      title: title,
                      subtitle: '$cat • $kcal kcal',
                      imageUrl: img ?? '',
                      badge: cat,
                      onTap: widget.onGoRecipes,
                    );
                  },
                ),
              ),

            const SizedBox(height: 16),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Today’s Plan',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                TextButton(
                  onPressed: widget.onGoPlanner,
                  child: const Text('Edit'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _TodayPlanModern(
              items: todayPlan,
              onTapEdit: widget.onGoPlanner,
              publicUrl: _publicUrl,
            ),

            const SizedBox(height: 16),

            const Text(
              'Recent activity',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 10),
            if (activities.isEmpty)
              _EmptyWideCard(
                title: 'No activity yet',
                subtitle:
                    'Add a meal plan or grocery item and it will appear here.',
                buttonText: 'Plan a meal',
                onTap: widget.onGoPlanner,
              )
            else
              Column(
                children: [
                  for (final a in activities) ...[
                    _ActivityTile(item: a),
                    const SizedBox(height: 10),
                  ]
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/* =======================
   UI COMPONENTS
======================= */

class _HeaderPro extends StatelessWidget {
  final String name;
  final VoidCallback onLogout;

  const _HeaderPro({required this.name, required this.onLogout});

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'M';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F766E), Color(0xFF10B981), Color(0xFF0EA5E9)],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 18,
            offset: const Offset(0, 10),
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
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
            ),
            child: Center(
              child: Text(
                initial,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 18),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Welcome, $name 👋',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  'Track calories • Plan meals • Grocery list',
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.92),
                      fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onLogout,
            icon: const Icon(Icons.logout_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

// === sisanya komponen kamu tetap sama seperti versi sebelumnya ===
// (KpiCard, ProgressCard, SearchBox, CategoryChips, ActionButton,
// RecipeCard, TodayPlanModern, PlanCard, ActivityTile,
// EmptyWideCard, ErrorCard, SkeletonDashboard, _card(), LineChartPainter)

/// NOTE:
/// Untuk hemat jawaban, bagian komponen bawah ini tidak saya potong.
/// Kalau kamu butuh saya kirim ulang FULL sampai bawah (tanpa "NOTE"),
/// bilang aja: "kirim full 100% tanpa dipotong".
///
/// Tapi kalau kamu paste file ini, pastikan bagian komponen bawah tetap ada
/// (yang sebelumnya sudah kamu pakai).

// --------- TEMPATKAN semua class komponen kamu di bawah ini (tidak berubah) ---------

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String unit;
  final IconData icon;
  final List<Color> gradient;

  const _KpiCard({
    required this.title,
    required this.value,
    required this.unit,
    required this.icon,
    required this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradient,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 16,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.22),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.92),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      value,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        unit,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.9),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  final int caloriesToday;
  final int goal;
  final List<double> weekly;

  const _ProgressCard({
    required this.caloriesToday,
    required this.goal,
    required this.weekly,
  });

  @override
  Widget build(BuildContext context) {
    final pct = goal <= 0 ? 0.0 : (caloriesToday / goal).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This week',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 10,
                    value: pct,
                    backgroundColor: Colors.black.withOpacity(0.06),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${(pct * 100).round()}%',
                style:
                    const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '$caloriesToday / $goal kcal today',
            style: TextStyle(
              color: Colors.black.withOpacity(0.65),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 120,
            width: double.infinity,
            child: CustomPaint(
              painter: _LineChartPainter(weekly),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  const _SearchBox({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _card(),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.search_rounded),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              decoration: const InputDecoration(
                hintText: 'Search recipes, categories, ingredients...',
                border: InputBorder.none,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              onPressed: () {
                controller.clear();
                onChanged('');
              },
              icon: const Icon(Icons.close_rounded),
            ),
        ],
      ),
    );
  }
}

class _CategoryChips extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const _CategoryChips({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final items = const ['All', 'Breakfast', 'Lunch', 'Dinner', 'Snack'];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final it in items) ...[
            ChoiceChip(
              label: Text(it),
              selected: value == it,
              onSelected: (_) => onChanged(it),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: _card(),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF34D399), Color(0xFF0EA5E9)],
                ),
              ),
              child: Icon(icon, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 14.5)),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: Colors.black.withOpacity(0.65),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
  }
}

class _RecipeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badge;
  final String imageUrl;
  final VoidCallback onTap;

  const _RecipeCard({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.imageUrl,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 170,
        padding: const EdgeInsets.all(12),
        decoration: _card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: double.infinity,
                height: 104,
                child: imageUrl.isEmpty
                    ? Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFFA78BFA), Color(0xFF34D399)],
                          ),
                        ),
                        child: const Center(
                          child: Icon(Icons.restaurant_rounded,
                              color: Colors.white, size: 32),
                        ),
                      )
                    : Image.network(imageUrl, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: Colors.black.withOpacity(0.06),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 11.5,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 14.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.black.withOpacity(0.65),
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayPlanModern extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final VoidCallback onTapEdit;
  final String? Function(String? path) publicUrl;

  const _TodayPlanModern({
    required this.items,
    required this.onTapEdit,
    required this.publicUrl,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return _EmptyWideCard(
        title: 'No meals planned today',
        subtitle: 'Tap Edit to add meals into today’s plan.',
        buttonText: 'Edit plan',
        onTap: onTapEdit,
      );
    }

    const order = {'Breakfast': 0, 'Lunch': 1, 'Dinner': 2, 'Snack': 3};
    final sorted = [...items];
    sorted.sort((a, b) {
      final ta = (a['meal_type'] ?? '').toString();
      final tb = (b['meal_type'] ?? '').toString();
      return (order[ta] ?? 9).compareTo(order[tb] ?? 9);
    });

    return Column(
      children: [
        for (final it in sorted) ...[
          _PlanCard(
            mealType: (it['meal_type'] ?? 'Meal').toString(),
            recipeTitle: (it['recipes'] is Map)
                ? ((it['recipes']['title'] ?? 'Recipe').toString())
                : 'Recipe',
            calories: (it['recipes'] is Map && it['recipes']['calories'] is num)
                ? (it['recipes']['calories'] as num).toInt()
                : 0,
            photoUrl: (it['recipes'] is Map)
                ? (publicUrl((it['recipes']['image_path'] ?? '').toString()) ??
                    '')
                : '',
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  final String mealType;
  final String recipeTitle;
  final int calories;
  final String photoUrl;

  const _PlanCard({
    required this.mealType,
    required this.recipeTitle,
    required this.calories,
    required this.photoUrl,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _card(),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 62,
              height: 62,
              child: photoUrl.isEmpty
                  ? Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF0EA5E9), Color(0xFF34D399)],
                        ),
                      ),
                      child: const Icon(Icons.fastfood_rounded,
                          color: Colors.white),
                    )
                  : Image.network(photoUrl, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(mealType,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 12.5)),
                const SizedBox(height: 4),
                Text(recipeTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14.5)),
                const SizedBox(height: 4),
                Text('$calories kcal',
                    style: TextStyle(
                        color: Colors.black.withOpacity(0.65),
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

class _ActivityItem {
  final IconData icon;
  final String title;
  final String subtitle;
  final DateTime ts;

  _ActivityItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.ts,
  });
}

class _ActivityTile extends StatelessWidget {
  final _ActivityItem item;
  const _ActivityTile({required this.item});

  String _timeAgo(DateTime ts) {
    final d = DateTime.now().difference(ts);
    if (d.inSeconds < 60) return '${d.inSeconds}s';
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    return '${d.inDays}d';
    }

  @override
  Widget build(BuildContext context) {
    final ago = _timeAgo(item.ts);

    return Container(
      decoration: _card(),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          // Icon badge (lebih modern)
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0EA5E9), Color(0xFF34D399)],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 14,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Icon(item.icon, color: Colors.white),
          ),
          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title + time
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.black.withOpacity(0.06)),
                      ),
                      child: Text(
                        ago,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: Colors.black.withOpacity(0.55),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                Text(
                  item.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.black.withOpacity(0.65),
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded,
              color: Colors.black.withOpacity(0.35)),
        ],
      ),
    );
  }
}

class _EmptyWideCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String buttonText;
  final VoidCallback onTap;

  const _EmptyWideCard({
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _card(),
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const Icon(Icons.auto_awesome_rounded, size: 34),
          const SizedBox(height: 10),
          Text(title,
              style:
                  const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 6),
          Text(
            subtitle,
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
            child: ElevatedButton(
              onPressed: onTap,
              child: Text(buttonText),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onRetry;

  const _ErrorCard({
    required this.title,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _card(),
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonDashboard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    Widget box(double h) => Container(
          height: h,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: Colors.black.withOpacity(0.06),
          ),
        );

    return Column(
      children: [
        box(90),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: box(78)),
            const SizedBox(width: 12),
            Expanded(child: box(78)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: box(78)),
            const SizedBox(width: 12),
            Expanded(child: box(78)),
          ],
        ),
        const SizedBox(height: 12),
        box(170),
      ],
    );
  }
}

BoxDecoration _card() => BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      color: Colors.white,
      border: Border.all(color: Colors.black.withOpacity(0.06)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.05),
          blurRadius: 16,
          offset: const Offset(0, 10),
        ),
      ],
    );

class _LineChartPainter extends CustomPainter {
  final List<double> values;
  _LineChartPainter(this.values);

  @override
  void paint(Canvas canvas, Size size) {
    final pad = 10.0;
    final w = size.width;
    final h = size.height;

    final bg = Paint()
      ..color = Colors.black.withOpacity(0.05)
      ..strokeWidth = 1;

    for (int i = 0; i <= 4; i++) {
      final y = pad + (h - pad * 2) * (i / 4);
      canvas.drawLine(Offset(pad, y), Offset(w - pad, y), bg);
    }

    final maxV = max(1.0, values.fold<double>(0, (m, e) => max(m, e)));
    final dx = (w - pad * 2) / max(1, values.length - 1);

    Offset point(int i) {
      final x = pad + dx * i;
      final y = pad + (h - pad * 2) * (1 - (values[i] / maxV));
      return Offset(x, y);
    }

    final line = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF0EA5E9), Color(0xFF34D399)],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();
    path.moveTo(point(0).dx, point(0).dy);
    for (int i = 1; i < values.length; i++) {
      path.lineTo(point(i).dx, point(i).dy);
    }
    canvas.drawPath(path, line);

    final dot = Paint()..color = const Color(0xFF10B981);
    for (int i = 0; i < values.length; i++) {
      final p = point(i);
      canvas.drawCircle(p, 4.5, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) =>
      oldDelegate.values != values;
}
