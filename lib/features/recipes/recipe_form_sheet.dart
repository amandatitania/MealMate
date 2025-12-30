import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/recipe.dart';
import '../../core/models/ingredient.dart';

class RecipeFormSheet extends StatefulWidget {
  final Recipe? initial; // ✅ add ini
  final Future<void> Function(Recipe recipe) onSave; // ✅ async

  const RecipeFormSheet({
    super.key,
    required this.onSave,
    this.initial,
  });

  @override
  State<RecipeFormSheet> createState() => _RecipeFormSheetState();
}

class _RecipeFormSheetState extends State<RecipeFormSheet> {
  final titleC = TextEditingController();
  String category = 'Breakfast';
  final caloriesC = TextEditingController();
  final minutesC = TextEditingController();
  final servingsC = TextEditingController();

  // name|qty|unit per line
  final ingC = TextEditingController();
  final stepsC = TextEditingController();

  bool loading = false;

  XFile? pickedFile;
  Uint8List? pickedBytes;

  // ✅ foto lama dari Supabase storage path (imagePath)
  String? existingImagePath;

  SupabaseClient get _client => Supabase.instance.client;

  static const _bucketName = 'recipe-image';

  @override
  void initState() {
    super.initState();

    final r = widget.initial;
    if (r == null) {
      // default add
      caloriesC.text = '300';
      minutesC.text = '10';
      servingsC.text = '1';
      ingC.text = 'Egg|2|pcs\nSalt|1|pinch';
      stepsC.text = 'Prep ingredients\nCook on medium heat\nServe warm';
      category = 'Breakfast';
      existingImagePath = null;
    } else {
      // ✅ mode edit: isi semua dari data lama
      titleC.text = r.title;
      category = r.category;
      caloriesC.text = r.calories.toString();
      minutesC.text = r.minutes.toString();
      servingsC.text = r.servings.toString();

      existingImagePath = r.imagePath;

      // ingredients -> text format "name|qty|unit"
      ingC.text = r.ingredients
          .map((it) => '${it.name}|${_fmtQty(it.qty)}|${it.unit}')
          .join('\n');

      // steps -> per line
      stepsC.text = r.steps.join('\n');
    }
  }

  String _fmtQty(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(1);
  }

  @override
  void dispose() {
    titleC.dispose();
    caloriesC.dispose();
    minutesC.dispose();
    servingsC.dispose();
    ingC.dispose();
    stepsC.dispose();
    super.dispose();
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (file == null) return;

    final bytes = await file.readAsBytes();
    setState(() {
      pickedFile = file;
      pickedBytes = bytes;
    });
  }

  String _contentTypeFromExt(String ext) {
    switch (ext.toLowerCase()) {
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  Future<String?> _uploadImageIfAny() async {
    // kalau user tidak pilih foto baru -> pakai foto lama
    if (pickedFile == null || pickedBytes == null) return existingImagePath;

    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Not logged in');

    final ext = p.extension(pickedFile!.name).isEmpty ? '.jpg' : p.extension(pickedFile!.name);
    final fileName = '${DateTime.now().millisecondsSinceEpoch}$ext';
    final storagePath = '${user.id}/$fileName';

    await _client.storage.from(_bucketName).uploadBinary(
          storagePath,
          pickedBytes!,
          fileOptions: FileOptions(
            contentType: _contentTypeFromExt(ext),
            upsert: true,
          ),
        );

    // optional: bisa hapus foto lama biar tidak numpuk (kalau ada)
    if (existingImagePath != null && existingImagePath!.trim().isNotEmpty) {
      try {
        await _client.storage.from(_bucketName).remove([existingImagePath!]);
      } catch (_) {}
    }

    return storagePath;
  }

  List<Ingredient> _parseIngredients(String raw) {
    final out = <Ingredient>[];
    for (final line in raw.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;

      final parts = t.split('|');
      final name = (parts.isNotEmpty ? parts[0] : '').trim();
      final qty = parts.length >= 2 ? (double.tryParse(parts[1].trim().replaceAll(',', '.')) ?? 1.0) : 1.0;
      final unit = parts.length >= 3 ? parts[2].trim() : 'pcs';

      if (name.isEmpty) continue;
      out.add(Ingredient(name: name, qty: qty, unit: unit));
    }
    return out;
  }

  List<String> _parseSteps(String raw) =>
      raw.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Future<void> _submit() async {
    final title = titleC.text.trim();
    if (title.isEmpty) return _msg('Title wajib diisi');

    final calories = int.tryParse(caloriesC.text.trim()) ?? 0;
    final minutes = int.tryParse(minutesC.text.trim()) ?? 0;
    final servings = int.tryParse(servingsC.text.trim()) ?? 1;

    final ingredients = _parseIngredients(ingC.text);
    final steps = _parseSteps(stepsC.text);

    if (ingredients.isEmpty) return _msg('Ingredients minimal 1 baris (name|qty|unit)');
    if (steps.isEmpty) return _msg('Steps minimal 1 baris');

    setState(() => loading = true);
    try {
      final imagePath = await _uploadImageIfAny();

      final recipe = Recipe(
        title: title,
        category: category,
        calories: calories,
        minutes: minutes,
        servings: servings,
        imagePath: imagePath,
        ingredients: ingredients,
        steps: steps,
      );

      await widget.onSave(recipe); // ✅ tunggu benar2 tersimpan
      if (!mounted) return;

      _msg(widget.initial == null ? 'Recipe saved ✅' : 'Recipe updated ✅');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      _msg('Gagal simpan: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String? _existingPublicUrl() {
    final path = existingImagePath;
    if (path == null || path.trim().isEmpty) return null;
    try {
      return _client.storage.from(_bucketName).getPublicUrl(path);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final isEdit = widget.initial != null;

    final existingUrl = _existingPublicUrl();

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: const BoxDecoration(
            color: Color(0xFFF6F8FB),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isEdit ? 'Edit Recipe' : 'Add Recipe',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 12),

                GestureDetector(
                  onTap: loading ? null : _pickImage,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: pickedBytes != null
                          ? Image.memory(pickedBytes!, fit: BoxFit.cover)
                          : (existingUrl != null)
                              ? Image.network(
                                  existingUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => _photoPlaceholder(),
                                  loadingBuilder: (c, child, p) =>
                                      p == null ? child : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                )
                              : _photoPlaceholder(),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                TextField(controller: titleC, decoration: const InputDecoration(labelText: 'Title')),
                const SizedBox(height: 10),

                Wrap(
                  spacing: 8,
                  children: ['Breakfast', 'Lunch', 'Dinner', 'Snack'].map((c) {
                    return ChoiceChip(
                      label: Text(c),
                      selected: category == c,
                      onSelected: loading ? null : (_) => setState(() => category = c),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minutesC,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Minutes'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: caloriesC,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Calories'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: servingsC,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Servings'),
                ),

                const SizedBox(height: 10),
                TextField(
                  controller: ingC,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Ingredients (name|qty|unit per line)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: stepsC,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Steps (one per line)'),
                ),

                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: loading ? null : _submit,
                    child: Text(loading ? 'Saving...' : 'Save'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _photoPlaceholder() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F766E), Color(0xFF22D3EE)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Center(
        child: Text('Tap to pick photo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      ),
    );
  }
}
