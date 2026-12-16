enum Brand {
  dolbyAtmos('dolby_atmos', 680 / 96, tint: true),
  dolbyDigitalPlus('dolby_ddp', 248 / 87, tint: true),
  dolbyTrueHd('dolby_truehd', 384 / 96, tint: true),
  dolbyVision('dolby_vision', 647 / 96, tint: true),
  dtsHdMa('dts_hdma', 262 / 79),
  dtsX('dts_x', 262 / 96, tint: true),
  hdr10('hdr10', 266 / 93, tint: true),
  hdr10Plus('hdr10plus', 310 / 74),
  imdb('imdb', 190 / 96),
  metacritic('metacritic', 1),
  rtAudience('rt_audience', 71 / 93),
  rtFresh('rt_fresh', 89 / 92),
  rtRotten('rt_rotten', 97 / 93),
  tmdb('tmdb', 133 / 96);

  const Brand(this.file, this.aspect, {this.tint = false});

  final String file;
  final double aspect;
  final bool tint;

  String get asset => 'assets/brands/$file.png';
}
