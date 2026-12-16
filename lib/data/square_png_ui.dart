import 'dart:typed_data';
import 'dart:ui' as ui;

Future<Uint8List> squarePng(Uint8List bytes, int size) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  final side = image.width < image.height ? image.width : image.height;
  final src = ui.Rect.fromLTWH((image.width - side) / 2, (image.height - side) / 2, side.toDouble(), side.toDouble());
  final out = side < size ? side : size;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(image, src, ui.Rect.fromLTWH(0, 0, out.toDouble(), out.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high);
  final scaled = await recorder.endRecording().toImage(out, out);
  final data = await scaled.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  scaled.dispose();
  return data!.buffer.asUint8List();
}
