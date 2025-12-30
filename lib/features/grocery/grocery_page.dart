import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GroceryPage extends StatefulWidget {
  const GroceryPage({super.key});

  @override
  State<GroceryPage> createState() => _GroceryPageState();
}

class _GroceryPageState extends State<GroceryPage> {
  static const String _table = 'grocery_items';

  // bucket kamu (sesuai screenshot kamu)
  static const String _bucket = 'recipe-image';

  final _client = Supabase.instance.client;
  final _picker = ImagePicker();
  final _searchC = TextEditingController();

  // UI state
  String _filter = 'All';
  bool _onlyRemaining = false;

  bool _loading = true;
  String? _error;

  // auto-detect kolom category ada/tidak
  bool _hasCategoryColumn = true;

  // rupiah
  final NumberFormat _idr =
      NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  String _fmtIdr(num v) => _idr.format(v);

  List<GroceryItem> _items = [];

  List<String> get _filterChips {
    if (!_hasCategoryColumn) return const ['All'];
    return const [
      'All',
      'Grains',
      'Produce',
      'Protein',
      'Dairy',
      'Spices',
      'Pantry',
      'Snack',
      'Already Have',
      'Other',
    ];
  }

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  @override
  void dispose() {
    _searchC.dispose();
    super.dispose();
  }

  User? get _user => _client.auth.currentUser;

  int get checkedCount => _items.where((e) => e.done).length;

  String? _publicUrl(String? storagePath) {
    if (storagePath == null || storagePath.trim().isEmpty) return null;
    try {
      return _client.storage.from(_bucket).getPublicUrl(storagePath.trim());
    } catch (_) {
      return null;
    }
  }

  bool _msgAboutMissingColumn(PostgrestException e, String columnName) {
    final m = e.message.toLowerCase();
    return m.contains("could not find the '$columnName' column") ||
        (m.contains('column') &&
            m.contains(columnName.toLowerCase()) &&
            m.contains('does not exist'));
  }

