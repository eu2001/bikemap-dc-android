import '../localization.dart';
import '../map_style.dart' show AppTileLayer;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'dart:typed_data';

import '../models.dart' show POITypeCommunity, dcOutOfBoundsMsg;
import '../widgets/profile_photo_picker.dart';
import '../models/poi_type.dart';
import '../dc_bounds.dart';
import '../services/app_state.dart';

/// "Novo Ponto" details sheet — third step of the Add-point flow.
/// Pre-filled with the type selected in step 1 and the coordinate picked
/// by tapping the map in step 2. Layout mirrors the iOS sheet:
/// Cancelar header + "Localização selecionada" card + "Tipo de ponto" pill
/// + "Informações" fields, with a sticky Salvar button at the bottom.
class AddPointScreen extends StatefulWidget {
  final LatLng initialCoord;
  final POIType? initialType;
  const AddPointScreen({super.key, required this.initialCoord, this.initialType});

  @override
  State<AddPointScreen> createState() => _AddPointScreenState();
}

class _AddPointScreenState extends State<AddPointScreen> {
  late final MapController _mapController;
  late LatLng _coord;
  late POIType _type;
  final _title = TextEditingController();
  final _description = TextEditingController();
  Uint8List? _photo; // optional, saved to poi_photos
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _coord = widget.initialCoord;
    _type = widget.initialType ?? POIType.secure_parking;
    _mapController = MapController();
  }

  Future<void> _submit() async {
    final t = _title.text.trim();
    if (t.isEmpty) {
      setState(() => _error = L('The title can\'t be empty.', 'El título no puede estar vacío.'));
      return;
    }
    // Moving the pin can leave Greater São Paulo.
    if (!insideDC(_coord.latitude, _coord.longitude)) {
      setState(() => _error = dcOutOfBoundsMsg);
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await context.read<AppState>().submitPOI(
        type: _type, lat: _coord.latitude, lng: _coord.longitude,
        title: t, description: _description.text.trim(),
        photo: _type.allowsPhotos ? _photo : null,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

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
                    child: Text(L('New place', 'Nuevo lugar'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(left: 4),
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
                        child: Text(L('Cancel', 'Cancelar'),
                            style: TextStyle(fontSize: 16)),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _sectionLabel(L('Selected location', 'Ubicación seleccionada')),
                  _card(child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          children: [
                            Container(
                              width: 28, height: 28,
                              decoration: const BoxDecoration(
                                color: Colors.red, shape: BoxShape.circle),
                              alignment: Alignment.center,
                              child: const Icon(Icons.location_pin,
                                  color: Colors.white, size: 18),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '${_coord.latitude.toStringAsFixed(5)}, ${_coord.longitude.toStringAsFixed(5)}',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, indent: 14, endIndent: 14),
                      Padding(
                        padding: EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: Text(
                          L('Drag the new place to the exact spot', 'Arrastra el nuevo lugar a la ubicación exacta'),
                          style: TextStyle(
                              fontSize: 13,
                              color: Colors.black54,
                              fontWeight: FontWeight.w500),
                        ),
                      ),
                      SizedBox(
                        height: 200,
                        child: Stack(children: [
                          FlutterMap(
                            mapController: _mapController,
                            options: MapOptions(
                              initialCenter: _coord,
                              initialZoom: 17,
                              onPositionChanged: (camera, _) =>
                                  _coord = camera.center,
                            ),
                            children: [
                              const AppTileLayer(),
                            ],
                          ),
                          const IgnorePointer(
                            child: Center(
                              child: Icon(Icons.location_pin,
                                  size: 40, color: Colors.red),
                            ),
                          ),
                        ]),
                      ),
                    ],
                  )),

                  const SizedBox(height: 20),
                  _sectionLabel(L('Place type', 'Tipo de lugar')),
                  _card(child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                    child: Row(
                      children: [
                        Text(_type.emoji, style: const TextStyle(fontSize: 22)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(_type.label,
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w500)),
                        ),
                      ],
                    ),
                  )),

                  const SizedBox(height: 20),
                  _sectionLabel(L('Info', 'Información')),
                  _card(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      children: [
                        TextField(
                          controller: _title,
                          decoration: InputDecoration(
                            hintText: L('Title *', 'Título *'),
                            border: InputBorder.none,
                          ),
                        ),
                        const Divider(height: 1),
                        TextField(
                          controller: _description,
                          maxLines: 5,
                          minLines: 3,
                          decoration: InputDecoration(
                            hintText: L('Description (optional)', 'Descripción (opcional)'),
                            border: InputBorder.none,
                          ),
                        ),
                      ],
                    ),
                  )),

                  if (_type.allowsPhotos) ...[
                    const SizedBox(height: 20),
                    _sectionLabel(L('Photo (optional)', 'Foto (opcional)')),
                    _card(child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _saving ? null : () async {
                        final choice = await choosePhoto(context,
                            purpose: PhotoPurpose.point,
                            canRemove: _photo != null);
                        if (choice == null || !mounted) return;
                        setState(() =>
                            _photo = choice.removed ? null : choice.bytes);
                      },
                      child: _photo == null
                          ? Padding(
                              padding: EdgeInsets.all(16),
                              child: Row(children: [
                                Icon(Icons.add_a_photo_outlined,
                                    color: Colors.black54),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Text(L('Add a photo of the place', 'Agregar una foto del lugar'),
                                      style: TextStyle(fontSize: 16)),
                                ),
                              ]),
                            )
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: AspectRatio(
                                aspectRatio: 4 / 3,
                                child: Image.memory(_photo!, fit: BoxFit.cover),
                              ),
                            ),
                    )),
                  ],

                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],

                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.red,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _saving ? null : _submit,
                      child: _saving
                          ? const SizedBox(
                              width: 18, height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : Text(L('Save', 'Guardar'),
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
