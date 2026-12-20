import '../localization.dart';
import 'dart:typed_data';

import '../map_style.dart' show AppTileLayer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show NetworkAssetBundle;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models.dart' show dcContains, dcOutOfBoundsMsg;
import '../models/bike.dart';
import '../services/app_state.dart';
import '../widgets/profile_photo_picker.dart';

/// "Relatar furto" — a simple theft report (where, when and an optional
/// note), like BikeMap SJC. It waits for an admin before it shows on the
/// map; nobody is alerted. Mirrors ReportFurtoView.swift on iOS.
class ReportFurtoScreen extends StatefulWidget {
  final LatLng initialCoord;
  const ReportFurtoScreen({super.key, required this.initialCoord});

  @override
  State<ReportFurtoScreen> createState() => _ReportFurtoScreenState();
}

class _ReportFurtoScreenState extends State<ReportFurtoScreen> {
  late LatLng _coord;
  late bool _outOfBounds;
  final _note = TextEditingController();
  DateTime _incident = DateTime.now();
  bool _saving = false;
  String? _error;
  Uint8List? _photo; // optional, saved to poi_photos
  String? _loadingBikeId;

  @override
  void initState() {
    super.initState();
    _coord = widget.initialCoord;
    _outOfBounds = !dcContains(_coord);
    Future.microtask(() {
      if (mounted) context.read<AppState>().fetchBikes();
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  DateTime _clampToNow(DateTime d) {
    final now = DateTime.now();
    return d.isAfter(now) ? now : d;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _incident,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _incident = _clampToNow(DateTime(picked.year,
          picked.month, picked.day, _incident.hour, _incident.minute)));
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_incident),
    );
    if (picked != null) {
      setState(() => _incident = _clampToNow(DateTime(_incident.year,
          _incident.month, _incident.day, picked.hour, picked.minute)));
    }
  }

  String _two(int n) => n.toString().padLeft(2, '0');
  String get _dateLabel =>
      L('${_incident.month}/${_incident.day}/${_incident.year}', '${_two(_incident.day)}/${_two(_incident.month)}/${_incident.year}');
  String get _timeLabel => TimeOfDay.fromDateTime(_incident).format(context);

