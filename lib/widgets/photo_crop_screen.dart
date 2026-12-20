import '../localization.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Shape of the crop frame.
enum PhotoCropShape {
  /// Round frame (profile photos). The output is a square JPEG.
  circle,

  /// Square frame (the user's bike photo).
  square,

  /// 4:3 rounded rectangle (point photos, theft-report photos).
  landscape4x3,
}

extension on PhotoCropShape {
  /// Width / height of the frame.
  double get aspect => this == PhotoCropShape.landscape4x3 ? 4 / 3 : 1;
}

/// Shown, for photos other people will see, in the source menu and at the
/// bottom of the crop screen.
String get kCommunityPhotoNotice => L('This is a community space. Before uploading, make sure the photo doesn\'t show other people\'s faces and is respectful. Illegal or inappropriate content is removed and can get you banned from the app — and anyone can report a photo.', 'Este es un espacio colaborativo. Antes de enviar, revisa que la foto no muestre el rostro de otras personas y que sea respetuosa. El contenido ilegal o inapropiado se elimina y puede llevar a la expulsión de la app — y cualquier persona puede denunciar una foto.');

/// Small translucent box with a people icon and [kCommunityPhotoNotice].
class CommunityPhotoNotice extends StatelessWidget {
  /// True on a dark background (crop screen), false on a light one (menu).
  final bool dark;
  const CommunityPhotoNotice({super.key, this.dark = false});

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.white.withValues(alpha: 0.85) : Colors.black87;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.groups_outlined, size: 20, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(kCommunityPhotoNotice,
                style: TextStyle(fontSize: 12, height: 1.3, color: fg)),
          ),
        ],
      ),
    );
  }
}

/// Opens the full-screen "Ajuste a foto" screen for [bytes] (any format the
/// platform can decode). Returns the cropped JPEG, its longest side at most
/// [maxSize] px, or null when the user cancels.
Future<Uint8List?> showPhotoCropScreen(
  BuildContext context, {
  required Uint8List bytes,
  required PhotoCropShape shape,
  required int maxSize,
  bool showCommunityNotice = false,
}) {
  return Navigator.of(context, rootNavigator: true).push<Uint8List>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PhotoCropScreen(
        bytes: bytes,
        shape: shape,
        maxSize: maxSize,
        showCommunityNotice: showCommunityNotice,
      ),
    ),
  );
}

class _PhotoCropScreen extends StatefulWidget {
  final Uint8List bytes;
  final PhotoCropShape shape;
  final int maxSize;
  final bool showCommunityNotice;

  const _PhotoCropScreen({
    required this.bytes,
    required this.shape,
    required this.maxSize,
    required this.showCommunityNotice,
  });

