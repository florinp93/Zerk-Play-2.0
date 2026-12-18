import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/emby/models/media_source.dart';
import 'package:zerk_play/playback/font_attachments.dart';

MediaStream attachment(int index, {String? codec, String? mime, String? path, String? title}) => MediaStream.fromJson({
      'Index': index,
      'Type': 'Attachment',
      'Codec': codec,
      'MimeType': mime,
      'Path': path,
      'Title': title,
    });

MediaSourceInfo source(List<MediaStream> streams) => MediaSourceInfo(id: 'src', streams: streams, chapters: const []);

void main() {
  test('only font attachments count', () {
    expect(isFontAttachment(attachment(5, codec: 'ttf')), isTrue);
    expect(isFontAttachment(attachment(6, mime: 'application/x-truetype-font')), isTrue);
    expect(isFontAttachment(attachment(7, title: 'Arial.OTF')), isTrue);
    expect(isFontAttachment(attachment(8, codec: 'jpg', mime: 'image/jpeg', title: 'cover.jpg')), isFalse);
    expect(isFontAttachment(MediaStream.fromJson({'Index': 1, 'Type': 'Subtitle', 'Codec': 'ttf'})), isFalse);
  });

  test('the file cap keeps the first 40 fonts', () {
    final all = [for (var i = 0; i < 60; i++) attachment(i, codec: 'ttf')];
    expect(fontAttachments(source(all)), hasLength(maxFontFiles));
  });

  test('routes differ between Emby and Jellyfin', () {
    final s = attachment(7, codec: 'ttf');
    expect(fontAttachmentPath('42', 'src', s, jellyfin: false), '/Videos/42/src/Attachments/7/Stream');
    expect(fontAttachmentPath('42', 'src', s, jellyfin: true), '/Videos/42/src/Attachments/7');
  });

  test('file names are safe and carry an extension', () {
    expect(fontFileName(attachment(5, codec: 'ttf', title: 'Open Sans.ttf')), '5_Open Sans.ttf');
    expect(fontFileName(attachment(6, codec: 'otf', path: r'C:\x\..\font:1')), '6_font_1.otf');
    expect(fontFileName(attachment(7)), '7_font.ttf');
  });

  test('the byte cap drops what does not fit', () {
    expect(capFontBytes([30, 40, 20, 10], (n) => n, limit: 60), [30, 20, 10]);
  });
}
