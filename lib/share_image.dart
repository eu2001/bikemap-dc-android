import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

// Turns a widget into a PNG and opens the system share sheet (Instagram,
// WhatsApp…). Used by "Resumo do mês" and "Cartaz de bike desaparecida".

/// PNG bytes of the [RepaintBoundary] behind [key], scaled so its width
/// becomes [outWidth] pixels.
Future<Uint8List?> captureBoundary(GlobalKey key, double outWidth) async {
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null || !boundary.hasSize) return null;
  final ratio = outWidth / boundary.size.width;
  final image = await boundary.toImage(pixelRatio: ratio);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data?.buffer.asUint8List();
}

/// Renders [child] off screen at [logicalSize] and returns its PNG, [outWidth]
/// pixels wide. The widget must not need network images (they would not
/// have loaded yet).
Future<Uint8List?> renderOffscreen(
  BuildContext context, {
  required Widget child,
  required Size logicalSize,
  required double outWidth,
}) async {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return null;
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      // Far outside the screen: painted, never seen.
      left: -10000,
      top: 0,
      width: logicalSize.width,
      height: logicalSize.height,
      child: IgnorePointer(
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: RepaintBoundary(key: key, child: child),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    // Two frames: layout + paint (and any local asset images decoding).
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await WidgetsBinding.instance.endOfFrame;
    return await captureBoundary(key, outWidth);
  } finally {
    entry.remove();
  }
}

/// Opens the share sheet with one PNG.
Future<void> sharePng(Uint8List bytes, String fileName, {Rect? origin}) async {
  await SharePlus.instance.share(ShareParams(
    files: [
      XFile.fromData(
        bytes,
        mimeType: 'image/png',
        name: fileName,
      ),
    ],
    fileNameOverrides: [fileName],
    sharePositionOrigin: origin,
  ));
}

/// Where the share sheet should point to on iPad (the tapped widget).
Rect? shareOrigin(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}
