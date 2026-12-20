import '../localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'photo_crop_screen.dart';

export 'photo_crop_screen.dart' show kCommunityPhotoNotice, CommunityPhotoNotice, PhotoCropShape;

/// What the user chose in [choosePhoto].
class PhotoChoice {
  /// A cropped JPEG ready to upload.
  final Uint8List? bytes;

  /// True when the user tapped "Remover foto".
  final bool removed;

  const PhotoChoice.photo(Uint8List this.bytes) : removed = false;
  const PhotoChoice.removed() : bytes = null, removed = true;
}

/// Where a photo is going; sets the menu title, camera, crop frame, output
/// size and whether the community rules are shown.
enum PhotoPurpose {
  /// The user's own profile photo: front camera, round crop, ≤ 800 px.
  profile('Profile photo‖Foto de perfil', PhotoCropShape.circle, 800, true, false),

  /// A photo of a map point (new point or an existing point's card).
  point('Place photo‖Foto del lugar', PhotoCropShape.landscape4x3, 1600, false, true),

  /// The user's own bike, in "Minhas bikes".
  bike('Bike photo‖Foto de la bici', PhotoCropShape.square, 1600, false, false),

  /// The bike photo attached to a theft report (seen by everyone).
  theftReport('Bike photo‖Foto de la bici', PhotoCropShape.landscape4x3, 1600, false, true);

  final String _title;
  String get title => Lx(_title);
  final PhotoCropShape shape;
  final int maxSize;
  final bool frontCamera;
  final bool community;

  const PhotoPurpose(this._title, this.shape, this.maxSize, this.frontCamera, this.community);
}

enum _PhotoSource { camera, gallery, files, remove }

/// The one "add a photo" flow used across the app: a menu (take a picture,
/// gallery, image file from Files, optionally remove), then the crop screen.
/// Returns null when the user cancels at any step.
Future<PhotoChoice?> choosePhoto(
  BuildContext context, {
  required PhotoPurpose purpose,
  bool canRemove = false,
}) async {
  final source = await showModalBottomSheet<_PhotoSource>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: Text(purpose.title,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(L('Take photo', 'Tomar foto')),
            onTap: () => Navigator.pop(ctx, _PhotoSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(L('Choose from library', 'Elegir de la galería')),
            onTap: () => Navigator.pop(ctx, _PhotoSource.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(L('Choose file', 'Elegir archivo')),
            onTap: () => Navigator.pop(ctx, _PhotoSource.files),
          ),
          if (canRemove)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: Text(L('Remove photo', 'Quitar foto'), style: TextStyle(color: Colors.red)),
              onTap: () => Navigator.pop(ctx, _PhotoSource.remove),
            ),
          const Divider(height: 1),
          ListTile(
            title: Text(L('Cancel', 'Cancelar'),
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w600)),
            onTap: () => Navigator.pop(ctx),
          ),
        ],
      ),
    ),
  );
  if (source == null) return null;
  if (source == _PhotoSource.remove) return const PhotoChoice.removed();

  // Point and theft photos are seen by everyone: show the community rules
  // after the source is picked, before the camera / gallery / Files opens.
  if (purpose.community) {
    if (!context.mounted) return null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Community space', 'Espacio colaborativo')),
        content: Text(kCommunityPhotoNotice),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L('Got it', 'Entendido'))),
        ],
      ),
    );
    if (ok != true) return null;
  }

  Uint8List? raw;
  try {
    switch (source) {
      case _PhotoSource.camera:
      case _PhotoSource.gallery:
        final file = await ImagePicker().pickImage(
          source: source == _PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
          preferredCameraDevice: purpose.frontCamera ? CameraDevice.front : CameraDevice.rear,
          // Leave room to zoom in on the crop screen.
          maxWidth: 3000,
          maxHeight: 3000,
          imageQuality: 95,
        );
        raw = await file?.readAsBytes();
      case _PhotoSource.files:
        // A custom list (not FileType.image) so iPhone opens the Files app
        // instead of the photo library.
        final files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['jpg', 'jpeg', 'png', 'heic', 'heif', 'webp'],
        );
        if (files.isNotEmpty) raw = await files.first.xFile.readAsBytes();
      case _PhotoSource.remove:
        break;
    }
  } on PlatformException catch (e) {
    debugPrint('choosePhoto: $e');
    if (context.mounted) {
      final msg = source == _PhotoSource.camera
          ? L('Couldn\'t open the camera. Check the permission in Settings.', 'No se pudo abrir la cámara. Revisa el permiso en Ajustes.')
          : L('Couldn\'t open the photo.', 'No se pudo abrir la foto.');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    }
    return null;
  }
  if (raw == null || !context.mounted) return null;

  final cropped = await showPhotoCropScreen(
    context,
    bytes: raw,
    shape: purpose.shape,
    maxSize: purpose.maxSize,
    showCommunityNotice: purpose.community,
  );
  return cropped == null ? null : PhotoChoice.photo(cropped);
}

/// Round photo button used on the signup and welcome screens: shows the
/// chosen photo, or a camera placeholder inviting the user to add one.
class ProfilePhotoButton extends StatelessWidget {
  final Uint8List? photo;
  final VoidCallback? onTap;
  final double size;

  const ProfilePhotoButton({super.key, required this.photo, this.onTap, this.size = 96});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.grey.shade100,
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: photo != null
                      ? Image.memory(photo!, fit: BoxFit.cover)
                      : Icon(Icons.person, size: size * 0.55, color: Colors.grey.shade400),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
                    child: const Icon(Icons.photo_camera, size: 18, color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(photo == null ? L('Add photo', 'Agregar foto') : L('Change photo', 'Cambiar foto'),
                style: const TextStyle(fontSize: 13, color: Colors.green, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
