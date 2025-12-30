import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class ProfileVM {
  final String userId; // dipakai query, tidak ditampilkan
  final String email;
  final String fullName;
  final String? avatarUrl;

  final int dailyCalorieGoal;
  final int waterGoalMl;

  // ringkasan otomatis
  final int caloriesPlannedToday;
  final int mealsPlannedToday;

  final int mealsPlannedWeek;
  final int caloriesPlannedWeek;

  final int recipesSaved;
  final int groceryPending;

  const ProfileVM({
    required this.userId,
    required this.email,
    required this.fullName,
    required this.avatarUrl,
    required this.dailyCalorieGoal,
    required this.waterGoalMl,
    required this.caloriesPlannedToday,
    required this.mealsPlannedToday,
    required this.mealsPlannedWeek,
    required this.caloriesPlannedWeek,
    required this.recipesSaved,
    required this.groceryPending,
  });
}

class ProfileRepo {
  final supa = Supabase.instance.client;

  String _d(DateTime dt) => DateTime(dt.year, dt.month, dt.day)
      .toIso8601String()
      .substring(0, 10);

  DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _startOfWeek(DateTime d) {
    final x = _dayOnly(d);
    return x.subtract(Duration(days: x.weekday - 1)); // Monday start
  }

  int _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse((v ?? '').toString()) ?? 0;
  }

  bool _looksLikeMissingTable(dynamic e) {
    final s = e.toString().toLowerCase();
    return s.contains('could not find the table') ||
        s.contains('pgrst205') ||
        s.contains('schema cache') ||
        s.contains('relation') && s.contains('does not exist');
  }

  // ===== Recipes calories mapper (fallback kalau join belum kebaca) =====
  Future<Map<String, int>> _fetchRecipeCaloriesByIds(List<dynamic> ids) async {
    if (ids.isEmpty) return {};
    try {
      final rows = await supa
          .from('recipes')
          .select('id, calories')
          .inFilter('id', ids);

      final map = <String, int>{};
      for (final r in (rows as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final id = (m['id'] ?? '').toString();
        if (id.isEmpty) continue;
        map[id] = _toInt(m['calories']);
      }
      return map;
    } catch (_) {
      return {};
    }
  }

  // ===== planner meals today/week rows =====
  Future<List<Map<String, dynamic>>> _plannerMealsToday(String userId) async {
    final today = _d(DateTime.now());
    final rows = await supa
        .from('planner_meals')
        .select('id, date, calories, recipe_id')
        .eq('user_id', userId)
        .eq('date', today);

    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> _plannerMealsWeek(String userId) async {
    final now = _dayOnly(DateTime.now());
    final start = _startOfWeek(now);
    final endExclusive = start.add(const Duration(days: 7));
    final rows = await supa
        .from('planner_meals')
        .select('id, date, calories, recipe_id')
        .eq('user_id', userId)
        .gte('date', _d(start))
        .lt('date', _d(endExclusive));

    return (rows as List).cast<Map<String, dynamic>>();
  }

  // ===== count saved recipes (robust: coba saved_recipes dulu, fallback recipes) =====
  Future<int> _countRecipesSaved(String userId) async {
    // 1) saved_recipes
    try {
      final rows =
          await supa.from('saved_recipes').select('id').eq('user_id', userId);
      return (rows as List).length;
    } catch (e) {
      if (!_looksLikeMissingTable(e)) rethrow;
    }

    // 2) fallback: recipes milik user
    try {
      final rows =
          await supa.from('recipes').select('id').eq('user_id', userId);
      return (rows as List).length;
    } catch (e) {
      if (!_looksLikeMissingTable(e)) rethrow;
    }

    return 0;
  }

  // ===== count grocery pending (robust: done / is_checked) =====
  Future<int> _countGroceryPending(String userId) async {
    // 1) done
    try {
      final rows = await supa
          .from('grocery_items')
          .select('id, done')
          .eq('user_id', userId);
      final list = (rows as List).cast<Map<String, dynamic>>();
      return list.where((e) => (e['done'] ?? false) != true).length;
    } catch (e) {
      if (!_looksLikeMissingTable(e)) rethrow;
    }

    // 2) is_checked
    try {
      final rows = await supa
          .from('grocery_items')
          .select('id, is_checked')
          .eq('user_id', userId);
      final list = (rows as List).cast<Map<String, dynamic>>();
      return list.where((e) => (e['is_checked'] ?? false) != true).length;
    } catch (e) {
      if (!_looksLikeMissingTable(e)) rethrow;
    }

    return 0;
  }

  // ===== profile data =====
  Future<Map<String, dynamic>> _getProfileRow(String userId) async {
    try {
      final res = await supa
          .from('profiles')
          .select('id, full_name, avatar_url, daily_calorie_goal, water_goal_ml')
          .eq('id', userId)
          .maybeSingle();
      return res ?? {};
    } catch (e) {
      if (_looksLikeMissingTable(e)) return {};
      rethrow;
    }
  }

  Future<void> upsertProfile({
    required String userId,
    required String fullName,
    required int dailyCalorieGoal,
    required int waterGoalMl,
    String? avatarUrl,
  }) async {
    await supa.from('profiles').upsert({
      'id': userId,
      'full_name': fullName,
      'daily_calorie_goal': dailyCalorieGoal,
      'water_goal_ml': waterGoalMl,
      'avatar_url': (avatarUrl ?? '').trim().isEmpty ? null : avatarUrl,
    });
  }

  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String ext,
  }) async {
    final bucket = supa.storage.from('avatars');
    final safeExt = ext.toLowerCase().replaceAll('.', '');
    final filename = 'avatar_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
    final path = '$userId/$filename';

    await bucket.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(
        upsert: true,
        contentType: safeExt == 'png' ? 'image/png' : 'image/jpeg',
      ),
    );

    return bucket.getPublicUrl(path);
  }

  // ===== MAIN LOAD =====
  Future<ProfileVM> load() async {
    final user = supa.auth.currentUser;
    if (user == null) throw Exception('Not logged in');

    final profile = await _getProfileRow(user.id);

    final fullName = (profile['full_name'] ??
            user.userMetadata?['full_name'] ??
            user.email?.split('@').first ??
            'User')
        .toString()
        .trim();

    final avatarUrl = (profile['avatar_url'] as String?)?.trim();
    final goal = _toInt(profile['daily_calorie_goal'] ?? 2000);
    final water = _toInt(profile['water_goal_ml'] ?? 2000);

    // planner rows
    final todayRows = await _plannerMealsToday(user.id);
    final weekRows = await _plannerMealsWeek(user.id);

    // ambil recipe_id untuk fallback calories
    final todayRecipeIds = todayRows
        .map((e) => e['recipe_id'])
        .where((x) => x != null && x.toString().isNotEmpty)
        .toList();

    final weekRecipeIds = weekRows
        .map((e) => e['recipe_id'])
        .where((x) => x != null && x.toString().isNotEmpty)
        .toList();

    // fallback map calories dari recipes.id -> recipes.calories
    final mapToday = await _fetchRecipeCaloriesByIds(todayRecipeIds);
    final mapWeek = await _fetchRecipeCaloriesByIds(weekRecipeIds);

    int rowCalories(Map<String, dynamic> row, Map<String, int> map) {
      final c = _toInt(row['calories']);
      if (c > 0) return c;

      final rid = (row['recipe_id'] ?? '').toString();
      if (rid.isNotEmpty && map.containsKey(rid)) {
        final rc = map[rid] ?? 0;
        if (rc > 0) return rc;
      }
      return 0;
    }

    final caloriesToday =
        todayRows.fold<int>(0, (s, r) => s + rowCalories(r, mapToday));
    final caloriesWeek =
        weekRows.fold<int>(0, (s, r) => s + rowCalories(r, mapWeek));

    final recipesSaved = await _countRecipesSaved(user.id);
    final groceryPending = await _countGroceryPending(user.id);

    return ProfileVM(
      userId: user.id,
      email: user.email ?? '-',
      fullName: fullName.isEmpty ? 'User' : fullName,
      avatarUrl: (avatarUrl != null && avatarUrl.isNotEmpty) ? avatarUrl : null,
      dailyCalorieGoal: goal <= 0 ? 2000 : goal,
      waterGoalMl: water <= 0 ? 2000 : water,
      caloriesPlannedToday: caloriesToday,
      mealsPlannedToday: todayRows.length,
      mealsPlannedWeek: weekRows.length,
      caloriesPlannedWeek: caloriesWeek,
      recipesSaved: recipesSaved,
      groceryPending: groceryPending,
    );
  }
}

