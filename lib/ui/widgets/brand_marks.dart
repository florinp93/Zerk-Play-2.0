import 'package:flutter/material.dart';

import '../../data/brands.dart';

export '../../data/brands.dart';

class BrandMark extends StatelessWidget {
  const BrandMark(this.brand, {super.key, this.height = 24, this.muted = false, this.semanticLabel});

  final Brand brand;
  final double height;
  final bool muted;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Image.asset(
        brand.asset,
        height: height,
        width: height * brand.aspect,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: semanticLabel,
        color: brand.tint ? Colors.white : (muted ? const Color(0xFF9A9AA6) : null),
        colorBlendMode: brand.tint ? BlendMode.srcIn : BlendMode.saturation,
      );
}
