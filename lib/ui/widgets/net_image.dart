import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/log/logging_http_client.dart';
import '../core/effects.dart';
import '../core/tv_scale.dart';
import 'image_disk_cache.dart';

@immutable
class NetImageProvider extends ImageProvider<NetImageProvider> {
  const NetImageProvider(this.url, {this.decodeWidth});

  final Uri url;
  final int? decodeWidth;

  static final _client = LoggingHttpClient(tag: 'image', quiet: true);

  @override
  Future<NetImageProvider> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(NetImageProvider key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1,
      debugLabel: url.toString(),
    );
  }

  Future<ui.Codec> codec(ImageDecoderCallback decode) => _load(decode);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final cached = await readCachedImage(url);
    if (cached != null) {
      try {
        return await _decode(cached, decode);
      } catch (e) {
        debugPrint('[image] dropping unreadable cache entry for $url: $e');
        await forgetCachedImage(url);
      }
    }
    final bytes = await _download();
    final codec = await _decode(bytes, decode);
    writeCachedImage(url, bytes);
    return codec;
  }

  Future<ui.Codec> _decode(Uint8List bytes, ImageDecoderCallback decode) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer, getTargetSize: (w, h) {
      final target = decodeWidth;
      if (target == null || w <= target) return ui.TargetImageSize(width: w, height: h);
      return ui.TargetImageSize(width: target);
    });
  }

  static const _retryDelays = [Duration(milliseconds: 500), Duration(seconds: 1), Duration(seconds: 2)];

  Future<Uint8List> _download() async {
    for (var attempt = 0;; attempt++) {
      try {
        final res = await _client.get(url).timeout(const Duration(seconds: 20));
        if (res.statusCode == 200 && looksLikeImage(res.bodyBytes)) return res.bodyBytes;
        final retryable = res.statusCode == 408 || res.statusCode == 429 || res.statusCode >= 500;
        if (!retryable || attempt >= _retryDelays.length) {
          throw NetworkImageLoadException(statusCode: res.statusCode, uri: url);
        }
      } on NetworkImageLoadException {
        rethrow;
      } catch (_) {
        if (attempt >= _retryDelays.length) rethrow;
      }
      await Future<void>.delayed(_retryDelays[attempt]);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is NetImageProvider && other.url == url && other.decodeWidth == decodeWidth;

  @override
  int get hashCode => Object.hash(url, decodeWidth);
}

class NetImage extends StatelessWidget {
  const NetImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fallback,
    this.fadeDuration = const Duration(milliseconds: 260),
  });

  final Uri? url;

  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;
  final Widget? fallback;
  final Duration fadeDuration;

  @override
  Widget build(BuildContext context) {
    final u = url;
    if (u == null) return fallback ?? const SizedBox.shrink();
    final ratio = TvScale.decodeRatio(context);
    final decode = width == null ? null : (width! * ratio).round();
    return Image(
      image: NetImageProvider(u, decodeWidth: decode),
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, error, _) {
        debugPrint('[image] $u: $error');
        return fallback ?? const SizedBox.shrink();
      },
      frameBuilder: (context, child, frame, sync) {
        if (sync || Effects.reduced) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: fadeDuration,
          curve: Curves.easeOut,
          child: child,
        );
      },
    );
  }
}
