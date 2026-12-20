import '../localization.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/bike.dart';
import '../services/app_state.dart';
import '../widgets/profile_photo_picker.dart';

/// "Nova Bike" registration sheet — mirrors the iOS layout:
/// Cancelar header, large square photo placeholder with a blue camera badge,
/// Identificação card (Apelido*, Marca, Cor, Aro picker), Segurança
/// (Número de série), Detalhes adicionais textarea, blue Registrar button.
class AddBikeScreen extends StatefulWidget {
  /// Set to edit an existing bike ("Editar bike"); null registers a new one.
  final Bike? bike;
  const AddBikeScreen({super.key, this.bike});
  @override
  State<AddBikeScreen> createState() => _AddBikeScreenState();
}

class _AddBikeScreenState extends State<AddBikeScreen> {
  final _nickname = TextEditingController();
  final _brand = TextEditingController();
  final _color = TextEditingController();
  final _serial = TextEditingController();
  final _details = TextEditingController();
  String? _aro;
  Uint8List? _photo; // newly chosen (cropped) photo
  bool _removePhoto = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.bike != null;

  @override
  void initState() {
    super.initState();
    final b = widget.bike;
    if (b != null) {
      _nickname.text = b.nickname;
      _brand.text = b.brand;
      _color.text = b.color;
      _serial.text = b.serialNumber;
      _details.text = b.details;
      _aro = b.aro.isEmpty ? null : b.aro;
    }
  }

  String? get _currentUrl =>
      _removePhoto || _photo != null ? null : widget.bike?.imageUrl;

  static get _aros => ['20"', '24"', '26"', '27.5"', '29"', '700c', L('Other', 'Otro')];

  /// Camera or gallery, then crop (square), like BikeMap SJC.
  Future<void> _pickPhoto() async {
    final choice = await choosePhoto(context,
        purpose: PhotoPurpose.bike,
        canRemove: _photo != null || _currentUrl != null);
    if (choice == null || !mounted) return;
    setState(() {
      if (choice.removed) {
        _photo = null;
        _removePhoto = true;
      } else {
        _photo = choice.bytes;
        _removePhoto = false;
      }
    });
  }

  Future<void> _pickAro() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final a in _aros)
              ListTile(
                title: Text(a, style: const TextStyle(fontSize: 17)),
                trailing: _aro == a ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, a),
              ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _aro = picked);
  }

  Future<void> _submit() async {
    final name = _nickname.text.trim();
    if (name.isEmpty) {
      setState(() => _error = L('Enter a nickname for the bike.', 'Escribe un apodo para la bici.'));
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      final state = context.read<AppState>();
      final bike = widget.bike;
      if (bike != null) {
        await state.updateBike(
          bike,
          nickname: name,
          brand: _brand.text.trim(),
          color: _color.text.trim(),
          aro: _aro ?? '',
          serialNumber: _serial.text.trim(),
          details: _details.text.trim(),
          newImageBytes: _photo,
          removeImage: _removePhoto,
        );
        if (!mounted) return;
        Navigator.pop(context, true);
        return;
      }
      final List<int>? bytes = _photo;
      await state.addBike(
        nickname: name,
        brand: _brand.text.trim(),
        color: _color.text.trim(),
        aro: _aro ?? '',
        serialNumber: _serial.text.trim(),
        details: _details.text.trim(),
        imageBytes: bytes,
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
                    child: Text(_editing ? L('Edit bike', 'Editar bici') : L('New bike', 'Nueva bici'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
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
                  // Photo placeholder
                  Center(child: _photoBox()),

                  const SizedBox(height: 28),
                  _sectionLabel(L('Identification', 'Identificación')),
                  _card(child: Column(children: [
                    _field(_nickname, L('Bike nickname *', 'Apodo de la bici *')),
                    const Divider(height: 1, indent: 14),
                    _field(_brand, L('Brand (e.g. Trek, Specialized, Scott…)', 'Marca (ej: Trek, Specialized, Scott…)')),
                    const Divider(height: 1, indent: 14),
                    _field(_color, 'Color'),
                    const Divider(height: 1, indent: 14),
                    InkWell(
                      onTap: _pickAro,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(L('Wheel size', 'Rodada'),
                                  style: TextStyle(fontSize: 16)),
                            ),
                            Text(_aro ?? L('Select', 'Seleccionar'),
                                style: TextStyle(
                                    fontSize: 16,
                                    color: _aro == null
                                        ? Colors.black54
                                        : Colors.black87)),
                            const SizedBox(width: 6),
                            const Icon(Icons.unfold_more,
                                size: 18, color: Colors.black54),
                          ],
                        ),
                      ),
                    ),
                  ])),

                  const SizedBox(height: 20),
                  _sectionLabel(L('Security', 'Seguridad')),
                  _card(child: _field(_serial, L('Serial number', 'Número de serie'))),

                  const SizedBox(height: 20),
                  _sectionLabel(L('Additional details', 'Detalles adicionales')),
                  _card(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      controller: _details,
                      maxLines: 4, minLines: 3,
                      decoration: InputDecoration(
                        hintText: L('E.g. marks, stickers, special parts…', 'Ej: marcas, calcomanías, componentes especiales…'),
                        border: InputBorder.none,
                      ),
                    ),
                  )),

                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],

                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF3B82F6),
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
                          : Text(_editing ? L('Save', 'Guardar') : L('Register bike', 'Registrar bici'),
                              style: const TextStyle(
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

  Widget _photoBox() {
    return GestureDetector(
      onTap: _pickPhoto,
      child: SizedBox(
        width: 160, height: 160,
        child: Stack(
          children: [
            Container(
              width: 160, height: 160,
              decoration: BoxDecoration(
                color: const Color(0xFFE5E5EA),
                borderRadius: BorderRadius.circular(20),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: _photo != null
                  ? Image.memory(_photo!, fit: BoxFit.cover,
                      width: 160, height: 160)
                  : _currentUrl != null
                      ? Image.network(_currentUrl!, fit: BoxFit.cover,
                          width: 160, height: 160,
                          errorBuilder: (_, __, ___) => const Icon(
                              Icons.pedal_bike,
                              size: 72, color: Colors.black45))
                      : const Icon(Icons.pedal_bike,
                          size: 72, color: Colors.black45),
            ),
            Positioned(
              right: 6, bottom: 6,
              child: Container(
                width: 36, height: 36,
                decoration: const BoxDecoration(
                  color: Color(0xFF0A66C2),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.photo_camera,
                    color: Colors.white, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String hint) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: TextField(
        controller: c,
        decoration: InputDecoration(
          hintText: hint, border: InputBorder.none,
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