  Future<void> _submit() async {
    if (!dcContains(_coord)) {
      setState(() => _outOfBounds = true);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final incident = _clampToNow(_incident);
    final y = (incident.year % 100).toString().padLeft(2, '0');
    var text = L('📅 ${_two(incident.month)}/${_two(incident.day)}/$y ${_two(incident.hour)}:${_two(incident.minute)}', '📅 ${_two(incident.day)}/${_two(incident.month)}/$y ${_two(incident.hour)}:${_two(incident.minute)}');
    final note = _note.text.trim();
    if (note.isNotEmpty) text += '\n📝 $note';
    try {
      await context.read<AppState>().submitFurtoAlert(
            lat: _coord.latitude,
            lng: _coord.longitude,
            title: L('Missing bike', 'Bici desaparecida'),
            description: text,
            incidentAt: incident,
            photo: _photo,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFEFEFF4),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(L('Report theft', 'Reportar robo'),
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                      ),
                      child: Text(L('Cancel', 'Cancelar'),
                          style: TextStyle(fontSize: 16)),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _sectionLabel(L('Where it happened', 'Dónde ocurrió')),
                  _card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_outOfBounds) ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.warning_amber_rounded,
                                    color: Colors.orange, size: 18),
                                SizedBox(width: 6),
                                Expanded(
                                  child: Text(dcOutOfBoundsMsg,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.orange)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],
                          Text(
                            L('Drag the map to where the theft happened', 'Arrastra el mapa hasta el lugar donde ocurrió el robo'),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Colors.black54),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              height: 220,
                              child: Stack(children: [
                                FlutterMap(
                                  options: MapOptions(
                                    initialCenter: _coord,
                                    initialZoom: 17,
                                    onPositionChanged: (camera, _) {
                                      final inside =
                                          dcContains(camera.center);
                                      _coord = camera.center;
                                      if (inside == _outOfBounds) {
                                        setState(
                                            () => _outOfBounds = !inside);
                                      }
                                    },
                                  ),
                                  children: [
                                    const AppTileLayer(),
                                  ],
                                ),
                                const IgnorePointer(
                                  child: Center(
                                    child: Padding(
                                      padding: EdgeInsets.only(bottom: 36),
                                      child: Icon(Icons.location_pin,
                                          color: Colors.red, size: 36),
                                    ),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _sectionLabel(L('When', 'Cuándo')),
                  _card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(L('Date and time', 'Fecha y hora'),
                                style: TextStyle(fontSize: 15)),
                          ),
                          _pill(_dateLabel, _pickDate),
                          const SizedBox(width: 8),
                          _pill(_timeLabel, _pickTime),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _sectionLabel(L('What happened (optional)', 'Qué pasó (opcional)')),
                  _card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 4),
                      child: TextField(
                        controller: _note,
                        maxLines: 4,
                        minLines: 3,
                        maxLength: 500,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText:
                              L('E.g. bike locked to the rack, lock cut…', 'Ej.: bici atada al biciestacionamiento, candado cortado…'),
                          counterText: '',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _sectionLabel(L('Bike photo (optional)', 'Foto de la bici (opcional)')),
                  _photoCard(),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(
                      L('An admin reviews the report and photo before they appear on the map.', 'Un administrador revisa el reporte y la foto antes de que aparezcan en el mapa.'),
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF4B5563),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _saving ? null : _submit,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : Text(L('Send report', 'Enviar reporte'),
                              style: TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w600)),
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

  Future<void> _pickPhoto() async {
    final choice = await choosePhoto(context,
        purpose: PhotoPurpose.theftReport, canRemove: _photo != null);
    if (choice == null || !mounted) return;
    setState(() => _photo = choice.removed ? null : choice.bytes);
  }

  /// Copies the saved bike's photo into the report (max 1600 px, JPEG).
  Future<void> _usePhotoOf(Bike bike) async {
    setState(() {
      _loadingBikeId = bike.id;
      _error = null;
    });
    try {
      final uri = Uri.parse(bike.imageUrl!);
      final raw = await NetworkAssetBundle(uri).load(uri.toString());
      final jpeg = await FlutterImageCompress.compressWithList(
        raw.buffer.asUint8List(),
        minWidth: 1600,
        minHeight: 1600,
        quality: 85,
        format: CompressFormat.jpeg,
      );
      if (mounted) setState(() => _photo = jpeg);
    } catch (e) {
      debugPrint('theft report bike photo: $e');
      if (mounted) {
        setState(() =>
            _error = L('Couldn\'t load the photo. Try again.', 'No se pudo cargar la foto. Inténtalo de nuevo.'));
      }
    }
    if (mounted) setState(() => _loadingBikeId = null);
  }

  Widget _photoCard() {
    final bikes = context
        .watch<AppState>()
        .bikes
        .where((b) => (b.imageUrl ?? '').isNotEmpty)
        .toList();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_photo != null)
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(14)),
              child: Image.memory(_photo!,
                  height: 220,
                  fit: BoxFit.contain,
                  semanticLabel: L('Bike photo', 'Foto de la bici')),
            ),
          ListTile(
            leading: const Icon(Icons.add_a_photo_outlined),
            title: Text(_photo == null
                ? L('Add bike photo', 'Agregar foto de la bici')
                : L('Change photo', 'Cambiar foto')),
            trailing: _photo == null
                ? null
                : IconButton(
                    tooltip: L('Remove photo', 'Quitar foto'),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => setState(() => _photo = null),
                  ),
            onTap: _saving ? null : _pickPhoto,
          ),
          if (bikes.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(L('Or use a photo of one of your bikes:', 'O usa la foto de una de tus bicis:'),
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
            ),
            SizedBox(
              height: 104,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                itemCount: bikes.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) => InkWell(
                  onTap: _loadingBikeId != null || _saving
                      ? null
                      : () => _usePhotoOf(bikes[i]),
                  child: SizedBox(
                    width: 72,
                    child: Column(children: [
                      Stack(alignment: Alignment.center, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(bikes[i].imageUrl!,
                              width: 72,
                              height: 72,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox(
                                  width: 72,
                                  height: 72,
                                  child: Icon(Icons.pedal_bike))),
                        ),
                        if (_loadingBikeId == bikes[i].id)
                          const CircularProgressIndicator(strokeWidth: 2),
                      ]),
                      const SizedBox(height: 4),
                      Text(bikes[i].nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                ),
              ),
            ),
          ],
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              L('A photo helps other cyclists recognize the bike. Don\'t show people or personal details.', 'La foto ayuda a otros ciclistas a reconocer la bici. No muestres personas ni datos personales.'),
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(text,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      );

  Widget _card({required Widget child}) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      );

  Widget _pill(String text, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFE5E5EA),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(text, style: const TextStyle(fontSize: 16)),
        ),
      );
}
