import '../localization.dart';
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../widgets/profile_photo_picker.dart';
import 'terms_screen.dart';
import '../bottom_gap.dart';

/// SP brand red (buttons, tabs).
const _brand = Color(0xFFC62828);

/// Avatars offered at sign-up (DC fauna).
List<Map<String, String>> get avatarList => [
  {'id': 'bobcat', 'name': L('Bobcat', 'Lince')},
  {'id': 'cardinal', 'name': L('Cardinal', 'Cardenal')},
  {'id': 'crow', 'name': L('Crow', 'Cuervo')},
  {'id': 'eagle', 'name': L('Eagle', 'Águila')},
  {'id': 'fox', 'name': L('Fox', 'Zorro')},
  {'id': 'otter', 'name': L('Otter', 'Nutria')},
  {'id': 'owl', 'name': L('Owl', 'Búho')},
  {'id': 'raccoon', 'name': L('Raccoon', 'Mapache')},
  {'id': 'skunk', 'name': L('Skunk', 'Zorrillo')},
  {'id': 'squirrel', 'name': L('Squirrel', 'Ardilla')},
];

String _avatarAsset(String id) => 'assets/avatars/$id.png';

/// Sign-in / sign-up sheet shown over the map (guests can dismiss it with
/// "Continuar sem conta"), like BikeMap SJC.
class WelcomeSheet extends StatefulWidget {
  const WelcomeSheet({super.key});

  @override
  State<WelcomeSheet> createState() => _WelcomeSheetState();
}

class _WelcomeSheetState extends State<WelcomeSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.6,
      maxChildSize: 0.97,
      builder: (_, controller) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // Handle
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Logo + title
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 4),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 16,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const CircleAvatar(
                      radius: 64,
                      backgroundColor: Colors.white,
                      backgroundImage: AssetImage('assets/branding/logo.png'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('BikeMap DC',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  Text(L('Washington, DC Bike Map', 'Mapa ciclista de Washington, DC'),
                      style: TextStyle(color: Colors.grey)),
                ],
              ),
            ),
            // Google / Apple: one tap with the account saved on the phone
            const _SocialSignIn(),
            // Tabs
            TabBar(
              controller: _tab,
              tabs: [Tab(text: L('Sign in', 'Iniciar sesión')), Tab(text: L('Create account', 'Crear cuenta'))],
              labelColor: _brand,
              indicatorColor: _brand,
            ),
            Expanded(
              child: TabBarView(
                controller: _tab,
                children: const [
                  _LoginForm(),
                  _RegisterForm(),
                ],
              ),
            ),
            // Guest access
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(L('Continue as guest', 'Continuar como invitado'),
                  style: TextStyle(color: Colors.black54)),
            ),
            SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}

// Helper
class ClipRoundedRect extends StatelessWidget {
  final Widget child;
  const ClipRoundedRect({super.key, required this.child});
  @override
  Widget build(BuildContext context) =>
      ClipRRect(borderRadius: BorderRadius.circular(16), child: child);
}

// ---------------------------------------------------------------------------
// Login form
// ---------------------------------------------------------------------------

class _LoginForm extends StatefulWidget {
  const _LoginForm();

