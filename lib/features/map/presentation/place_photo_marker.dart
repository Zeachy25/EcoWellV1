import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../domain/green_space.dart';
import 'map_helpers.dart';

const double _markerPixelSize = 96;
const double _markerLogicalSize = 44;
const double _markerBorderWidth = 4;

String? normalizedPhotoUrl(String? url) {
  final trimmed = url?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

String? placePhotoUrl(GreenSpace space) => normalizedPhotoUrl(space.photoUrl);

Future<BitmapDescriptor> buildCategoryMarkerIcon(
  IconData icon, {
  required double devicePixelRatio,
}) async {
  final rendered = await _renderMarkerImage(null, icon);
  return _descriptor(await _encodePng(rendered), devicePixelRatio);
}

Future<BitmapDescriptor?> loadPhotoMarkerIcon(
  String url, {
  required double devicePixelRatio,
}) async {
  try {
    final manager = CachedNetworkImageProvider.defaultCacheManager;
    final cached = await manager.getFileFromCache(url);
    final file = cached?.file ?? await manager.getSingleFile(url);
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 192);
    ui.Image? source;
    try {
      final frame = await codec.getNextFrame();
      source = frame.image;
      final rendered = await _renderMarkerImage(source, null);
      return _descriptor(await _encodePng(rendered), devicePixelRatio);
    } finally {
      source?.dispose();
      codec.dispose();
    }
  } catch (e) {
    logDebug('Place marker photo error for $url: $e');
    return null;
  }
}

class PlacePhotoAvatar extends StatelessWidget {
  const PlacePhotoAvatar({super.key, required this.space, this.radius = 20});

  final GreenSpace space;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = placePhotoUrl(space);
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.mintGreen,
      foregroundImage: url == null ? null : CachedNetworkImageProvider(url),
      child: Icon(
        categoryIcon(space.category),
        color: Colors.white,
        size: radius,
      ),
    );
  }
}

Future<ui.Image> _renderMarkerImage(ui.Image? photo, IconData? icon) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final center = _markerPixelSize / 2;
  final radius = center - _markerBorderWidth;

  if (photo != null) {
    canvas.save();
    canvas.clipPath(
      Path()..addOval(
        Rect.fromCircle(center: Offset(center, center), radius: radius),
      ),
    );
    canvas.drawImageRect(
      photo,
      _centerSquare(photo),
      Rect.fromLTWH(
        _markerBorderWidth,
        _markerBorderWidth,
        radius * 2,
        radius * 2,
      ),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  } else {
    canvas.drawCircle(
      Offset(center, center),
      radius,
      Paint()..color = AppColors.primaryGreen,
    );
    final glyph = icon ?? Icons.nature;
    final painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(glyph.codePoint),
        style: TextStyle(
          fontFamily: glyph.fontFamily,
          package: glyph.fontPackage,
          fontSize: radius,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(center - painter.width / 2, center - painter.height / 2),
    );
  }

  canvas.drawCircle(
    Offset(center, center),
    radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white
      ..strokeWidth = _markerBorderWidth,
  );

  final picture = recorder.endRecording();
  final image = await picture.toImage(
    _markerPixelSize.toInt(),
    _markerPixelSize.toInt(),
  );
  picture.dispose();
  return image;
}

Rect _centerSquare(ui.Image image) {
  final side = image.width < image.height ? image.width : image.height;
  return Rect.fromLTWH(
    ((image.width - side) / 2).toDouble(),
    ((image.height - side) / 2).toDouble(),
    side.toDouble(),
    side.toDouble(),
  );
}

Future<Uint8List> _encodePng(ui.Image image) async {
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  if (byteData == null) throw StateError('Could not encode marker image');
  return byteData.buffer.asUint8List(
    byteData.offsetInBytes,
    byteData.lengthInBytes,
  );
}

BitmapDescriptor _descriptor(Uint8List bytes, double devicePixelRatio) {
  return BitmapDescriptor.bytes(
    bytes,
    width: _markerLogicalSize,
    height: _markerLogicalSize,
    imagePixelRatio: devicePixelRatio,
  );
}