  @override
  State<_PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<_PhotoCropScreen> {
  static const double _maxZoom = 6;
  static const Color _blue = Color(0xFF1A56DB);

  ui.Image? _image;
  bool _failed = false;
  bool _saving = false;

  /// Zoom on top of the "cover" scale, 1…6.
  double _zoom = 1;

  /// Image centre relative to the frame centre, in screen points.
  Offset _offset = Offset.zero;

  /// Frame rect inside the crop area, set on every layout.
  Rect _frame = Rect.zero;

  double _startZoom = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _decode() async {
    try {
      // Normalise first: applies the EXIF rotation and turns HEIC/WebP into
      // JPEG, and keeps very large photos to a sane size.
      Uint8List data = widget.bytes;
      try {
        data = await FlutterImageCompress.compressWithList(
          widget.bytes,
          minWidth: 3000,
          minHeight: 3000,
          quality: 95,
          format: CompressFormat.jpeg,
        );
      } catch (e) {
        debugPrint('PhotoCrop normalise: $e');
      }
      final codec = await ui.instantiateImageCodec(data);
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _image = frame.image);
    } catch (e) {
      debugPrint('PhotoCrop decode: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Screen points per image pixel at zoom 1 (photo just covers the frame).
  double get _baseScale {
    final img = _image!;
    return math.max(_frame.width / img.width, _frame.height / img.height);
  }

  double get _scale => _baseScale * _zoom;

  /// Keeps the photo covering the frame.
  Offset _clamp(Offset o, double zoom) {
    final img = _image!;
    final s = _baseScale * zoom;
    final maxX = math.max(0.0, (img.width * s - _frame.width) / 2);
    final maxY = math.max(0.0, (img.height * s - _frame.height) / 2);
    return Offset(o.dx.clamp(-maxX, maxX), o.dy.clamp(-maxY, maxY));
  }

  Rect get _imageRect {
    final img = _image!;
    final s = _scale;
    return Rect.fromCenter(
      center: _frame.center + _offset,
      width: img.width * s,
      height: img.height * s,
    );
  }

  void _onScaleStart(ScaleStartDetails d) {
    _startZoom = _zoom;
    _startOffset = _offset;
    _startFocal = d.localFocalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_image == null) return;
    final zoom = (_startZoom * d.scale).clamp(1.0, _maxZoom);
    // Zoom around the starting focal point, then follow the fingers.
    final ratio = zoom / _startZoom;
    final focalFromCenter = _startFocal - _frame.center;
    final offset = focalFromCenter -
        (focalFromCenter - _startOffset) * ratio +
        (d.localFocalPoint - _startFocal);
    setState(() {
      _zoom = zoom;
      _offset = _clamp(offset, zoom);
    });
  }

  Future<void> _usePhoto() async {
    final img = _image;
    if (img == null || _saving) return;
    setState(() => _saving = true);
    try {
      final s = _scale;
      final imgRect = _imageRect;
      final src = Rect.fromLTWH(
        (_frame.left - imgRect.left) / s,
        (_frame.top - imgRect.top) / s,
        _frame.width / s,
        _frame.height / s,
      ).intersect(Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()));

      final longest = math.max(src.width, src.height);
      final factor = longest > widget.maxSize ? widget.maxSize / longest : 1.0;
      final outW = math.max(1, (src.width * factor).round());
      final outH = math.max(1, (src.height * factor).round());

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        img,
        src,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(outW, outH);
      picture.dispose();
      final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
      cropped.dispose();
      if (png == null) throw StateError('toByteData returned null');

      final jpeg = await FlutterImageCompress.compressWithList(
        png.buffer.asUint8List(),
        minWidth: outW,
        minHeight: outH,
        quality: 85,
        format: CompressFormat.jpeg,
      );
      if (mounted) Navigator.of(context).pop(jpeg);
    } catch (e) {
      debugPrint('PhotoCrop crop: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(L('Couldn\'t prepare the photo.', 'No se pudo preparar la foto.'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 16),
            Text(L('Adjust photo', 'Ajusta la foto'),
                style: TextStyle(
                    color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(L('Drag and pinch to zoom', 'Arrastra y usa dos dedos para acercar'),
                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13)),
            const SizedBox(height: 8),
            // Clip so a zoomed photo never paints over the title or notice.
            Expanded(child: ClipRect(child: _cropArea())),
            if (widget.showCommunityNotice)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: CommunityPhotoNotice(dark: true),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: Text(L('Cancel', 'Cancelar'),
                        style: TextStyle(color: Colors.white, fontSize: 16)),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _image == null || _saving ? null : _usePhoto,
                    style: FilledButton.styleFrom(
                      backgroundColor: _blue,
                      disabledBackgroundColor: _blue.withValues(alpha: 0.4),
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : Text(L('Use photo', 'Usar foto'),
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cropArea() {
    if (_failed) {
      return Center(
        child: Text(L('Couldn\'t open the photo.', 'No se pudo abrir la foto.'),
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7))),
      );
    }
    if (_image == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return LayoutBuilder(builder: (context, c) {
      const margin = 20.0;
      final aspect = widget.shape.aspect;
      var w = c.maxWidth - margin * 2;
      var h = w / aspect;
      if (h > c.maxHeight - margin * 2) {
        h = c.maxHeight - margin * 2;
        w = h * aspect;
      }
      final frame = Rect.fromCenter(
          center: Offset(c.maxWidth / 2, c.maxHeight / 2), width: w, height: h);
      if (frame != _frame) {
        _frame = frame;
        _offset = _clamp(_offset, _zoom);
      }
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        child: CustomPaint(
          size: Size(c.maxWidth, c.maxHeight),
          painter: _CropPainter(
            image: _image!,
            imageRect: _imageRect,
            frame: _frame,
            shape: widget.shape,
          ),
        ),
      );
    });
  }
}

class _CropPainter extends CustomPainter {
  final ui.Image image;
  final Rect imageRect;
  final Rect frame;
  final PhotoCropShape shape;

  _CropPainter({
    required this.image,
    required this.imageRect,
    required this.frame,
    required this.shape,
  });

  Path _framePath() {
    switch (shape) {
      case PhotoCropShape.circle:
        return Path()..addOval(frame);
      case PhotoCropShape.square:
        return Path()..addRect(frame);
      case PhotoCropShape.landscape4x3:
        return Path()..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(16)));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      imageRect,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final framePath = _framePath();
    final dim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addPath(framePath, Offset.zero);
    canvas.drawPath(dim, Paint()..color = Colors.black.withValues(alpha: 0.6));
    canvas.drawPath(
      framePath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image || old.imageRect != imageRect || old.frame != frame || old.shape != shape;
}
