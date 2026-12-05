import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../data/emby_live_tv.dart';
import '../../l10n/l10n.dart';
import '../core/clock_format.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'net_image.dart';

class ChannelLogo extends StatelessWidget {
  const ChannelLogo({super.key, required this.channel, required this.url, this.width = 110, this.height = 76});

  final TvChannel channel;
  final Uri? url;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final words = channel.name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final initials = words.take(2).map((w) => w[0].toUpperCase()).join();
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Zc.surfaceTop, borderRadius: BorderRadius.circular(10)),
      child: NetImage(
        url: url,
        width: width,
        fit: BoxFit.contain,
        fallback: Center(child: Text(initials, style: Zt.label.copyWith(color: Zc.textMuted))),
      ),
    );
  }
}

class RecordingDot extends StatelessWidget {
  const RecordingDot({super.key, this.series = false, this.size = 14});

  final bool series;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: series ? null : Zc.danger,
          shape: BoxShape.circle,
          border: series ? Border.all(color: Zc.danger, width: size / 5) : null,
        ),
      );
}

class ChannelCard extends StatelessWidget {
  const ChannelCard({
    super.key,
    required this.channel,
    required this.onSelect,
    this.onFocus,
    this.onPlay,
    this.autofocus = false,
    this.width = Zs.landscapeWidth,
  });

  final TvChannel channel;
  final VoidCallback onSelect;
  final VoidCallback? onFocus;
  final VoidCallback? onPlay;
  final bool autofocus;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tv = AppServicesScope.read(context).embyLiveTv;
    final l10n = context.l10n;
    final now = DateTime.now();
    final current = channel.current != null && channel.current!.isOn(now) ? channel.current : null;
    final art = current == null ? null : tv.programArt(current, width: (width * 1.5).round());
    final height = width * 9 / 16;
    final hm = ClockFormat.of(l10n.localeName);
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onSelect,
      onFocusChange: (f) => f ? onFocus?.call() : null,
      builder: (context, focused) => SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FocusFrame(
            focused: focused,
            scale: 1.06,
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(fit: StackFit.expand, children: [
                if (art != null)
                  NetImage(url: art, width: width, fallback: const ColoredBox(color: Zc.surface))
                else
                  const ColoredBox(color: Zc.surface),
                if (art != null)
                  Positioned(
                    left: 12,
                    top: 12,
                    child: ChannelLogo(channel: channel, url: tv.logo(channel), width: 86, height: 54),
                  )
                else
                  Center(child: ChannelLogo(channel: channel, url: tv.logo(channel), width: width * 0.5, height: height * 0.55)),
                if (current?.isRecording ?? false)
                  Positioned(right: 14, top: 14, child: RecordingDot(series: current!.isSeriesRecording)),
                if (focused && onPlay != null)
                  Center(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPlay,
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                        child: const Icon(Icons.play_arrow_rounded, size: 48, color: Colors.white),
                      ),
                    ),
                  ),
                if (current != null)
                  Positioned(left: 0, right: 0, bottom: 0, child: ProgressStrip(current.progress(now), height: 6)),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Text(current?.title ?? channel.name,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.label.copyWith(color: focused ? Zc.text : Zc.textMuted)),
          Text(
            [
              if (channel.number != null) channel.number,
              channel.name,
              if (current != null) '${hm.format(current.start)} - ${hm.format(current.end)}',
            ].join('  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Zt.caption,
          ),
        ]),
      ),
    );
  }
}
