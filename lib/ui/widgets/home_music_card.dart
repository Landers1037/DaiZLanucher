import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:daiz_launcher/music/builtin_media_state.dart';
import 'package:daiz_launcher/music/builtin_music_nav.dart';
import 'package:daiz_launcher/music/music_cover.dart';
import 'package:daiz_launcher/services/builtin_music_player.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';
import 'package:daiz_launcher/ui/widgets/music_spectrum_bar.dart';
import 'package:daiz_launcher/ui/widgets/vinyl_turntable_cover.dart';

/// 主页横条形音乐卡片：左侧缩小正方形封面/频谱，右侧歌名作者与播控。
class HomeMusicCard extends StatefulWidget {
  const HomeMusicCard({
    super.key,
    required this.settings,
    required this.isVisible,
    this.height,
  });

  final LauncherSettingsController settings;
  final bool isVisible;
  final double? height;

  @override
  State<HomeMusicCard> createState() => _HomeMusicCardState();
}

class _HomeMusicCardState extends State<HomeMusicCard> with WidgetsBindingObserver {
  final MediaBridge _mediaBridge = MediaBridge();
  late final Stream<List<double>> _spectrumStream = _mediaBridge.spectrumStream;
  StreamSubscription<MediaPlaybackState>? _mediaSub;
  MediaPlaybackState _media = MediaPlaybackState.empty();

  Timer? _pollTimer;
  Timer? _deferredRefreshTimer;
  Timer? _commandRefreshTimer1;
  Timer? _commandRefreshTimer2;
  String _lastSyncedArtworkConfig = '';
  bool? _optimisticIsPlaying;
  DateTime? _optimisticUntil;
  bool _spectrumCaptureActive = false;
  int _spectrumCaptureEpoch = 0;
  String _builtinCoverUrl = '';
  Uint8List? _builtinCoverBytes;

  bool get _useBuiltinMusic => widget.settings.useBuiltinMusic;

  bool get _effectiveIsPlaying {
    final until = _optimisticUntil;
    if (_optimisticIsPlaying != null && until != null && DateTime.now().isBefore(until)) {
      return _optimisticIsPlaying!;
    }
    return _media.isPlaying;
  }

  bool get _showHomeSpectrum =>
      widget.settings.musicPlayerStyle == MusicPlayerStyle.spectrum &&
      widget.settings.spectrumArtworkStyle == SpectrumArtworkDisplayStyle.none;

