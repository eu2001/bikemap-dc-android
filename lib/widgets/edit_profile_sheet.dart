import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../moderation.dart' show ProfileAvatar;
import '../services/app_state.dart';
import 'profile_photo_picker.dart';

/// Avatars shipped in assets/avatars.
const _avatars = [
  'bemtevi', 'bobcat', 'caxinguele', 'gamba', 'jacare',
  'lobo', 'preguica', 'sussuarana', 'tamandua', 'tucano',
];

String _avatarAsset(String id) => 'assets/avatars/$id.png';

/// "Editar perfil": uploaded photo (camera / gallery / Files + round crop)
/// or one of the animal avatars. Ported from BikeMap SJC.
class EditProfileSheet extends StatefulWidget {
  const EditProfileSheet({super.key});

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  late String _avatar;
  String? _avatarUrl;
  bool _saving = false;
  bool _photoBusy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final p = context.read<AppState>().currentProfile;
    _avatar = p?.avatar ?? 'bobcat';
    _avatarUrl = p?.avatarUrl;
  }

  Future<void> _pickPhoto() async {
    final choice = await choosePhoto(context,
        purpose: PhotoPurpose.profile, canRemove: _avatarUrl != null);
    if (choice == null || !mounted) return;
    if (choice.removed) return _removePhoto();
    setState(() => _photoBusy = true);
    final url = await context.read<AppState>().uploadAvatarPhoto(choice.bytes!);
    if (!mounted) return;
    setState(() {
      _photoBusy = false;
      if (url != null) {
        _avatarUrl = url;
        _error = '';
      } else {
        _error = L('Couldn\'t upload the photo. Try again.', 'No se pudo subir la foto. Inténtalo de nuevo.');
      }
    });
  }

  Future<void> _removePhoto() async {
    setState(() => _photoBusy = true);
    try {
      await context.read<AppState>().clearAvatarPhoto();
      if (mounted) setState(() { _avatarUrl = null; _photoBusy = false; });
    } catch (_) {
      if (mounted) {
        setState(() {
          _photoBusy = false;
          _error = L('Couldn\'t remove the photo.', 'No se pudo quitar la foto.');
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() { _saving = true; _error = ''; });
    try {
      final state = context.read<AppState>();
      await state.updateProfile(
          username: state.currentProfile?.username ?? '', avatar: _avatar);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = L('Error saving. Try again.', 'Error al guardar. Inténtalo de nuevo.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(
            24, 16, 24, 24 + MediaQuery.of(context).padding.bottom),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(L('Edit profile', 'Editar perfil'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context)),
                ],
              ),
              const SizedBox(height: 12),
              Text(L('Profile photo', 'Foto de perfil'),
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    height: 68,
                    child: _photoBusy
                        ? const Center(
                            child: SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(strokeWidth: 2)))
                        : ProfileAvatar(
                            avatarUrl: _avatarUrl, assetAvatar: _avatar, size: 66),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _photoBusy ? null : _pickPhoto,
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: Text(
                              _avatarUrl == null ? L('Add photo', 'Agregar foto') : L('Change photo', 'Cambiar foto')),
                        ),
                        if (_avatarUrl != null)
                          TextButton.icon(
                            onPressed: _photoBusy ? null : _removePhoto,
                            icon: const Icon(Icons.delete_outline,
                                size: 18, color: Colors.red),
                            label: Text(L('Remove photo', 'Quitar foto'),
                                style: TextStyle(color: Colors.red)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Text('Avatar', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                _avatarUrl != null
                    ? L('Your photo is being used. The avatar below shows if you remove the photo.', 'Se está usando tu foto. El avatar de abajo aparece si quitas la foto.')
                    : L('No photo? Pick an avatar for your profile.', '¿Sin foto? Elige un avatar para tu perfil.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _avatars.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5, crossAxisSpacing: 8, mainAxisSpacing: 8),
                itemBuilder: (_, i) {
                  final id = _avatars[i];
                  final sel = _avatar == id;
                  return GestureDetector(
                    onTap: () => setState(() => _avatar = id),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: sel ? Colors.blue : Colors.transparent, width: 3),
                      ),
                      child: CircleAvatar(backgroundImage: AssetImage(_avatarAsset(id))),
                    ),
                  );
                },
              ),
              if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0A66C2),
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12))),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : Text(L('Save', 'Guardar'),
                        style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
