import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Privacy policy page (same one as the store listing).
const privacyPolicyUrl =
    'https://sites.google.com/view/bikemapdc-privacypolicy/in%C3%ADcio';

/// "Sobre o App" modal sheet — opens from "Sobre o BikeMap DC" in Perfil
/// (signed in or guest). Mirrors the iOS layout: app info card, contact email
/// card, and a "Reportar erro no mapa" button.
class AboutSheet extends StatelessWidget {
  const AboutSheet({super.key});

  static const _supportEmail = 'bikemap.dc@gmail.com';

  /// Public user guide. Hosted on Google Sites — replace this constant with
  /// the final URL once you publish it.
  static const _guideUrl =
      'https://sites.google.com/view/bikemapdc-user-guide/in%C3%ADcio';

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFEFEFF4),
      child: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(L('About the app', 'Acerca de la app'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 4, offset: const Offset(0, 1)),
                        ],
                      ),
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                        ),
                        child: Text(L('Close', 'Cerrar'),
                            style: TextStyle(fontSize: 16)),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                children: [
                  // App identity card
                  _card(child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        ClipOval(
                          child: Image.asset(
                            'assets/branding/logo.png',
                            width: 64, height: 64, fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('BikeMap DC',
                                  style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700)),
                              SizedBox(height: 2),
                              Text(L('Washington, DC Bike Map', 'Mapa ciclista de Washington, DC'),
                                  style: TextStyle(
                                      fontSize: 14, color: Colors.black54)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )),

                  const SizedBox(height: 28),
                  _sectionLabel(L('User guide', 'Guía del usuario')),
                  _card(child: InkWell(
                    onTap: () => _openUrl(context, _guideUrl),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Row(
                        children: [
                          Icon(Icons.menu_book, color: Color(0xFF0A66C2)),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              L('How to use BikeMap DC', 'Cómo usar BikeMap DC'),
                              style: TextStyle(
                                  fontSize: 16,
                                  color: Color(0xFF0A66C2),
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                          Icon(Icons.open_in_new,
                              size: 18, color: Colors.black38),
                        ],
                      ),
                    ),
                  )),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
                    child: Text(
                      L('Explains each map layer, the data sources (DC Open Data (Vision Zero) for crashes, DC bike network data, OSM and the community for places) and how to contribute.', 'Explica cada capa del mapa, las fuentes de datos (DC Open Data (Vision Zero) para accidentes, datos de la red ciclista de DC, OSM y la comunidad para los lugares) y cómo contribuir.'),
                      style: TextStyle(fontSize: 13, color: Colors.black54),
                    ),
                  ),

                  const SizedBox(height: 28),
                  _sectionLabel(L('Contact the admins', 'Contacta a la administración')),
                  _card(child: InkWell(
                    onTap: () => _openMail(context),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Row(
                        children: [
                          Container(
                            width: 36, height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF0A66C2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(Icons.mail,
                                color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('E-mail',
                                    style: TextStyle(
                                        fontSize: 13, color: Colors.black54)),
                                SizedBox(height: 2),
                                Text(_supportEmail,
                                    style: TextStyle(
                                        fontSize: 16,
                                        color: Color(0xFF0A66C2),
                                        fontWeight: FontWeight.w500)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
                    child: Text(
                      L('Questions, suggestions or info about the DC bike map? Get in touch with the team.', '¿Dudas, sugerencias o información sobre el mapa ciclista de DC? Contacta al equipo.'),
                      style: TextStyle(fontSize: 13, color: Colors.black54),
                    ),
                  ),

                  const SizedBox(height: 28),
                  _sectionLabel(L('Report a problem', 'Reportar un problema')),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.red,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _openMail(context,
                          subject: L('Report a map error — BikeMap DC', 'Reportar un error en el mapa — BikeMap DC'),
                          body: L('Describe the error or outdated information you found on the map:\n\n', 'Describe el error o la información desactualizada que encontraste en el mapa:\n\n')),
                      icon: const Icon(Icons.report, color: Colors.white),
                      label: Text(L('Report a map error', 'Reportar error en el mapa'),
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
                    child: Text(
                      L('Found an error or outdated info on the map? Use the button above to let us know by email.', '¿Encontraste un error o información desactualizada en el mapa? Usa el botón de arriba para avisarnos por correo.'),
                      style: TextStyle(fontSize: 13, color: Colors.black54),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openUrl(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    final launched =
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Text(
            L('Couldn\'t open the link. The address was copied to the clipboard.', 'No se pudo abrir el enlace. La dirección se copió al portapapeles.')),
      ));
    }
  }

  Future<void> _openMail(BuildContext context,
      {String? subject, String? body}) async {
    final params = <String, String>{};
    if (subject != null) params['subject'] = subject;
    if (body != null) params['body'] = body;
    final uri = Uri(
      scheme: 'mailto',
      path: _supportEmail,
      query: params.isEmpty
          ? null
          : params.entries
              .map((e) =>
                  '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
              .join('&'),
    );
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      await Clipboard.setData(const ClipboardData(text: _supportEmail));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Text(
            L('No email app found. Address copied to the clipboard.', 'No se encontró ninguna app de correo. Dirección copiada al portapapeles.')),
      ));
    }
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(text,
            style: const TextStyle(
                fontSize: 18, fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}
