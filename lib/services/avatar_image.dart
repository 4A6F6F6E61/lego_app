import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Center-crops [bytes] (any format Flutter can decode) to a square of at most [size] px and encodes it as PNG.
///
/// Doing this in the app gives the same small result on every platform (image_picker only resizes on mobile), and
/// keeps uploads well below the avatar bucket's 2 MB limit.
Future<Uint8List> prepareAvatar(Uint8List bytes, {int size = 512}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final source = (await codec.getNextFrame()).image;
  try {
    final side = math.min(source.width, source.height).toDouble();
    final out = math.min(size.toDouble(), side);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      source,
      ui.Rect.fromLTWH((source.width - side) / 2, (source.height - side) / 2, side, side),
      ui.Rect.fromLTWH(0, 0, out, out),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final image = await recorder.endRecording().toImage(out.round(), out.round());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  } finally {
    source.dispose();
    codec.dispose();
  }
}
