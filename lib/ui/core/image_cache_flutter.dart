import 'package:flutter/painting.dart';

void setImageCacheBytes(int bytes) => PaintingBinding.instance.imageCache.maximumSizeBytes = bytes;
