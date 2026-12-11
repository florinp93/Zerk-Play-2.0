import 'package:flutter/material.dart';

import '../../playback/versions.dart';
import '../theme/tokens.dart';
import 'brand_marks.dart';

class MediaBadges extends StatelessWidget {
  const MediaBadges(this.info, {super.key, this.trailing = const []});

  final VersionInfo info;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final hdr = info.hdr;
    final audio = info.bestAudio;
    return Wrap(spacing: 24, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Icon(
        switch (info.resolution) {
          '2160p' => Icons.four_k_rounded,
          '1080p' || '720p' => Icons.hd_rounded,
          _ => Icons.sd_rounded,
        },
        size: 38,
        color: Zc.text,
      ),
      if (hdr != null)
        switch (hdr) {
          'Dolby Vision' => const BrandMark(Brand.dolbyVision, height: 20, semanticLabel: 'Dolby Vision'),
          'HDR10' => const BrandMark(Brand.hdr10, height: 26, semanticLabel: 'HDR10'),
          'HDR10+' => const BrandMark(Brand.hdr10Plus, height: 24, semanticLabel: 'HDR10+'),
          _ => _Badge(icon: Icons.hdr_on_rounded, label: hdr),
        },
      if (audio != null) _audio(audio),
      ...trailing,
    ]);
  }

  static Widget _audio(String audio) {
    final channels = RegExp(r'\d\.\d$').firstMatch(audio)?.group(0);
    final (brand, height) = switch (audio) {
      'Atmos' => (Brand.dolbyAtmos, 20.0),
      'DTS:X' => (Brand.dtsX, 26.0),
      _ when audio.startsWith('TrueHD') => (Brand.dolbyTrueHd, 26.0),
      _ when audio.startsWith('DTS-HD MA') => (Brand.dtsHdMa, 28.0),
      _ when audio.startsWith('DD+') => (Brand.dolbyDigitalPlus, 26.0),
      _ => (null, 0.0),
    };
    if (brand == null) {
      return _Badge(
        icon: channels == '5.1' || channels == '7.1' ? Icons.surround_sound_rounded : Icons.speaker_rounded,
        label: audio,
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      BrandMark(brand, height: height, semanticLabel: audio),
      if (channels != null && channels != '2.0') ...[
        const SizedBox(width: 12),
        Text(channels, style: Zt.meta.copyWith(color: Zc.text, fontWeight: FontWeight.w600)),
      ],
    ]);
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 30, color: Zc.text),
        const SizedBox(width: 8),
        Text(label, style: Zt.meta.copyWith(color: Zc.text, fontWeight: FontWeight.w600)),
      ]);
}
