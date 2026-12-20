import 'localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'models.dart';
import 'share_image.dart';
import 'bottom_gap.dart';

// "Cartaz de bike desaparecida": a poster image built only on the phone from
// the registered bike. Nothing is sent to the server and nobody is alerted.

Future<void> showBikePosterSheet(BuildContext context, Bike bike) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFFF2F2F7),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _BikePosterSheet(bike: bike),
  );
}

class _BikePosterSheet extends StatefulWidget {
  final Bike bike;
  const _BikePosterSheet({required this.bike});

  @override
  State<_BikePosterSheet> createState() => _BikePosterSheetState();
}

class _BikePosterSheetState extends State<_BikePosterSheet> {
  final _where = TextEditingController();
  final _contact = TextEditingController();
  final _posterKey = GlobalKey();
  bool _sharing = false;

  @override
  void dispose() {
    _where.dispose();
    _contact.dispose();
    super.dispose();
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_sharing) return;
    FocusScope.of(context).unfocus();
    final origin = shareOrigin(buttonContext);
    setState(() => _sharing = true);
    try {
      // Let the preview repaint without the keyboard / with the latest text.
      await WidgetsBinding.instance.endOfFrame;
      final png = await captureBoundary(_posterKey, 1080);
      if (png == null) throw Exception('capture failed');
      await sharePng(png, 'bike-desaparecida.png', origin: origin);
    } catch (e) {
      debugPrint('bike poster share error: $e');
      if (mounted) {
        context.read<AppState>().showToast(L('Couldn\'t share.', 'No se pudo compartir.'));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          hintText: L('Only what you want to show', 'Solo lo que quieras mostrar'),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        );

    return Padding(
      padding:
          EdgeInsets.only(bottom: bottomGap(context)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(L('Missing bike poster', 'Cartel de bici desaparecida'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            TextField(
              controller: _where,
              decoration: deco(L('Where and when it went missing', 'Dónde y cuándo desapareció')),
              textCapitalization: TextCapitalization.sentences,
              maxLines: 2,
              minLines: 1,
              maxLength: 120,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _contact,
              decoration: deco(L('Contact for the poster', 'Contacto para el cartel')),
              maxLength: 80,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            // Preview: 360×450 logical → 1080×1350 px.
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: AspectRatio(
                  aspectRatio: 360 / 450,
                  child: FittedBox(
                    child: Container(
                      decoration: BoxDecoration(
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 8),
                        ],
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: RepaintBoundary(
                        key: _posterKey,
                        child: BikePoster(
                          bike: widget.bike,
                          where: _where.text.trim(),
                          contact: _contact.text.trim(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 52,
              child: Builder(
                builder: (bctx) => FilledButton.icon(
                  onPressed: _sharing ? null : () => _share(bctx),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _sharing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.ios_share),
                  label: Text(L('Share poster', 'Compartir cartel'),
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The poster itself, 360×450 logical pixels.
class BikePoster extends StatelessWidget {
  final Bike bike;
  final String where;
  final String contact;
  const BikePoster({
    super.key,
    required this.bike,
    this.where = '',
    this.contact = '',
  });

  static const _red = Color(0xFFDC2626);

  @override
  Widget build(BuildContext context) {
    final hasImage = bike.imageUrl != null && bike.imageUrl!.isNotEmpty;
    final rows = <(String, String)>[
      if (bike.brand.isNotEmpty) (L('Brand', 'Marca'), bike.brand),
      if (bike.color.isNotEmpty) ('Color', bike.color),
      if (bike.aro.isNotEmpty) (L('Wheel size', 'Rodada'), bike.aro),
      if (bike.serialNumber.isNotEmpty) (L('Serial no.', 'N.º de serie'), bike.serialNumber),
    ];

    Widget info(String label, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: '$label: ',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: value),
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: Colors.black87),
          ),
        );

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: Material(
        color: Colors.white,
        child: SizedBox(
          width: 360,
          height: 450,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: _red,
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(L('MISSING BIKE', 'BICI DESAPARECIDA'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 27,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1)),
              ),
              Expanded(
                child: Container(
                  color: Colors.grey.shade200,
                  child: hasImage
                      ? Image.network(
                          bike.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _noPhoto(),
                        )
                      : _noPhoto(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(bike.nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    for (final r in rows) info(r.$1, r.$2),
                    if (where.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      info(L('Where and when it went missing', 'Dónde y cuándo desapareció'), where),
                    ],
                    if (contact.isNotEmpty) info(L('Contact', 'Contacto'), contact),
                  ],
                ),
              ),
              Container(
                color: Colors.grey.shade900,
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: const Text('BikeMap DC',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _noPhoto() => Center(
        child: Icon(Icons.pedal_bike, size: 96, color: Colors.grey.shade400),
      );
}