class _ProfilePageState extends State<ProfilePage> with WidgetsBindingObserver {
  final repo = ProfileRepo();
  final _picker = ImagePicker();

  late Future<ProfileVM> _future;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _future = repo.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _reload() {
    setState(() {
      _future = repo.load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reload();
    }
  }

  Future<void> _logout() async {
    await Supabase.instance.client.auth.signOut();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Berhasil logout.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickAndUploadAvatar(ProfileVM vm) async {
    try {
      final x = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1080,
      );
      if (x == null) return;

      final bytes = await x.readAsBytes();
      final ext = (x.name.contains('.')) ? x.name.split('.').last : 'jpg';

      final url = await repo.uploadAvatar(
        userId: vm.userId,
        bytes: bytes,
        ext: ext,
      );

      await repo.upsertProfile(
        userId: vm.userId,
        fullName: vm.fullName,
        dailyCalorieGoal: vm.dailyCalorieGoal,
        waterGoalMl: vm.waterGoalMl,
        avatarUrl: url,
      );

      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Foto profil diperbarui.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal upload foto: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showEditProfile(ProfileVM vm) async {
    final nameC = TextEditingController(text: vm.fullName);
    final goalC = TextEditingController(text: vm.dailyCalorieGoal.toString());
    final waterC = TextEditingController(text: vm.waterGoalMl.toString());

    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditSheet(
        title: 'Edit profil',
        children: [
          _Field(label: 'Nama lengkap', controller: nameC),
          _Field(
            label: 'Target kalori harian (kcal)',
            controller: goalC,
            keyboardType: TextInputType.number,
          ),
          _Field(
            label: 'Target air (ml)',
            controller: waterC,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 6),
          Text(
            'Tip: Tap foto untuk ganti avatar.',
            style: TextStyle(
              color: Colors.black.withOpacity(0.55),
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );

    if (res != true) return;

    await repo.upsertProfile(
      userId: vm.userId,
      fullName: nameC.text.trim().isEmpty ? vm.fullName : nameC.text.trim(),
      dailyCalorieGoal: int.tryParse(goalC.text.trim()) ?? vm.dailyCalorieGoal,
      waterGoalMl: int.tryParse(waterC.text.trim()) ?? vm.waterGoalMl,
      avatarUrl: vm.avatarUrl,
    );

    if (!mounted) return;
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const _SoftBackground(),
        SafeArea(
          child: FutureBuilder<ProfileVM>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError || snap.data == null) {
                return Center(child: Text('Gagal memuat profil: ${snap.error}'));
              }

              final vm = snap.data!;
              final progress = (vm.dailyCalorieGoal <= 0)
                  ? 0.0
                  : (vm.caloriesPlannedToday / vm.dailyCalorieGoal)
                      .clamp(0.0, 1.0);

              final leftToday = (vm.dailyCalorieGoal - vm.caloriesPlannedToday);
              final leftText = leftToday >= 0 ? '$leftToday' : '0';

              return RefreshIndicator(
                onRefresh: () async {
                  _reload();
                  await _future;
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
                  children: [
                    _TopBar(
                      title: 'Profil',
                      onLogout: _logout,
                      onRefresh: _reload,
                    ),
                    const SizedBox(height: 12),

                    // ✅ HERO CARD: foto + tombol edit (tidak dihilangkan)
                    _ProfileHero(
                      vm: vm,
                      progress: progress,
                      onEdit: () => _showEditProfile(vm),
                      onPickPhoto: () => _pickAndUploadAvatar(vm),
                    ),

                    const SizedBox(height: 14),

                    _SectionTitle(
                      title: 'Ringkasan',
                      subtitle: 'Otomatis dari data planner & grocery kamu',
                    ),
                    const SizedBox(height: 10),

                    Row(
                      children: [
                        Expanded(
                          child: _StatCard(
                            title: 'Today',
                            value: '${vm.caloriesPlannedToday}',
                            unit: 'kcal',
                            icon: Icons.local_fire_department_rounded,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFFF6A6A), Color(0xFFFFC371)],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _StatCard(
                            title: 'Planned',
                            value: '${vm.mealsPlannedToday}',
                            unit: 'meals',
                            icon: Icons.event_available_rounded,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF10B981), Color(0xFF0EA5E9)],
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: _StatCard(
                            title: 'Recipes',
                            value: '${vm.recipesSaved}',
                            unit: 'saved',
                            icon: Icons.bookmark_added_rounded,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF60A5FA), Color(0xFFA78BFA)],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _StatCard(
                            title: 'Grocery',
                            value: '${vm.groceryPending}',
                            unit: 'pending',
                            icon: Icons.shopping_basket_rounded,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF22C55E), Color(0xFF06B6D4)],
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    _SectionTitle(
                      title: 'Minggu ini',
                      subtitle: 'Total dari meal plan minggu berjalan',
                    ),
                    const SizedBox(height: 10),

                    _GlassCard(
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              color: Colors.black.withOpacity(0.06),
                            ),
                            child: const Icon(Icons.calendar_month_rounded),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Weekly planned calories',
                                  style: TextStyle(fontWeight: FontWeight.w900),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${vm.caloriesPlannedWeek} kcal • ${vm.mealsPlannedWeek} meals',
                                  style: TextStyle(
                                    color: Colors.black.withOpacity(0.60),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    _SectionTitle(
                      title: 'Target',
                      subtitle: 'Progress & sisa target hari ini',
                    ),
                    const SizedBox(height: 10),

                    _GlassCard(
                      child: Column(
                        children: [
                          _RowInfo(
                            icon: Icons.flag_rounded,
                            title: 'Target kalori harian',
                            value: '${vm.dailyCalorieGoal} kcal',
                          ),
                          const SizedBox(height: 10),
                          _RowInfo(
                            icon: Icons.track_changes_rounded,
                            title: 'Sisa target hari ini',
                            value: '$leftText kcal',
                          ),
                          const SizedBox(height: 10),
                          _RowInfo(
                            icon: Icons.water_drop_rounded,
                            title: 'Target air',
                            value: '${vm.waterGoalMl} ml',
                          ),
                        ],
                      ),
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
}

// ===============================
// UI widgets (premium, no chart)
// ===============================
class _SoftBackground extends StatelessWidget {
  const _SoftBackground();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF6F8FB), Color(0xFFF2F7FF)],
          ),
        ),
        child: Stack(
          children: const [
            Positioned(
              top: -70,
              left: -40,
              child: _GlowBlob(
                size: 210,
                colors: [Color(0xFF10B981), Color(0xFF0EA5E9)],
              ),
            ),
            Positioned(
              top: 120,
              right: -60,
              child: _GlowBlob(
                size: 230,
                colors: [Color(0xFFA78BFA), Color(0xFF60A5FA)],
              ),
            ),
            Positioned(
              bottom: -80,
              left: 40,
              child: _GlowBlob(
                size: 240,
                colors: [Color(0xFFFFC371), Color(0xFFFB7185)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlowBlob extends StatelessWidget {
  final double size;
  final List<Color> colors;
  const _GlowBlob({required this.size, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: 0.14,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final VoidCallback onLogout;
  final VoidCallback onRefresh;

  const _TopBar({
    required this.title,
    required this.onLogout,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        const Spacer(),
        PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'refresh') onRefresh();
            if (v == 'logout') onLogout();
          },
          itemBuilder: (ctx) => const [
            PopupMenuItem(
              value: 'refresh',
              child: Row(
                children: [
                  Icon(Icons.refresh_rounded),
                  SizedBox(width: 10),
                  Text('Refresh'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'logout',
              child: Row(
                children: [
                  Icon(Icons.logout_rounded),
                  SizedBox(width: 10),
                  Text('Logout'),
                ],
              ),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.85),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black.withOpacity(0.06)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 10),
                )
              ],
            ),
            child: const Icon(Icons.more_horiz_rounded),
          ),
        ),
      ],
    );
  }
}

class _ProfileHero extends StatelessWidget {
  final ProfileVM vm;
  final double progress;
  final VoidCallback onEdit;
  final VoidCallback onPickPhoto;

  const _ProfileHero({
    required this.vm,
    required this.progress,
    required this.onEdit,
    required this.onPickPhoto,
  });

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final ring = (progress * 100).toInt();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F766E), Color(0xFF10B981), Color(0xFF0EA5E9)],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.16),
            blurRadius: 26,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: onPickPhoto,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 64,
                    height: 64,
                    color: Colors.white.withOpacity(0.18),
                    child: vm.avatarUrl == null
                        ? Center(
                            child: Text(
                              _initials(vm.fullName),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                              ),
                            ),
                          )
                        : Image.network(vm.avatarUrl!, fit: BoxFit.cover),
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.black.withOpacity(0.08)),
                    ),
                    child: const Icon(Icons.camera_alt_rounded, size: 16),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vm.fullName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  vm.email,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.9),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        backgroundColor: Colors.white.withOpacity(0.18),
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '$ring%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Hari ini: ${vm.caloriesPlannedToday}/${vm.dailyCalorieGoal} kcal',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.92),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _HeroButton(icon: Icons.edit_rounded, onTap: onEdit),
        ],
      ),
    );
  }
}

