import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/state.dart';
import '../theme/ups_theme.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _hide = true;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String _friendly(Object e) {
    if (e is AuthException) {
      final code = e.code ?? '';
      if (code == 'invalid_credentials') return 'Correo o contraseña incorrectos.';
      if (code == 'user_already_exists') return 'Ese correo ya tiene una cuenta. Inicia sesión.';
      if (code == 'weak_password') return 'La contraseña es muy débil (mínimo 6 caracteres).';
      if (code == 'email_address_invalid') return 'El correo no es válido.';
      return e.message;
    }
    return 'No se pudo conectar. Revisa tu conexión.';
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      final email = _email.text.trim();
      final password = _password.text;
      if (_register) {
        final response = await auth.signUp(email: email, password: password);
        if (response.session == null && mounted) {
          _message = 'Cuenta creada. Confirma tu correo para iniciar sesión.';
        }
      } else {
        await auth.signInWithPassword(email: email, password: password);
      }
    } catch (e) {
      if (mounted) _message = _friendly(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configProvider);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Ups.navyDark, Ups.navy, Ups.lightBlue],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, 0.55, 1],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: UpsLogo(size: 46, onDark: true)),
                      const SizedBox(height: 6),
                      const Text(
                        'Fotos con filtros procesados en GPU',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 36),
                      _Field(
                        controller: _email,
                        hint: 'Correo electrónico',
                        icon: Icons.mail_outline,
                        keyboard: TextInputType.emailAddress,
                        validator: (v) =>
                            (v == null || !v.contains('@')) ? 'Ingresa un correo válido' : null,
                      ),
                      const SizedBox(height: 12),
                      _Field(
                        controller: _password,
                        hint: 'Contraseña',
                        icon: Icons.lock_outline,
                        obscure: _hide,
                        suffix: IconButton(
                          icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              color: Colors.white70),
                          onPressed: () => setState(() => _hide = !_hide),
                        ),
                        validator: (v) => (v == null || v.length < 6) ? 'Mínimo 6 caracteres' : null,
                        onSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Ups.gold,
                          foregroundColor: Ups.navy,
                          minimumSize: const Size.fromHeight(52),
                        ),
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.4, color: Ups.navy),
                              )
                            : Text(_register ? 'Crear cuenta' : 'Iniciar sesión'),
                      ),
                      if (_message != null)
                        Container(
                          margin: const EdgeInsets.only(top: 14),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Ups.gold.withValues(alpha: 0.6)),
                          ),
                          child: Text(_message!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Ups.white)),
                        ),
                      const SizedBox(height: 28),
                      const Divider(color: Colors.white24),
                      TextButton(
                        onPressed: () => setState(() {
                          _register = !_register;
                          _message = null;
                        }),
                        child: Text.rich(
                          TextSpan(
                            style: const TextStyle(color: Colors.white70),
                            children: [
                              TextSpan(text: _register ? '¿Ya tienes cuenta? ' : '¿No tienes cuenta? '),
                              TextSpan(
                                text: _register ? 'Inicia sesión' : 'Regístrate',
                                style: const TextStyle(color: Ups.gold, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (config.supabaseUrl.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'Falta configurar SUPABASE_URL y SUPABASE_ANON_KEY con --dart-define.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: Ups.gold),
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
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    required this.icon,
    this.keyboard,
    this.obscure = false,
    this.suffix,
    this.validator,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final TextInputType? keyboard;
  final bool obscure;
  final Widget? suffix;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Colors.white24),
    );
    return TextFormField(
      controller: controller,
      keyboardType: keyboard,
      obscureText: obscure,
      validator: validator,
      onFieldSubmitted: onSubmitted,
      style: const TextStyle(color: Ups.white),
      cursorColor: Ups.gold,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white60),
        prefixIcon: Icon(icon, color: Colors.white70),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.10),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: const BorderSide(color: Ups.gold, width: 1.4)),
        errorStyle: const TextStyle(color: Ups.gold),
      ),
    );
  }
}