  @override
  State<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<_LoginForm> {
  final _email    = TextEditingController();
  final _password = TextEditingController();
  bool _showPw   = false;
  bool _loading  = false;
  String _error  = '';

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() { _loading = true; _error = ''; });
    try {
      await context.read<AppState>().signIn(
        _email.text.trim().toLowerCase(),
        _password.text,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomGap(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _fieldGroup([
            // onChanged rebuilds so the Entrar button enables as soon as both fields have text.
            _styledField('E-mail', _email,
                keyboardType: TextInputType.emailAddress, autofill: AutofillHints.email,
                onChanged: (_) => setState(() {})),
            const Divider(height: 1),
            _passwordField(L('Password', 'Contraseña'), _password, _showPw,
                () => setState(() => _showPw = !_showPw), onChanged: (_) => setState(() {})),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => _showForgot(context),
              child: Text(L('Forgot my password', 'Olvidé mi contraseña'),
                  style: TextStyle(fontSize: 12, color: Colors.blue)),
            ),
          ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ),
          FilledButton(
            onPressed: _loading || _email.text.isEmpty || _password.text.isEmpty
                ? null
                : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _brand,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: _loading
                ? const SizedBox(width: 20, height: 20,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : Text(L('Sign in', 'Iniciar sesión'), style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showForgot(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ForgotPasswordSheet(initialEmail: _email.text),
    );
  }
}

// ---------------------------------------------------------------------------
// Forgot password sheet
// ---------------------------------------------------------------------------

class _ForgotPasswordSheet extends StatefulWidget {
  final String initialEmail;
  const _ForgotPasswordSheet({required this.initialEmail});

  @override
  State<_ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends State<_ForgotPasswordSheet> {
  late final TextEditingController _email;
  bool _loading = false;
  bool _sent    = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() { _loading = true; _error = ''; });
    try {
      await context.read<AppState>().resetPassword(_email.text.trim().toLowerCase());
      setState(() => _sent = true);
    } catch (_) {
      setState(() => _error = L('Couldn\'t send. Check the email address.', 'No se pudo enviar. Revisa el correo.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: _sent ? _successBody() : _inputBody(),
      ),
    );
  }

  Widget _successBody() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.mark_email_read, size: 56, color: Colors.green),
      const SizedBox(height: 12),
      Text(L('Email sent!', '¡Correo enviado!'),
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(L('Check your inbox at ${_email.text}.', 'Revisa tu bandeja de entrada en ${_email.text}.'),
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        style: FilledButton.styleFrom(backgroundColor: _brand,
            minimumSize: const Size.fromHeight(48)),
        child: Text(L('Close', 'Cerrar')),
      ),
      const SizedBox(height: 8),
    ],
  );

  Widget _inputBody() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Icon(Icons.lock_reset, size: 48, color: Colors.blue),
      const SizedBox(height: 8),
      Text(L('Reset password', 'Restablecer contraseña'),
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center),
      const SizedBox(height: 4),
      Text(L('Enter your email and we\'ll send you a link to create a new password.', 'Escribe tu correo y te enviaremos un enlace para crear una nueva contraseña.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey, fontSize: 13)),
      const SizedBox(height: 20),
      _fieldGroup([
        _styledField('E-mail', _email, keyboardType: TextInputType.emailAddress,
            onChanged: (_) => setState(() {})),
      ]),
      if (_error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_error, style: const TextStyle(color: Colors.red, fontSize: 12)),
        ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _loading || _email.text.trim().isEmpty ? null : _send,
        style: FilledButton.styleFrom(backgroundColor: Colors.blue,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: _loading
            ? const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : Text(L('Send link', 'Enviar enlace'), style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      const SizedBox(height: 8),
    ],
  );
}

// ---------------------------------------------------------------------------
// Register form
// ---------------------------------------------------------------------------

class _RegisterForm extends StatefulWidget {
  const _RegisterForm();

  @override
  State<_RegisterForm> createState() => _RegisterFormState();
}

class _RegisterFormState extends State<_RegisterForm> {
  final _username = TextEditingController();
  final _email    = TextEditingController();
  final _password = TextEditingController();
  final _confirm  = TextEditingController();
  String _avatar  = 'bemtevi';
  Uint8List? _photo; // Optional personal photo, uploaded right after signup.
  bool _showPw    = false;
  bool _showCf    = false;
  bool _loading   = false;
  String _error   = '';

  @override
  void dispose() {
    _username.dispose(); _email.dispose(); _password.dispose(); _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _username.text.trim();
    if (name.length < 3) { setState(() => _error = L('Username must be at least 3 characters.', 'El nombre debe tener al menos 3 caracteres.')); return; }
    if (!_email.text.contains('@')) { setState(() => _error = L('Invalid email.', 'Correo no válido.')); return; }
    if (_password.text.length < 6) { setState(() => _error = L('Password must be at least 6 characters.', 'La contraseña debe tener al menos 6 caracteres.')); return; }
    if (_password.text != _confirm.text) { setState(() => _error = L('Passwords don\'t match.', 'Las contraseñas no coinciden.')); return; }

    setState(() { _loading = true; _error = ''; });
    try {
      // The optional photo is uploaded right after the account exists.
      await context.read<AppState>().signUp(
        email: _email.text.trim().toLowerCase(),
        password: _password.text,
        username: name,
        avatar: _avatar,
        photo: _photo,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allFilled = _username.text.isNotEmpty && _email.text.isNotEmpty &&
        _password.text.isNotEmpty && _confirm.text.isNotEmpty;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomGap(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Personal photo first; the avatars below are the alternative.
          ProfilePhotoButton(
            photo: _photo,
            onTap: _loading ? null : () async {
              final choice = await choosePhoto(context, purpose: PhotoPurpose.profile, canRemove: _photo != null);
              if (choice == null || !mounted) return;
              setState(() => _photo = choice.removed ? null : choice.bytes);
            },
          ),
          const SizedBox(height: 16),
          _fieldGroup([
            _styledField(L('Username', 'Nombre de usuario'), _username, onChanged: (_) => setState(() {})),
            const Divider(height: 1),
            _styledField('E-mail', _email, keyboardType: TextInputType.emailAddress,
                onChanged: (_) => setState(() {})),
            const Divider(height: 1),
            _passwordField(L('Password (min. 6 characters)', 'Contraseña (mín. 6 caracteres)'), _password, _showPw,
                () => setState(() => _showPw = !_showPw), onChanged: (_) => setState(() {})),
            const Divider(height: 1),
            _passwordField(L('Confirm password', 'Confirmar contraseña'), _confirm, _showCf,
                () => setState(() => _showCf = !_showCf), onChanged: (_) => setState(() {})),
          ]),
          const SizedBox(height: 16),
          // Avatar picker
          Text(_photo == null ? L('Or choose an avatar', 'O elige un avatar') : L('Avatar (shown if you remove your photo)', 'Avatar (aparece si quitas tu foto)'),
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 5,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 8,
            mainAxisSpacing: 12,
            childAspectRatio: 0.78,
            children: avatarList.map((av) {
              final sel = _avatar == av['id'];
              return GestureDetector(
                onTap: () => setState(() => _avatar = av['id']!),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: sel
                            ? Border.all(color: _brand, width: 3)
                            : Border.all(color: Colors.grey.shade400, width: 1.2),
                      ),
                      child: CircleAvatar(
                        radius: 22,
                        backgroundImage: AssetImage(_avatarAsset(av['id']!)),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(av['name']!,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 9, color: Colors.grey)),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ),
          FilledButton(
            onPressed: _loading || !allFilled ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.blue,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: _loading
                ? const SizedBox(width: 20, height: 20,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : Text(L('Create account', 'Crear cuenta'),
                    style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 10),
          const SignupTermsNote(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

Widget _fieldGroup(List<Widget> children) => Container(
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(color: Colors.grey.shade300),
  ),
  child: Column(children: children),
);

Widget _styledField(
  String hint,
  TextEditingController ctrl, {
  TextInputType? keyboardType,
  String? autofill,
  ValueChanged<String>? onChanged,
}) =>
    TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      autofillHints: autofill != null ? [autofill] : null,
      autocorrect: false,
      textCapitalization: TextCapitalization.none,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hint,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: InputBorder.none,
      ),
    );

Widget _passwordField(
  String hint,
  TextEditingController ctrl,
  bool show,
  VoidCallback toggle, {
  ValueChanged<String>? onChanged,
}) =>
    Row(
      children: [
        Expanded(
          child: TextField(
            controller: ctrl,
            obscureText: !show,
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: InputBorder.none,
            ),
          ),
        ),
        IconButton(
          icon: Icon(show ? Icons.visibility_off : Icons.visibility,
              color: Colors.grey),
          onPressed: toggle,
        ),
      ],
    );

// ---------------------------------------------------------------------------
// Google / Apple buttons
// ---------------------------------------------------------------------------

class _SocialSignIn extends StatefulWidget {
  const _SocialSignIn();

  @override
  State<_SocialSignIn> createState() => _SocialSignInState();
}

class _SocialSignInState extends State<_SocialSignIn> {
  String? _busy; // 'apple' | 'google' while signing in
  String _error = '';

  bool get _showApple => Platform.isIOS;
  bool get _showGoogle => AppState.googleSignInConfigured;

  Future<void> _run(String which) async {
    setState(() { _busy = which; _error = ''; });
    final state = context.read<AppState>();
    try {
      final ok = which == 'apple'
          ? await state.signInWithApple()
          : await state.signInWithGoogle();
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context);
      } else if (which == 'google') {
        // Android also reports a setup problem as "cancelled", so never
        // end in silence.
        setState(() => _error =
            L('Google sign-in wasn\'t completed. Try again or sign in with username and password.', 'No se completó el inicio de sesión con Google. Inténtalo de nuevo o entra con usuario y contraseña.'));
      }
    } catch (e) {
      debugPrint('$which sign-in error: $e');
      if (mounted) {
        setState(() => _error =
            L('Couldn\'t sign in with ${which == 'apple' ? 'Apple' : 'Google'}. Try again.', 'No se pudo iniciar sesión con ${which == 'apple' ? 'Apple' : 'Google'}. Inténtalo de nuevo.'));
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Widget _button({
    required String which,
    required String label,
    required Widget icon,
    required Color background,
    required Color foreground,
    BorderSide? border,
  }) {
    return OutlinedButton(
      onPressed: _busy != null ? null : () => _run(which),
      style: OutlinedButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor: background.withValues(alpha: 0.6),
        side: border ?? BorderSide.none,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: _busy == which
          ? SizedBox(width: 20, height: 20,
              child: CircularProgressIndicator(color: foreground, strokeWidth: 2))
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                const SizedBox(width: 10),
                Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_showApple && !_showGoogle) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_showApple)
            _button(
              which: 'apple',
              label: L('Continue with Apple', 'Continuar con Apple'),
              icon: const Icon(Icons.apple, size: 24),
              background: Colors.black,
              foreground: Colors.white,
            ),
          if (_showApple && _showGoogle) const SizedBox(height: 10),
          if (_showGoogle)
            _button(
              which: 'google',
              label: L('Continue with Google', 'Continuar con Google'),
              icon: const Text('G', style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF4285F4))),
              background: Colors.white,
              foreground: Colors.black87,
              border: BorderSide(color: Colors.grey.shade300),
            ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(children: [
              Expanded(child: Divider(color: Colors.grey.shade300)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(L('or use your email', 'o usa tu correo'),
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
              ),
              Expanded(child: Divider(color: Colors.grey.shade300)),
            ]),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// One-time setup for Google / Apple accounts
// ---------------------------------------------------------------------------

/// Shown once after the first Google/Apple sign-in: the user picks the
/// username shown in the ranking. Saving also sets the account's city to SP.
class ProfileSetupSheet extends StatefulWidget {
  const ProfileSetupSheet({super.key});

  @override
  State<ProfileSetupSheet> createState() => _ProfileSetupSheetState();
}

class _ProfileSetupSheetState extends State<ProfileSetupSheet> {
  late final TextEditingController _username;
  Uint8List? _photo;
  bool _loading = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _username = TextEditingController(
        text: context.read<AppState>().currentProfile?.username ?? '');
  }

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _username.text.trim();
    if (!RegExp(r'^[A-Za-z0-9_.]{3,20}$').hasMatch(name)) {
      setState(() => _error = L('Use 3 to 20 letters, numbers, _ or a period.', 'Usa de 3 a 20 letras, números, _ o punto.'));
      return;
    }
    setState(() { _loading = true; _error = ''; });
    try {
      final state = context.read<AppState>();
      await state.completeSetup(name);
      if (_photo != null && await state.uploadAvatarPhoto(_photo!) == null) {
        state.showToast(L('The photo wasn\'t uploaded. Try again in Edit profile.', 'La foto no se subió. Inténtalo de nuevo en Editar perfil.'));
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ProfilePhotoButton(
              photo: _photo,
              size: 84,
              onTap: _loading ? null : () async {
                final choice = await choosePhoto(context, purpose: PhotoPurpose.profile, canRemove: _photo != null);
                if (choice == null || !mounted) return;
                setState(() => _photo = choice.removed ? null : choice.bytes);
              },
            ),
            const SizedBox(height: 12),
            Text(L('Welcome to BikeMap DC!', '¡Bienvenido(a) a BikeMap DC!'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(L('Add a photo (optional) and choose the name shown on the leaderboard and your places.', 'Agrega una foto (opcional) y elige el nombre que aparece en el ranking y en tus lugares.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 13)),
            const SizedBox(height: 20),
            _fieldGroup([
              _styledField(L('Username', 'Nombre de usuario'), _username,
                  onChanged: (_) => setState(() {})),
            ]),
            if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _loading || _username.text.trim().isEmpty ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: _brand,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _loading
                  ? const SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : Text(L('Continue', 'Continuar'), style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