class _HeroButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _HeroButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.18),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.20)),
        ),
        child: Icon(icon, color: Colors.white),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _SectionTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(
            color: Colors.black.withOpacity(0.55),
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _GlassCard extends StatelessWidget {
  final Widget child;
  const _GlassCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.black.withOpacity(0.06)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.06),
                blurRadius: 18,
                offset: const Offset(0, 10),
              )
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final String unit;
  final IconData icon;
  final Gradient gradient;

  const _StatCard({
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
        gradient: gradient,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.10),
            blurRadius: 18,
            offset: const Offset(0, 10),
          )
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.22),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.22)),
            ),
            child: Icon(icon, color: Colors.white),
          ),
          const SizedBox(width: 12),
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
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        unit,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.92),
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

class _RowInfo extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  const _RowInfo({required this.icon, required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: Colors.black.withOpacity(0.06),
          ),
          child: Icon(icon),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: Colors.black.withOpacity(0.55),
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EditSheet extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _EditSheet({required this.title, required this.children});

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
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text('Simpan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  const _Field({required this.label, required this.controller, this.keyboardType});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.black.withOpacity(0.55),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            keyboardType: keyboardType,
            decoration: const InputDecoration(border: InputBorder.none),
          ),
        ],
      ),
    );
  }
}
