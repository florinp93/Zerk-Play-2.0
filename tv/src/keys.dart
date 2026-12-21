import 'package:web/web.dart' as web;

enum Key { up, down, left, right, enter, back, exit, playPause, play, pause, stop, fastForward, rewind, channelUp, channelDown }

Key? remoteKey(web.KeyboardEvent e) => switch (e.key) {
      'ArrowUp' => Key.up,
      'ArrowDown' => Key.down,
      'ArrowLeft' => Key.left,
      'ArrowRight' => Key.right,
      'Enter' || ' ' => Key.enter,
      'Escape' || 'Backspace' || 'BrowserBack' || 'GoBack' => Key.back,
      'XF86Exit' || 'Exit' => Key.exit,
      'MediaPlayPause' => Key.playPause,
      'MediaPlay' => Key.play,
      'MediaPause' => Key.pause,
      'MediaStop' => Key.stop,
      'MediaFastForward' => Key.fastForward,
      'MediaRewind' => Key.rewind,
      'ChannelUp' => Key.channelUp,
      'ChannelDown' => Key.channelDown,
      _ => switch (e.keyCode) {
          38 => Key.up,
          40 => Key.down,
          37 => Key.left,
          39 => Key.right,
          13 => Key.enter,
          10009 || 461 || 8 || 27 => Key.back,
          10182 => Key.exit,
          10252 || 179 => Key.playPause,
          415 => Key.play,
          19 => Key.pause,
          413 => Key.stop,
          417 => Key.fastForward,
          412 => Key.rewind,
          427 => Key.channelUp,
          428 => Key.channelDown,
          _ => null,
        },
    };

bool isMediaKey(Key key) => key.index >= Key.playPause.index;
