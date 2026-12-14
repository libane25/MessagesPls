import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class _Cue {
  final Duration start;
  final Duration end;
  final String text;
  const _Cue(this.start, this.end, this.text);
}

/// Fullscreen player (libmpv via media_kit, so MKV works): tap controls,
/// seek, ±10s, speed, consistent aspect modes, brightness/volume swipes,
/// external .srt/.vtt subtitles with size + delay, resume saving, PiP.
class PlayerScreen extends StatefulWidget {
  final String url;
  final String title;
  final MetaItem? meta;
  final String? episodeId;
  final int startPositionSec;
  final List<SubtitleOption> subtitleOptions;

  const PlayerScreen({
    super.key,
    required this.url,
    required this.title,
    this.meta,
    this.episodeId,
    this.startPositionSec = 0,
    this.subtitleOptions = const [],
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _channel = MethodChannel('cinefinder/system');
  static const _aspectModes = ['Fit', 'Fill', 'Stretch', '16:9', '4:3'];
  static const _rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  late final Player _player;
  late final VideoController _controller;
  final List<StreamSubscription<dynamic>> _subs = [];

  bool _showControls = true;
  bool _playing = false;
  bool _buffering = true;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _rate = 1.0;
  String _aspect = 'Fit';
  double _brightness = 0.6;
  double _volume = 100;
  String? _indicator;
  Timer? _hideTimer;
  Timer? _indicatorTimer;
  Timer? _saveTimer;
  bool _seekedToStart = false;

  List<_Cue> _cues = const [];
  String? _subtitleLabel;
  double _subtitleSize = 20;
  double _subtitleDelay = 0; // seconds, + = subtitles later

  @override
  void initState() {
    super.initState();
    _aspect = _aspectModes.contains(Store.instance.aspectMode)
        ? Store.instance.aspectMode
        : 'Fit';
    _player = Player();
    _controller = VideoController(_player);
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WakelockPlus.enable();

    _subs.add(_player.stream.playing.listen((v) {
      if (mounted) setState(() => _playing = v);
    }));
    _subs.add(_player.stream.buffering.listen((v) {
      if (mounted) setState(() => _buffering = v);
    }));
    _subs.add(_player.stream.position.listen((v) {
      if (mounted) setState(() => _position = v);
    }));
    _subs.add(_player.stream.duration.listen((v) async {
      if (mounted) setState(() => _duration = v);
      if (!_seekedToStart && v > Duration.zero && widget.startPositionSec > 5) {
        _seekedToStart = true;
        await _player.seek(Duration(seconds: widget.startPositionSec));
      }
    }));
    _subs.add(_player.stream.error.listen((e) {
      if (mounted) _showIndicator('Playback error: $e');
    }));

    _player.open(Media(widget.url));
    _scheduleHide();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _save());
  }

  void _save() {
    final meta = widget.meta;
    if (meta == null || _duration.inSeconds <= 0) return;
    Store.instance.saveProgress(ContinueEntry(
      id: meta.id,
      type: meta.type,
      name: meta.name,
      poster: meta.poster,
      background: meta.background,
      positionSec: _position.inSeconds,
      durationSec: _duration.inSeconds,
      streamUrl: widget.url.startsWith('http') ? widget.url : null,
      episodeId: widget.episodeId,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  @override
  void dispose() {
    _save();
    _hideTimer?.cancel();
    _indicatorTimer?.cancel();
    _saveTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    WakelockPlus.disable();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _playing) setState(() => _showControls = false);
    });
  }

  void _showIndicator(String text) {
    if (!mounted) return;
    setState(() => _indicator = text);
    _indicatorTimer?.cancel();
    _indicatorTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _indicator = null);
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  Future<void> _seekBy(int seconds) async {
    final target = _position + Duration(seconds: seconds);
    await _player.seek(target < Duration.zero ? Duration.zero : target);
    _showIndicator(seconds > 0 ? '+${seconds}s' : '${seconds}s');
  }

  BoxFit get _fit => switch (_aspect) {
        'Fill' => BoxFit.cover,
        'Stretch' => BoxFit.fill,
        _ => BoxFit.contain,
      };

  double? get _aspectRatio => switch (_aspect) {
        '16:9' => 16 / 9,
        '4:3' => 4 / 3,
        _ => null,
      };

  String? get _currentCue {
    if (_cues.isEmpty) return null;
    final t =
        _position - Duration(milliseconds: (_subtitleDelay * 1000).round());
    for (final cue in _cues) {
      if (t >= cue.start && t <= cue.end) return cue.text;
      if (cue.start > t) break;
    }
    return null;
  }

  Future<void> _loadSubtitleText(String text, String label) async {
    if (!mounted) return;
    final cues = _parseSubtitles(text);
    setState(() {
      _cues = cues;
      _subtitleLabel = label;
    });
    _showIndicator(
        cues.isEmpty ? 'No cues in subtitle file' : 'Subtitles: $label');
  }

  List<_Cue> _parseSubtitles(String text) {
    final cues = <_Cue>[];
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final blocks = normalized.split(RegExp(r'\n\s*\n'));
    final timeRe = RegExp(
        r'(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})');
    Duration parse(Match m, int o) => Duration(
          hours: int.parse(m.group(o)!),
          minutes: int.parse(m.group(o + 1)!),
          seconds: int.parse(m.group(o + 2)!),
          milliseconds: int.parse(m.group(o + 3)!.padRight(3, '0')),
        );
    for (final block in blocks) {
      final m = timeRe.firstMatch(block);
      if (m == null) continue;
      final lines = block
          .split('\n')
          .where((l) => !timeRe.hasMatch(l) && int.tryParse(l.trim()) == null)
          .map((l) => l.replaceAll(RegExp(r'<[^>]+>'), '').trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;
      cues.add(_Cue(parse(m, 1), parse(m, 5), lines.join('\n')));
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  Future<void> _pickSubtitleFile() async {
    try {
      final file = await FilePicker.pickFile();
      final path = file?.path;
      if (path == null) return;
      final text = await File(path).readAsString();
      await _loadSubtitleText(text, path.split('/').last);
    } catch (e) {
      _showIndicator('Could not read subtitle file');
    }
  }

  void _subtitleMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, sheetSetState) => SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const ListTile(
                  title: Text('Subtitles',
                      style: TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 18))),
              ListTile(
                leading: const Icon(Icons.subtitles_off_outlined),
                title: const Text('Off'),
                trailing: _cues.isEmpty ? const Icon(Icons.check) : null,
                onTap: () {
                  setState(() {
                    _cues = const [];
                    _subtitleLabel = null;
                  });
                  Navigator.pop(ctx);
                },
              ),
              for (final opt in widget.subtitleOptions)
                ListTile(
                  leading: const Icon(Icons.subtitles_outlined),
                  title: Text(opt.label),
                  trailing: _subtitleLabel == opt.label
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    try {
                      final res = await http.get(Uri.parse(opt.url));
                      await _loadSubtitleText(
                          utf8.decode(res.bodyBytes, allowMalformed: true),
                          opt.label);
                    } catch (_) {
                      _showIndicator('Could not load subtitles');
                    }
                  },
                ),
              ListTile(
                leading: const Icon(Icons.folder_open_outlined),
                title: const Text('Load subtitle file (.srt/.vtt)…'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickSubtitleFile();
                },
              ),
              const Divider(),
              ListTile(
                title: Text('Text size: ${_subtitleSize.round()}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      icon: const Icon(Icons.remove),
                      onPressed: () {
                        setState(() =>
                            _subtitleSize = (_subtitleSize - 2).clamp(12, 34));
                        sheetSetState(() {});
                      }),
                  IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: () {
                        setState(() =>
                            _subtitleSize = (_subtitleSize + 2).clamp(12, 34));
                        sheetSetState(() {});
                      }),
                ]),
              ),
              ListTile(
                title: Text(
                    'Delay: ${_subtitleDelay >= 0 ? '+' : ''}${_subtitleDelay.toStringAsFixed(1)}s'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      icon: const Icon(Icons.remove),
                      onPressed: () {
                        setState(() => _subtitleDelay -= 0.5);
                        sheetSetState(() {});
                      }),
                  IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: () {
                        setState(() => _subtitleDelay += 0.5);
                        sheetSetState(() {});
                      }),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  void _aspectMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(
              title: Text('Aspect ratio',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
          for (final mode in _aspectModes)
            ListTile(
              title: Text(mode),
              trailing: mode == _aspect ? const Icon(Icons.check) : null,
              onTap: () {
                setState(() => _aspect = mode);
                Store.instance.setAspectMode(mode);
                Navigator.pop(ctx);
                _showIndicator('Aspect: $mode');
              },
            ),
        ]),
      ),
    );
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final cue = _currentCue;
    final maxMs = _duration.inMilliseconds.toDouble();
    final posMs =
        _position.inMilliseconds.toDouble().clamp(0.0, maxMs > 0 ? maxMs : 1.0);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: _onRemoteKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          onDoubleTapDown: (details) {
            final w = MediaQuery.of(context).size.width;
            _seekBy(details.globalPosition.dx < w / 2 ? -10 : 10);
          },
          onVerticalDragUpdate: (details) {
            final w = MediaQuery.of(context).size.width;
            final delta = -details.delta.dy / 220;
            if (details.globalPosition.dx < w / 2) {
              _brightness = (_brightness + delta).clamp(0.02, 1.0);
              _channel.invokeMethod('setBrightness', _brightness);
              _showIndicator('Brightness ${(_brightness * 100).round()}%');
            } else {
              _volume = (_volume + delta * 100).clamp(0, 100);
              _player.setVolume(_volume);
              _showIndicator('Volume ${_volume.round()}%');
            }
          },
          child: Stack(fit: StackFit.expand, children: [
            Video(
              controller: _controller,
              fit: _fit,
              aspectRatio: _aspectRatio,
              controls: NoVideoControls,
            ),
            if (_buffering)
              const Center(child: CircularProgressIndicator(color: kAccent)),
            if (cue != null)
              Positioned(
                left: 24,
                right: 24,
                bottom: _showControls ? 96 : 36,
                child: Text(
                  cue,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: _subtitleSize,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    shadows: const [
                      Shadow(
                          color: Colors.black,
                          blurRadius: 6,
                          offset: Offset(0, 1)),
                      Shadow(color: Colors.black, blurRadius: 2),
                    ],
                  ),
                ),
              ),
            if (_indicator != null)
              Center(
                child: Glass(
                  radius: 999,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Text(_indicator!,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            AnimatedOpacity(
              opacity: _showControls ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              child: IgnorePointer(
                ignoring: !_showControls,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.65),
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.75),
                      ],
                      stops: const [0, 0.25, 0.7, 1],
                    ),
                  ),
                  child: SafeArea(
                    child: Column(children: [
                      Row(children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back),
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Text(widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 16)),
                        ),
                        TextButton(
                          onPressed: _aspectMenu,
                          child: Text(_aspect,
                              style: const TextStyle(color: Colors.white)),
                        ),
                        TextButton(
                          onPressed: () {
                            final i =
                                (_rates.indexOf(_rate) + 1) % _rates.length;
                            setState(() => _rate = _rates[i]);
                            _player.setRate(_rate);
                            _showIndicator('Speed $_rate×');
                          },
                          child: Text('$_rate×',
                              style: const TextStyle(color: Colors.white)),
                        ),
                        IconButton(
                          icon: const Icon(Icons.subtitles_outlined),
                          onPressed: _subtitleMenu,
                        ),
                        IconButton(
                          icon:
                              const Icon(Icons.picture_in_picture_alt_outlined),
                          onPressed: () async {
                            try {
                              await _channel.invokeMethod('enterPip');
                            } catch (_) {
                              _showIndicator('Picture-in-picture unavailable');
                            }
                          },
                        ),
                      ]),
                      const Spacer(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            iconSize: 40,
                            icon: const Icon(Icons.replay_10),
                            onPressed: () => _seekBy(-10),
                          ),
                          const SizedBox(width: 28),
                          Container(
                            decoration: BoxDecoration(
                              color: kAccent.withValues(alpha: 0.9),
                              shape: BoxShape.circle,
                            ),
                            child: IconButton(
                              iconSize: 44,
                              icon: Icon(
                                  _playing ? Icons.pause : Icons.play_arrow),
                              onPressed: () {
                                _player.playOrPause();
                                _scheduleHide();
                              },
                            ),
                          ),
                          const SizedBox(width: 28),
                          IconButton(
                            iconSize: 40,
                            icon: const Icon(Icons.forward_10),
                            onPressed: () => _seekBy(10),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Row(children: [
                          Text(_fmt(_position),
                              style: const TextStyle(fontSize: 12.5)),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                activeTrackColor: kAccent,
                                thumbColor: Colors.white,
                                trackHeight: 3.5,
                              ),
                              child: Slider(
                                value: maxMs > 0 ? posMs : 0,
                                max: maxMs > 0 ? maxMs : 1,
                                onChanged: (v) => _player
                                    .seek(Duration(milliseconds: v.round())),
                              ),
                            ),
                          ),
                          Text(_fmt(_duration),
                              style: const TextStyle(fontSize: 12.5)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// TV remote: OK play/pause, ◀ ▶ seek, ▲ ▼ volume, Back exits,
  /// media keys. When controls are visible, D-pad moves focus between
  /// buttons instead (arrows ignored here).
  KeyEventResult _onRemoteKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    void show() {
      if (!_showControls) setState(() => _showControls = true);
      _scheduleHide();
    }

    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      _player.playOrPause();
      show();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      _seekBy(30);
      show();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      _seekBy(-30);
      show();
      return KeyEventResult.handled;
    }
    if (!_showControls) {
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.space ||
          key == LogicalKeyboardKey.gameButtonA) {
        _player.playOrPause();
        show();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        _seekBy(-10);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        _seekBy(10);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        _volume = (_volume + 5).clamp(0, 100);
        _player.setVolume(_volume);
        _showIndicator('Volume ${_volume.round()}%');
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        _volume = (_volume - 5).clamp(0, 100);
        _player.setVolume(_volume);
        _showIndicator('Volume ${_volume.round()}%');
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }
}
