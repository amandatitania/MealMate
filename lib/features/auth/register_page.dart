import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'login_page.dart';


class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> with SingleTickerProviderStateMixin {
  final nameC = TextEditingController();
  final emailC = TextEditingController();
  final passC = TextEditingController();
  final confirmC = TextEditingController();

  bool loading = false;
  bool obscure1 = true;
  bool obscure2 = true;
  bool agree = true; // default true biar cepat demo

  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _controller.forward();
  }

  InputDecoration _dec(String label, {Widget? suffixIcon, Widget? prefixIcon}) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: Colors.white.withOpacity(0.08),
      labelStyle: TextStyle(color: Colors.white.withOpacity(0.85)),
      hintStyle: TextStyle(color: Colors.white.withOpacity(0.65)),
      prefixIcon: prefixIcon,
      prefixIconColor: Colors.white.withOpacity(0.85),
      suffixIcon: suffixIcon,
      suffixIconColor: Colors.white.withOpacity(0.85),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withOpacity(0.15)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withOpacity(0.15)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withOpacity(0.35), width: 1.2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

 Future<void> _register() async {
  FocusScope.of(context).unfocus();

  final name = nameC.text.trim();
  final email = emailC.text.trim();
  final pass = passC.text;
  final confirm = confirmC.text;

  if (name.isEmpty) return _toast('Nama lengkap wajib diisi.');
  if (email.isEmpty) return _toast('Email wajib diisi.');
  if (pass.length < 6) return _toast('Password minimal 6 karakter.');
  if (pass != confirm) return _toast('Konfirmasi password tidak sama.');
  if (!agree) return _toast('Kamu harus menyetujui Terms & Privacy.');

  setState(() => loading = true);
  try {
    await Supabase.instance.client.auth.signUp(
      email: email,
      password: pass,
      data: {'full_name': name},
    );

    // ✅ Cegah auto masuk Home (Supabase kadang membuat session setelah signUp)
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {}

    if (!mounted) return;

    // ✅ Tetap di halaman register dulu, tampilkan notif
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Register berhasil! Silakan login.'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ),
    );

    // Tunggu sebentar agar snackbar sempat terlihat
    await Future.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;

    // ✅ Pindah ke LoginPage (tanpa halaman kosong)
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
    );
  } on AuthException catch (e) {
    if (!mounted) return;
    _toast(e.message);
  } finally {
    if (mounted) setState(() => loading = false);
  }
}

  @override
  void dispose() {
    nameC.dispose();
    emailC.dispose();
    passC.dispose();
    confirmC.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Background gradient (same palette as login)
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0F766E), // teal-700
                  Color(0xFF10B981), // emerald-500
                  Color(0xFF0EA5E9), // sky-500
                ],
              ),
            ),
          ),

          // Soft blobs
          Positioned(
            top: -120,
            left: -80,
            child: _Blob(size: 260, color: Colors.white.withOpacity(0.18)),
          ),
          Positioned(
            bottom: -140,
            right: -100,
            child: _Blob(size: 320, color: Colors.white.withOpacity(0.14)),
          ),

          SafeArea(
            child: Column(
              children: [
                // Custom back button row (lebih cantik daripada AppBar default)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                      const Text(
                        'Create Account',
                        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      child: FadeTransition(
                        opacity: _fade,
                        child: SlideTransition(
                          position: _slide,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: _GlassCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: 4),
                                  const Text(
                                    'Join MealMate ✨',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Create your account to save recipes, plan meals, and generate grocery lists.',
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.78),
                                      fontSize: 13.5,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 18),

                                  TextField(
                                    controller: nameC,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: _dec(
                                      'Full name',
                                      prefixIcon: const Icon(Icons.person_outline),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: emailC,
                                    keyboardType: TextInputType.emailAddress,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: _dec(
                                      'Email',
                                      prefixIcon: const Icon(Icons.email_outlined),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: passC,
                                    obscureText: obscure1,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: _dec(
                                      'Password',
                                      prefixIcon: const Icon(Icons.lock_outline),
                                      suffixIcon: IconButton(
                                        tooltip: obscure1 ? 'Show password' : 'Hide password',
                                        onPressed: () => setState(() => obscure1 = !obscure1),
                                        icon: Icon(obscure1
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: confirmC,
                                    obscureText: obscure2,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: _dec(
                                      'Confirm password',
                                      prefixIcon: const Icon(Icons.lock_outline),
                                      suffixIcon: IconButton(
                                        tooltip: obscure2 ? 'Show password' : 'Hide password',
                                        onPressed: () => setState(() => obscure2 = !obscure2),
                                        icon: Icon(obscure2
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined),
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 10),

                                  Row(
                                    children: [
                                      Checkbox(
                                        value: agree,
                                        onChanged: (v) => setState(() => agree = v ?? false),
                                        side: BorderSide(color: Colors.white.withOpacity(0.6)),
                                        activeColor: Colors.white,
                                        checkColor: const Color(0xFF0F766E),
                                      ),
                                      Expanded(
                                        child: Text(
                                          'I agree to the Terms & Privacy Policy',
                                          style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12.5),
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 10),

                                  SizedBox(
                                    height: 48,
                                    child: ElevatedButton(
                                      onPressed: loading ? null : _register,
                                      style: ElevatedButton.styleFrom(
                                        elevation: 0,
                                        backgroundColor: Colors.white,
                                        foregroundColor: const Color(0xFF0F766E),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                      ),
                                      child: AnimatedSwitcher(
                                        duration: const Duration(milliseconds: 200),
                                        child: loading
                                            ? const SizedBox(
                                                key: ValueKey('loading'),
                                                width: 22,
                                                height: 22,
                                                child: CircularProgressIndicator(strokeWidth: 2),
                                              )
                                            : const Text(
                                                key: ValueKey('register'),
                                                'Create account',
                                                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                                              ),
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 10),

                                  TextButton(
                                    onPressed: loading ? null : () => Navigator.pop(context),
                                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                                    child: const Text(
                                      'Already have an account? Login',
                                      style: TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  final Widget child;
  const _GlassCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.14),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withOpacity(0.18)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.18),
                blurRadius: 30,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  final double size;
  final Color color;
  const _Blob({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
    );
  }
}