  Future<List<GroceryItem>> _fetchItems({required bool withCategory}) async {
    final u = _user;
    if (u == null) return [];

    final cols = <String>[
      'id',
      'user_id',
      'name',
      'qty',
      'unit',
      'done',
      'price',
      'photo_path',
      'created_at',
      if (withCategory) 'category',
    ].join(',');

    final res = await _client
        .from(_table)
        .select(cols)
        .eq('user_id', u.id)
        .order('created_at', ascending: false);

    return (res as List)
        .map((m) => GroceryItem.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  Future<void> _loadItems() async {
    final u = _user;
    if (u == null) {
      setState(() {
        _items = [];
        _loading = false;
        _error = 'Not logged in';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final list = await _fetchItems(withCategory: true);
      if (!mounted) return;
      setState(() {
        _hasCategoryColumn = true;
        _items = list;
        _loading = false;
      });
    } on PostgrestException catch (e) {
      if (_msgAboutMissingColumn(e, 'category')) {
        try {
          final list = await _fetchItems(withCategory: false);
          if (!mounted) return;
          setState(() {
            _hasCategoryColumn = false;
            _filter = 'All';
            _items = list;
            _loading = false;
            _error = null;
          });
          return;
        } catch (e2) {
          if (!mounted) return;
          setState(() {
            _loading = false;
            _error = 'DB error: $e2';
          });
          return;
        }
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'DB error: ${e.message}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Error: $e';
      });
    }
  }

  Future<String?> _uploadPhotoIfAny(Uint8List? bytes) async {
    if (bytes == null) return null;
    final u = _user;
    if (u == null) return null;

    final path = 'grocery/${u.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';

    await _client.storage.from(_bucket).uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(
            upsert: true,
            contentType: 'image/jpeg',
          ),
        );

    return path;
  }

  Future<void> _insertItem(GroceryDraft draft) async {
    final u = _user;
    if (u == null) return;

    try {
      final photoPath = await _uploadPhotoIfAny(draft.photoBytes);

      final basePayload = <String, dynamic>{
        'user_id': u.id,
        'name': draft.name.trim(),
        'qty': draft.qty,
        'unit': draft.unit.trim(),
        'done': false,
        'price': draft.price,
        'photo_path': photoPath,
      };

      Map<String, dynamic> inserted;
      try {
        final payload = {...basePayload};
        if (_hasCategoryColumn) payload['category'] = draft.category;
        inserted = await _client.from(_table).insert(payload).select().single();
      } on PostgrestException catch (e) {
        if (_hasCategoryColumn && _msgAboutMissingColumn(e, 'category')) {
          setState(() {
            _hasCategoryColumn = false;
            _filter = 'All';
          });
          inserted =
              await _client.from(_table).insert(basePayload).select().single();
        } else {
          rethrow;
        }
      }

      final item = GroceryItem.fromMap(inserted);

      if (!mounted) return;
      setState(() => _items.insert(0, item));

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Item saved ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on StorageException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal upload foto: ${e.message}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on PostgrestException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('DB error: ${e.message}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal simpan: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ===== EDIT / UPDATE =====
  Future<void> _openEditItemSheet(GroceryItem it) async {
    final draft = await showModalBottomSheet<GroceryDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _GroceryFormSheet(
        picker: _picker,
        enableCategory: _hasCategoryColumn,
        initial: it,
        initialPhotoUrl: _publicUrl(it.photoPath),
      ),
    );

    if (draft == null) return;
    await _updateItem(it, draft);
  }

  Future<void> _updateItem(GroceryItem old, GroceryDraft draft) async {
    final u = _user;
    if (u == null) return;

    try {
      final newPhotoPath = draft.photoBytes != null
          ? await _uploadPhotoIfAny(draft.photoBytes)
          : null;

      final basePayload = <String, dynamic>{
        'name': draft.name.trim(),
        'qty': draft.qty,
        'unit': draft.unit.trim(),
        'price': draft.price,
        if (newPhotoPath != null) 'photo_path': newPhotoPath,
      };

      try {
        final payload = {...basePayload};
        if (_hasCategoryColumn) payload['category'] = draft.category;
        await _client.from(_table).update(payload).eq('id', old.id);
      } on PostgrestException catch (e) {
        if (_hasCategoryColumn && _msgAboutMissingColumn(e, 'category')) {
          setState(() {
            _hasCategoryColumn = false;
            _filter = 'All';
          });
          await _client.from(_table).update(basePayload).eq('id', old.id);
        } else {
          rethrow;
        }
      }

      if (!mounted) return;
      setState(() {
        final idx = _items.indexWhere((x) => x.id == old.id);
        if (idx == -1) return;

        _items[idx] = old.copyWith(
          name: draft.name.trim(),
          qty: draft.qty,
          unit: draft.unit.trim(),
          category: _hasCategoryColumn ? draft.category : old.category,
          price: draft.price,
          photoPath: newPhotoPath ?? old.photoPath,
        );
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Item updated ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal update: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _toggle(GroceryItem it) async {
    try {
      final newVal = !it.done;
      await _client.from(_table).update({'done': newVal}).eq('id', it.id);

      if (!mounted) return;
      setState(() {
        final idx = _items.indexWhere((e) => e.id == it.id);
        if (idx != -1) _items[idx] = it.copyWith(done: newVal);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal update: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _delete(GroceryItem it) async {
    try {
      await _client.from(_table).delete().eq('id', it.id);
      if (!mounted) return;
      setState(() => _items.removeWhere((e) => e.id == it.id));

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Item deleted ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal hapus: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _clearChecked() async {
    final checked = _items.where((e) => e.done).toList();
    if (checked.isEmpty) return;

    try {
      final ids = checked.map((e) => e.id).toList();
      await _client.from(_table).delete().inFilter('id', ids);

      if (!mounted) return;
      setState(() => _items.removeWhere((e) => e.done));

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Checked items cleared ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal clear: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  List<GroceryItem> get _filteredItems {
    final q = _searchC.text.trim().toLowerCase();
    return _items.where((it) {
      final matchFilter = (_filter == 'All') ? true : it.category == _filter;
      final matchRemaining = _onlyRemaining ? !it.done : true;

      final matchSearch = q.isEmpty
          ? true
          : it.name.toLowerCase().contains(q) ||
              it.unit.toLowerCase().contains(q) ||
              it.category.toLowerCase().contains(q);

      return matchFilter && matchRemaining && matchSearch;
    }).toList();
  }

  Map<String, List<GroceryItem>> _groupByCategory(List<GroceryItem> list) {
    final map = <String, List<GroceryItem>>{};
    for (final it in list) {
      final key = (_hasCategoryColumn ? it.category : 'Items');
      map.putIfAbsent(key, () => []);
      map[key]!.add(it);
    }

    const priority = {
      'Grains': 0,
      'Produce': 1,
      'Protein': 2,
      'Dairy': 3,
      'Spices': 4,
      'Pantry': 5,
      'Snack': 6,
      'Other': 7,
      'Already Have': 99,
      'Items': 0,
    };

    final entries = map.entries.toList()
      ..sort((a, b) {
        final pa = priority[a.key] ?? 50;
        final pb = priority[b.key] ?? 50;
        return pa.compareTo(pb);
      });

    return {for (final e in entries) e.key: e.value};
  }

  double _estimateTotal() {
    final list = _items.where((e) => !e.done).toList();
    double total = 0;
    for (final it in list) {
      final qty = it.qty <= 0 ? 1 : it.qty;
      total += (it.price ?? 0) * qty;
    }
    return total;
  }

  Future<Uint8List> _buildPdfBytes(List<GroceryItem> list) async {
    final doc = pw.Document();
    final total = _estimateTotal();

    doc.addPage(
      pw.MultiPage(
        build: (context) => [
          pw.Text(
            'MealMate • Grocery List',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
              'Generated: ${DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now())}'),
          pw.SizedBox(height: 14),
          pw.Table.fromTextArray(
            headers: ['Item', 'Qty', 'Unit', 'Price', 'Subtotal'],
            data: list.map((it) {
              final qty = it.qty <= 0 ? 1 : it.qty;
              final price = (it.price ?? 0);
              final sub = price * qty;
              return [
                it.name,
                qty.toStringAsFixed(qty % 1 == 0 ? 0 : 1),
                it.unit,
                _fmtIdr(price),
                _fmtIdr(sub),
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 10),
            cellAlignment: pw.Alignment.centerLeft,
          ),
          pw.SizedBox(height: 12),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Total: ${_fmtIdr(total)}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  Future<void> _saveToPdf() async {
    final list = _filteredItems;
    final bytes = await _buildPdfBytes(list);
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  Future<void> _openAddItemSheet() async {
    final draft = await showModalBottomSheet<GroceryDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _GroceryFormSheet(
        picker: _picker,
        enableCategory: _hasCategoryColumn,
      ),
    );

    if (draft == null) return;
    await _insertItem(draft);
  }

  Future<void> _confirmDelete(GroceryItem it) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Hapus item?'),
        content: Text('Hapus "${it.name}" dari grocery list?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _delete(it);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredItems;
    final grouped = _groupByCategory(filtered);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.warning_rounded, size: 42),
                          const SizedBox(height: 10),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: _loadItems,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                          child: _TopCard(
                            checked: checkedCount,
                            total: _items.length,
                            totalPrice: _estimateTotal(),
                            onPdf: _saveToPdf,
                            onClearChecked: _clearChecked,
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: _SearchBar(
                            controller: _searchC,
                            onChanged: (_) => setState(() {}),
                            onlyRemaining: _onlyRemaining,
                            onToggleRemaining: (v) =>
                                setState(() => _onlyRemaining = v),
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 44,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            scrollDirection: Axis.horizontal,
                            itemCount: _filterChips.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, i) {
                              final c = _filterChips[i];
                              final selected = _filter == c;
                              return ChoiceChip(
                                selected: selected,
                                label: Text(c),
                                onSelected: (_) => setState(() => _filter = c),
                              );
                            },
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      if (filtered.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.shopping_cart_outlined,
                                      size: 48),
                                  const SizedBox(height: 10),
                                  const Text(
                                    'No items found',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Add your first item and it will appear here.',
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    onPressed: _openAddItemSheet,
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('Add item'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final key = grouped.keys.elementAt(index);
                              final list = grouped[key]!;
                              return Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 6, 16, 8),
                                child: _CategorySection(
                                  title: key,
                                  items: list,
                                  publicUrl: _publicUrl,
                                  fmtIdr: _fmtIdr,
                                  onToggle: _toggle,
                                  onDelete: _confirmDelete,
                                  onEdit: _openEditItemSheet,
                                ),
                              );
                            },
                            childCount: grouped.length,
                          ),
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 90)),
                    ],
                  ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddItemSheet,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
    );
  }
}

/* =======================
   UI COMPONENTS
======================= */

class _TopCard extends StatelessWidget {
  final int checked;
  final int total;
  final double totalPrice;
  final VoidCallback onPdf;
  final VoidCallback onClearChecked;

  const _TopCard({
    required this.checked,
    required this.total,
    required this.totalPrice,
    required this.onPdf,
    required this.onClearChecked,
  });

  @override
  Widget build(BuildContext context) {
    final idr =
        NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFF0EA5A5), Color(0xFF0F766E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Grocery List 🛒',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$checked checked • $total items',
            style: const TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Pill(
                  icon: Icons.payments_rounded,
                  title: 'Estimate',
                  value: idr.format(totalPrice),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Pill(
                  icon: Icons.check_circle_rounded,
                  title: 'Checked',
                  value: '$checked',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0F766E),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: onPdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  label: const Text('Save to PDF'),
                ),
              ),
              const SizedBox(width: 10),
              IconButton(
                onPressed: onClearChecked,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.14),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.all(12),
                ),
                icon: const Icon(Icons.delete_sweep_rounded),
                tooltip: 'Clear checked',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _Pill({required this.icon, required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.18)),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 2),
                Text(value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool onlyRemaining;
  final ValueChanged<bool> onToggleRemaining;

  const _SearchBar({
    required this.controller,
    required this.onChanged,
    required this.onlyRemaining,
    required this.onToggleRemaining,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextField(
          controller: controller,
          onChanged: onChanged,
          decoration: InputDecoration(
            hintText: 'Search items, category, unit...',
            prefixIcon: const Icon(Icons.search_rounded),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.filter_alt_rounded, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('Only remaining')),
                    Switch(
                      value: onlyRemaining,
                      onChanged: onToggleRemaining,
                    )
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CategorySection extends StatelessWidget {
  final String title;
  final List<GroceryItem> items;
  final String? Function(String? storagePath) publicUrl;
  final String Function(num v) fmtIdr;
  final Future<void> Function(GroceryItem it) onToggle;
  final Future<void> Function(GroceryItem it) onDelete;
  final Future<void> Function(GroceryItem it) onEdit;

  const _CategorySection({
    required this.title,
    required this.items,
    required this.publicUrl,
    required this.fmtIdr,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(
                color: Color(0x12000000),
                blurRadius: 10,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final it = items[i];
              final url = publicUrl(it.photoPath);

              return ListTile(
                leading: _Thumb(url: url),
                title: Text(
                  it.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${it.qty % 1 == 0 ? it.qty.toStringAsFixed(0) : it.qty.toStringAsFixed(1)} ${it.unit} • ${fmtIdr(it.price ?? 0)}',
                ),
                onTap: () => onEdit(it),

                // kanan: checkbox + menu edit/hapus
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: it.done,
                      onChanged: (_) => onToggle(it),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert_rounded),
                      onSelected: (v) {
                        if (v == 'edit') onEdit(it);
                        if (v == 'delete') onDelete(it);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Hapus')),
                      ],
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

class _Thumb extends StatelessWidget {
  final String? url;
  const _Thumb({required this.url});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 48,
        height: 48,
        color: const Color(0xFFF1F5F9),
        child: url == null
            ? const Icon(Icons.image_rounded, color: Color(0xFF94A3B8))
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.broken_image_rounded,
                  color: Color(0xFF94A3B8),
                ),
              ),
      ),
    );
  }
}

/* =======================
   FORM SHEET (ADD & EDIT)
======================= */

class _GroceryFormSheet extends StatefulWidget {
  final ImagePicker picker;
  final bool enableCategory;
  final GroceryItem? initial;
  final String? initialPhotoUrl;

  const _GroceryFormSheet({
    required this.picker,
    required this.enableCategory,
    this.initial,
    this.initialPhotoUrl,
  });

  @override
  State<_GroceryFormSheet> createState() => _GroceryFormSheetState();
}

class _GroceryFormSheetState extends State<_GroceryFormSheet> {
  final nameC = TextEditingController();
  final qtyC = TextEditingController(text: '1');
  final unitC = TextEditingController(text: 'pcs');
  final priceC = TextEditingController(text: '0');

  String category = 'Other';
  Uint8List? photoBytes;

  bool saving = false;

  @override
  void initState() {
    super.initState();
    final it = widget.initial;
    if (it != null) {
      nameC.text = it.name;
      qtyC.text = (it.qty % 1 == 0)
          ? it.qty.toStringAsFixed(0)
          : it.qty.toStringAsFixed(1);
      unitC.text = it.unit;
      priceC.text = (it.price ?? 0).toStringAsFixed(0);
      category = it.category;
    }
  }

  @override
  void dispose() {
    nameC.dispose();
    qtyC.dispose();
    unitC.dispose();
    priceC.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final x = await widget.picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (x == null) return;
    final bytes = await x.readAsBytes();
    if (!mounted) return;
    setState(() => photoBytes = bytes);
  }

  double _parseDouble(String s, {double fallback = 0}) {
    final v = double.tryParse(s.trim().replaceAll(',', '.'));
    return v ?? fallback;
  }

  @override
  Widget build(BuildContext context) {
    final padBottom = MediaQuery.of(context).viewInsets.bottom;
    final isEdit = widget.initial != null;

    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + padBottom),
      decoration: const BoxDecoration(color: Colors.transparent),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 20,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 5,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isEdit ? 'Edit item' : 'Add item',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  GestureDetector(
                    onTap: _pick,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 74,
                        height: 74,
                        color: const Color(0xFFF1F5F9),
                        child: photoBytes != null
                            ? Image.memory(photoBytes!, fit: BoxFit.cover)
                            : (widget.initialPhotoUrl != null
                                ? Image.network(
                                    widget.initialPhotoUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => const Icon(
                                      Icons.image_rounded,
                                      color: Color(0xFF64748B),
                                    ),
                                  )
                                : const Icon(
                                    Icons.add_a_photo_rounded,
                                    color: Color(0xFF64748B),
                                  )),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: nameC,
                      decoration: const InputDecoration(
                        labelText: 'Item name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyC,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Qty',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: unitC,
                      decoration: const InputDecoration(
                        labelText: 'Unit',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Price (Rp)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              if (widget.enableCategory)
                DropdownButtonFormField<String>(
                  value: category,
                  items: const [
                    'Grains',
                    'Produce',
                    'Protein',
                    'Dairy',
                    'Spices',
                    'Pantry',
                    'Snack',
                    'Already Have',
                    'Other',
                  ].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                  onChanged: (v) => setState(() => category = v ?? 'Other'),
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                  ),
                ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final name = nameC.text.trim();
                          if (name.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Name is required'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                            return;
                          }

                          setState(() => saving = true);

                          final draft = GroceryDraft(
                            name: name,
                            qty: _parseDouble(qtyC.text, fallback: 1),
                            unit: unitC.text.trim().isEmpty
                                ? 'pcs'
                                : unitC.text.trim(),
                            category: category,
                            price: _parseDouble(priceC.text, fallback: 0),
                            photoBytes: photoBytes,
                          );

                          if (!mounted) return;
                          Navigator.pop(context, draft);
                        },
                  child: Text(
                    saving
                        ? 'Saving...'
                        : (isEdit ? 'Update' : 'Save'),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (isEdit)
                Text(
                  'Tip: kalau tidak pilih foto baru, foto lama tetap dipakai.',
                  style: TextStyle(
                    color: Colors.black.withOpacity(0.55),
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/* =======================
   MODELS
======================= */

class GroceryDraft {
  final String name;
  final double qty;
  final String unit;
  final String category;
  final double price;
  final Uint8List? photoBytes;

  GroceryDraft({
    required this.name,
    required this.qty,
    required this.unit,
    required this.category,
    required this.price,
    required this.photoBytes,
  });
}

class GroceryItem {
  final String id;
  final String name;
  final double qty;
  final String unit;
  final String category;
  final bool done;
  final double? price;
  final String? photoPath;

  GroceryItem({
    required this.id,
    required this.name,
    required this.qty,
    required this.unit,
    required this.category,
    required this.done,
    required this.price,
    required this.photoPath,
  });

  GroceryItem copyWith({
    String? id,
    String? name,
    double? qty,
    String? unit,
    String? category,
    bool? done,
    double? price,
    String? photoPath,
  }) {
    return GroceryItem(
      id: id ?? this.id,
      name: name ?? this.name,
      qty: qty ?? this.qty,
      unit: unit ?? this.unit,
      category: category ?? this.category,
      done: done ?? this.done,
      price: price ?? this.price,
      photoPath: photoPath ?? this.photoPath,
    );
  }

  static double _toDouble(dynamic v, {double fallback = 0}) {
    if (v == null) return fallback;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fallback;
  }

  factory GroceryItem.fromMap(Map<String, dynamic> m) {
    return GroceryItem(
      id: (m['id'] ?? '').toString(),
      name: (m['name'] ?? '').toString(),
      qty: _toDouble(m['qty'], fallback: 1),
      unit: (m['unit'] ?? 'pcs').toString(),
      category: (m['category'] ?? 'Other').toString(),
      done: (m['done'] ?? false) == true,
      price: m.containsKey('price') ? _toDouble(m['price'], fallback: 0) : 0,
      photoPath: (m['photo_path'] as String?)?.toString(),
    );
  }
}