  bool get _shouldCaptureSpectrum =>
      widget.isVisible && _showHomeSpectrum && _effectiveIsPlaying;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.settings.addListener(_onSettingsChanged);
    BuiltinMusicPlayer.instance.addListener(_onBuiltinPlayerChanged);
    _initMedia();
    _syncPollTimer();
    _syncSpectrumCapture();
  }

  void _onSettingsChanged() {
    _syncArtworkConfigIfNeeded();
    _syncSpectrumCapture();
    if (_useBuiltinMusic) {
      unawaited(BuiltinMusicPlayer.instance.ensureReady(widget.settings));
      _applyBuiltinSnapshot();
    } else {
      unawaited(_refreshMediaState());
    }
    if (mounted && widget.isVisible) setState(() {});
  }

  void _onBuiltinPlayerChanged() {
    if (!_useBuiltinMusic || !mounted) return;
    if (!widget.isVisible) {
      _applyBuiltinSnapshot();
      return;
    }
    setState(_applyBuiltinSnapshot);
  }

  void _applyBuiltinSnapshot() {
    final snapshot = BuiltinMusicPlayer.instance.snapshot;
    final coverUrl = snapshot.song?.coverUrl ?? '';
    if (coverUrl != _builtinCoverUrl) {
      _builtinCoverUrl = coverUrl;
      _builtinCoverBytes = null;
      unawaited(_loadBuiltinCover(coverUrl));
    }
    _applyMediaState(
      mediaStateFromBuiltinSnapshot(snapshot, artworkBytes: _builtinCoverBytes),
    );
  }

  Future<void> _loadBuiltinCover(String url) async {
    final bytes = await loadMusicCoverBytes(url);
    if (!mounted || url != _builtinCoverUrl) return;
    _builtinCoverBytes = bytes;
    if (!widget.isVisible) {
      _applyBuiltinSnapshot();
      return;
    }
    setState(_applyBuiltinSnapshot);
  }

  Future<void> _syncArtworkConfigIfNeeded() async {
    final source = widget.settings.artworkFetchSource.key;
    final keys = widget.settings.customArtworkExtraKeys;
    final sig = '$source|${keys.join(",")}';
    if (sig == _lastSyncedArtworkConfig) return;
    _lastSyncedArtworkConfig = sig;
    await _mediaBridge.setArtworkFetchConfig(
      source: source,
      customExtraKeys: keys,
    );
  }

  Future<void> _initMedia() async {
    await _syncArtworkConfigIfNeeded();
    if (widget.isVisible) {
      await _refreshMediaState();
    }
    _mediaSub = _mediaBridge.stream.listen((state) {
      if (!mounted || _useBuiltinMusic) return;
      if (!widget.isVisible) {
        _applyMediaState(state);
        return;
      }
      setState(() {
        _applyMediaState(state);
      });
    });
  }

  void _applyMediaState(MediaPlaybackState next) {
    if (_optimisticIsPlaying != null) {
      final until = _optimisticUntil;
      final expired = until == null || !DateTime.now().isBefore(until);
      final trackChanged =
          next.packageName != _media.packageName ||
          next.title != _media.title ||
          next.artist != _media.artist;
      if (next.isPlaying == _optimisticIsPlaying || expired || trackChanged) {
        _optimisticIsPlaying = null;
        _optimisticUntil = null;
      }
    }
    _media = next;
    _syncSpectrumCapture();
  }

  Future<void> _refreshMediaState() async {
    if (_useBuiltinMusic) {
      if (!mounted) return;
      if (!widget.isVisible) {
        _applyBuiltinSnapshot();
        return;
      }
      setState(_applyBuiltinSnapshot);
      return;
    }
    final latest = await _mediaBridge.getMediaState();
    if (!mounted) return;
    if (!widget.isVisible) {
      _applyMediaState(latest);
      return;
    }
    setState(() {
      _applyMediaState(latest);
    });
  }

  void _syncPollTimer() {
    if (widget.isVisible) {
      if (_pollTimer != null) return;
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (mounted && widget.isVisible) {
          _refreshMediaState();
        }
      });
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _syncSpectrumCapture() async {
    final epoch = ++_spectrumCaptureEpoch;
    final shouldCapture = _shouldCaptureSpectrum;
    if (shouldCapture) {
      final started = await _mediaBridge.acquireSpectrumCapture(this);
      if (!mounted || epoch != _spectrumCaptureEpoch) {
        await _mediaBridge.releaseSpectrumCapture(this);
        return;
      }
      _spectrumCaptureActive = started;
      if (!started) {
        await _mediaBridge.releaseSpectrumCapture(this);
      }
    } else {
      _spectrumCaptureActive = false;
      await _mediaBridge.releaseSpectrumCapture(this);
    }
  }

  void _scheduleCommandFollowUpRefresh({
    Duration firstDelay = const Duration(milliseconds: 450),
    Duration secondDelay = const Duration(milliseconds: 1150),
  }) {
    _commandRefreshTimer1?.cancel();
    _commandRefreshTimer2?.cancel();
    _commandRefreshTimer1 = Timer(firstDelay, () {
      if (mounted && widget.isVisible) {
        _refreshMediaState();
      }
    });
    _commandRefreshTimer2 = Timer(secondDelay, () {
      if (mounted && widget.isVisible) {
        _refreshMediaState();
      }
    });
  }

  Future<void> _handlePlayPauseTap() async {
    if (_useBuiltinMusic) {
      await BuiltinMusicPlayer.instance.playPause();
      return;
    }
    final targetPlaying = !_effectiveIsPlaying;
    setState(() {
      _optimisticIsPlaying = targetPlaying;
      _optimisticUntil = DateTime.now().add(const Duration(milliseconds: 1100));
    });
    _syncSpectrumCapture();
    _scheduleCommandFollowUpRefresh(
      firstDelay: const Duration(milliseconds: 480),
      secondDelay: const Duration(milliseconds: 1150),
    );
    final sent = await _mediaBridge.playPause();
    if (!sent && mounted) {
      setState(() {
        _optimisticIsPlaying = null;
        _optimisticUntil = null;
      });
      _refreshMediaState();
    }
  }

  Future<void> _handleSkipTap({required bool next}) async {
    if (_useBuiltinMusic) {
      if (next) {
        await BuiltinMusicPlayer.instance.playNext();
      } else {
        await BuiltinMusicPlayer.instance.playPrevious();
      }
      return;
    }
    _scheduleCommandFollowUpRefresh(
      firstDelay: const Duration(milliseconds: 400),
      secondDelay: const Duration(milliseconds: 1000),
    );
    if (next) {
      await _mediaBridge.next();
    } else {
      await _mediaBridge.previous();
    }
  }

  Future<void> _openPlayer() async {
    if (_useBuiltinMusic) {
      BuiltinMusicNav.open();
      return;
    }
    final ok = await _mediaBridge.openPlayer();
    if (!ok && mounted) {
      showLauncherSnackBar(context,
        const SnackBar(content: Text('无法打开当前音乐应用')),
      );
    }
  }

  void _scheduleDeferredMediaRefresh() {
    _deferredRefreshTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isVisible) return;
      _deferredRefreshTimer?.cancel();
      _deferredRefreshTimer = Timer(const Duration(milliseconds: 280), () {
        if (!mounted || !widget.isVisible) return;
        _refreshMediaState();
      });
    });
  }

  @override
  void didUpdateWidget(covariant HomeMusicCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) {
      _syncPollTimer();
      if (widget.isVisible) {
        _scheduleDeferredMediaRefresh();
        _syncSpectrumCapture();
      } else {
        _deferredRefreshTimer?.cancel();
        _deferredRefreshTimer = null;
        _syncSpectrumCapture();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _mediaBridge.releaseSpectrumCapture(this);
      _spectrumCaptureActive = false;
    } else if (state == AppLifecycleState.resumed && widget.isVisible) {
      _refreshMediaState();
      _syncSpectrumCapture();
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    BuiltinMusicPlayer.instance.removeListener(_onBuiltinPlayerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _deferredRefreshTimer?.cancel();
    _commandRefreshTimer1?.cancel();
    _commandRefreshTimer2?.cancel();
    _mediaSub?.cancel();
    if (_spectrumCaptureActive) {
      _mediaBridge.releaseSpectrumCapture(this);
    }
    super.dispose();
  }

  String _titleText() {
    if (_media.title.isNotEmpty) return _media.title;
    if (_useBuiltinMusic) return '内置音乐';
    return _effectiveIsPlaying ? '正在播放' : '等待音乐播放';
  }

  String _artistText() {
    if (_media.artist.isNotEmpty) return _media.artist;
    if (_media.album.isNotEmpty) return _media.album;
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final accent = settings.theme.accent;
    final radius = BorderRadius.circular(settings.cornerRadius);
    final innerRadius = (settings.cornerRadius - 6).clamp(6.0, 18.0);

    final cardHeight = widget.height;
    final artSize = cardHeight == null
        ? 72.0
        : (cardHeight - 18).clamp(54.0, 104.0);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 328),
      child: Material(
        key: const ValueKey('home-music-card'),
        color: settings.theme.surfaceCard.withValues(alpha: 0.72),
        borderRadius: radius,
        child: Container(
          height: cardHeight,
          padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(
            children: [
              InkWell(
                key: const ValueKey('home-music-card-open'),
                onTap: _openPlayer,
                borderRadius: BorderRadius.circular(innerRadius),
                child: _buildLeftVisual(
                  settings,
                  accent,
                  innerRadius,
                  artSize,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: _openPlayer,
                      borderRadius: BorderRadius.circular(innerRadius),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: _titleText(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (_artistText().isNotEmpty)
                              TextSpan(
                                text: ' · ${_artistText()}',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.68),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                        key: const ValueKey('home-music-card-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _HomeMusicControlButton(
                          key: const ValueKey('home-music-prev'),
                          icon: Icons.skip_previous_rounded,
                          radius: innerRadius,
                          onTap: () => _handleSkipTap(next: false),
                        ),
                        const SizedBox(width: 6),
                        Material(
                          color: accent,
                          borderRadius: BorderRadius.circular(innerRadius + 2),
                          child: InkWell(
                            key: const ValueKey('home-music-play-pause'),
                            onTap: _handlePlayPauseTap,
                            borderRadius: BorderRadius.circular(innerRadius + 2),
                            child: SizedBox(
                              width: 36,
                              height: 28,
                              child: Icon(
                                _effectiveIsPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 20,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _HomeMusicControlButton(
                          key: const ValueKey('home-music-next'),
                          icon: Icons.skip_next_rounded,
                          radius: innerRadius,
                          onTap: () => _handleSkipTap(next: true),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftVisual(
    LauncherSettingsController settings,
    Color accent,
    double innerRadius,
    double size,
  ) {
    final child = _showHomeSpectrum
        ? Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
            child: MusicSpectrumBar(
              isPlaying: _effectiveIsPlaying,
              isVisible: widget.isVisible,
              colorMode: settings.spectrumColorMode,
              primaryColor: settings.spectrumPrimaryColor,
              secondaryColor: settings.spectrumSecondaryColor,
              performanceTier: settings.performanceTier,
              spectrumStream: _spectrumStream,
              height: (size - 22).clamp(28.0, 56.0),
              bandCount: 10,
            ),
          )
        : _buildArtwork(settings, accent, innerRadius);

    return Container(
      key: const ValueKey('home-music-card-artwork'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(innerRadius),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _buildArtwork(
    LauncherSettingsController settings,
    Color accent,
    double innerRadius,
  ) {
    final forceDefault = settings.artworkFetchSource == MediaArtworkSource.defaultOnly;
    if (!forceDefault && _media.artworkBytes != null) {
      return Image.memory(
        _media.artworkBytes!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    }
    if (settings.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable) {
      return VinylTurntableCover(
        accent: accent,
        isPlaying: _effectiveIsPlaying,
        isVisible: widget.isVisible,
        cornerRadius: innerRadius,
        discColor: settings.turntableDiscColor,
        baseColor: settings.turntableBaseColor,
      );
    }
    return Icon(
      Icons.album_rounded,
      key: const ValueKey('home-music-classic-artwork'),
      size: 28,
      color: accent.withValues(alpha: 0.75),
    );
  }
}

class _HomeMusicControlButton extends StatelessWidget {
  const _HomeMusicControlButton({
    super.key,
    required this.icon,
    required this.radius,
    required this.onTap,
  });

  final IconData icon;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.09),
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: 32,
          height: 28,
          child: Icon(icon, size: 20, color: Colors.white),
        ),
      ),
    );
  }
}
