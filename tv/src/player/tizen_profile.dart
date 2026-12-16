const _unlimited = 1000000000;

Map<String, Object?> buildTizenDeviceProfile(int maxBitrate) {
  final bitrate = maxBitrate > 0 ? maxBitrate : _unlimited;
  const video = 'h264,hevc,vp9,mpeg2video,mpeg4,vc1';
  const audio = 'aac,mp3,ac3,eac3,flac,vorbis,opus,pcm_s16le,pcm_s24le';
  return {
    'Name': 'Zerk Play (Samsung TV)',
    'MaxStreamingBitrate': bitrate,
    'MaxStaticBitrate': bitrate,
    'MusicStreamingTranscodingBitrate': 320000,
    'DirectPlayProfiles': [
      {'Type': 'Video', 'Container': 'mkv,mp4,m4v,mov,ts,m2ts,mpegts,avi,webm', 'VideoCodec': video, 'AudioCodec': audio},
      {'Type': 'Audio', 'Container': 'mp3,m4a,mp4,aac,flac,ogg,opus,wav', 'AudioCodec': audio},
    ],
    'TranscodingProfiles': [
      {
        'Type': 'Video',
        'Container': 'ts',
        'Protocol': 'hls',
        'Context': 'Streaming',
        'VideoCodec': 'hevc,h264',
        'AudioCodec': 'ac3,aac',
        'MaxAudioChannels': '6',
        'MinSegments': 1,
        'BreakOnNonKeyFrames': true,
      },
      {'Type': 'Audio', 'Container': 'mp3', 'Protocol': 'http', 'Context': 'Streaming', 'AudioCodec': 'mp3'},
    ],
    'ContainerProfiles': const <Object>[],
    'CodecProfiles': [
      {
        'Type': 'Video',
        'Codec': 'h264',
        'Conditions': [
          {'Condition': 'LessThanEqual', 'Property': 'VideoBitDepth', 'Value': '8', 'IsRequired': false},
        ],
      },
    ],
    'ResponseProfiles': const <Object>[],
    'SubtitleProfiles': [
      {'Format': 'vtt', 'Method': 'External'},
      for (final f in const ['pgs', 'pgssub', 'dvdsub', 'vobsub', 'dvbsub']) {'Format': f, 'Method': 'Encode'},
    ],
  };
}
