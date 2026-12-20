import '../localization.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_state.dart';
import '../terms_of_use.dart';
import 'about_sheet.dart' show privacyPolicyUrl;

final _headingRe = RegExp(r'^\d+\. ');

/// Renders [termsOfUseText] with the title and the numbered section
/// headings in bold.
class TermsText extends StatelessWidget {
  const TermsText({super.key});

  @override
  Widget build(BuildContext context) {
    final lines = termsOfUseText.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines.length; i++)
          if (lines[i].isEmpty)
            const SizedBox(height: 12)
          else
            Padding(
              padding: EdgeInsets.only(bottom: _isHeading(i, lines[i]) ? 4 : 0),
              child: Text(
                lines[i],
                style: TextStyle(
                  fontSize: i == 0 ? 17 : 15,
                  height: 1.4,
                  fontWeight: _isHeading(i, lines[i])
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
      ],
    );
  }

  static bool _isHeading(int i, String line) =>
      i == 0 || _headingRe.hasMatch(line);
}

Future<void> openPrivacyPolicy(BuildContext context) async {
  final ok = await launchUrl(Uri.parse(privacyPolicyUrl),
      mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L('Couldn\'t open the link.', 'No se pudo abrir el enlace.'))),
    );
  }
}

/// Opens the terms read-only (Perfil row, signup note).
void openTermsReadOnly(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => const TermsReadScreen(),
  ));
}

class TermsReadScreen extends StatelessWidget {
  const TermsReadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(termsOfUseTitle)),
      body: const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: TermsText(),
        ),
      ),
    );
  }
}

/// Full-screen, non-dismissible gate shown after sign-in (and after profile
/// setup) until the user accepts [currentTermsVersion].
class TermsGateScreen extends StatefulWidget {
  const TermsGateScreen({super.key});

  @override
  State<TermsGateScreen> createState() => _TermsGateScreenState();
}

class _TermsGateScreenState extends State<TermsGateScreen> {
  bool _checked = false;
  bool _saving = false;

  Future<void> _accept() async {
    setState(() => _saving = true);
    try {
      await context.read<AppState>().acceptTerms();
    } catch (e) {
      debugPrint('accept_terms error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(L('Couldn\'t save. Check your connection.', 'No se pudo guardar. Revisa tu conexión.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(termsOfUseTitle),
        ),
        body: SafeArea(
          child: Column(
            children: [
              const Expanded(
                child: Scrollbar(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 24),
                    child: TermsText(),
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CheckboxListTile(
                      value: _checked,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _checked = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                          L('I have read and accept the Terms of use and the Privacy policy', 'He leído y acepto los Términos de uso y la Política de privacidad'),
                          style: TextStyle(fontSize: 15)),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: _checked && !_saving ? _accept : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.green,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  color: Colors.white, strokeWidth: 2))
                          : Text(L('Accept and continue', 'Aceptar y continuar'),
                              style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => context.read<AppState>().logout(),
                      child: Text(L('Exit', 'Salir')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Ao criar uma conta você concorda com os Termos de uso e a Política de
/// privacidade" — shown under the create-account button.
class SignupTermsNote extends StatefulWidget {
  const SignupTermsNote({super.key});

  @override
  State<SignupTermsNote> createState() => _SignupTermsNoteState();
}

class _SignupTermsNoteState extends State<SignupTermsNote> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = () => openTermsReadOnly(context);
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = () => openPrivacyPolicy(context);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const link = TextStyle(
        color: Colors.blue, decoration: TextDecoration.underline);
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
        children: [
          TextSpan(text: L('By creating an account you agree to the ', 'Al crear una cuenta aceptas los')),
          TextSpan(text: L('Terms of use', 'Términos de uso'), style: link, recognizer: _terms),
          const TextSpan(text: ' e a '),
          TextSpan(
              text: L('Privacy policy', 'Política de privacidad'),
              style: link,
              recognizer: _privacy),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
