import 'dart:async';

import 'package:flutter/material.dart';
import 'package:daiz_launcher/music/builtin_music_nav.dart';
import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/music/music_play_mode.dart';
import 'package:daiz_launcher/services/builtin_music_player.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';

class BuiltinMusicPlayerPage extends StatefulWidget {
  const BuiltinMusicPlayerPage({
    super.key,
    required this.settings,
  });

  final LauncherSettingsController settings;

  @override
  State<BuiltinMusicPlayerPage> createState() => _BuiltinMusicPlayerPageState();
}

class _BuiltinMusicPlayerPageState extends State<BuiltinMusicPlayerPage> {
  final BuiltinMusicPlayer _player = BuiltinMusicPlayer.instance;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _lyricController = ScrollController();
  List<MusicSong> _results = const [];
  bool _searching = false;
  String _searchError = '';
  int _tabIndex = 0;
  String? _openedPlaylistId;
  int _lastLyricIndex = -1;
  String _lastProxyKey = '';

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayerChanged);
    _player.playlists.addListener(_onPlayerChanged);
    _player.history.addListener(_onPlayerChanged);
    widget.settings.addListener(_onSettingsChanged);
    _lastProxyKey = widget.settings.lxDownloadProxy.key;
    unawaited(_player.ensureReady(widget.settings));
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayerChanged);
    _player.playlists.removeListener(_onPlayerChanged);
    _player.history.removeListener(_onPlayerChanged);
    widget.settings.removeListener(_onSettingsChanged);
    _searchController.dispose();
    _lyricController.dispose();
    super.dispose();
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    setState(() {});
    _scrollLyricIfNeeded();
  }

  void _onSettingsChanged() {
    final nextProxy = widget.settings.lxDownloadProxy.key;
    if (nextProxy == _lastProxyKey) return;
    _lastProxyKey = nextProxy;
    unawaited(_player.reloadSource(widget.settings));
  }

  void _scrollLyricIfNeeded() {
    if (widget.settings.reduceUiMotion) return;
    final index = _player.lyricIndex;
    if (index < 0 || index == _lastLyricIndex || !_lyricController.hasClients) return;
    _lastLyricIndex = index;
    final offset = (index * 36.0) - 72;
    _lyricController.animateTo(
      offset.clamp(0.0, _lyricController.position.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _search() async {
    final keyword = _searchController.text.trim();
    if (keyword.isEmpty) return;
    setState(() {
      _searching = true;
      _searchError = '';
    });
    try {
      final results = await _player.search(keyword);
      if (!mounted) return;
      setState(() {
        _results = results;
        _tabIndex = 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchError = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _playSong(MusicSong song, {List<MusicSong>? queue}) async {
    try {
      await _player.playSong(song, queue: queue);
    } catch (e) {
      if (!mounted) return;
      showLauncherSnackBar(
        context,
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _favoriteCurrent() async {
    final song = _player.current;
    if (song == null) return;
    final store = _player.playlists;
    if (!store.hasCustomPlaylists) {
      await store.toggleLiked(song);
      return;
    }
    if (!mounted) return;
    final selected = await showLauncherDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: widget.settings.theme.surfaceCard,
          title: const Text('收藏到歌单', style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: 360,
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final playlist in store.playlists)
                    ListTile(
                      title: Text(playlist.name, style: const TextStyle(color: Colors.white)),
                      trailing: playlist.contains(song)
                          ? Icon(Icons.check_rounded, color: widget.settings.theme.accent)
                          : null,
                      onTap: () => Navigator.of(context).pop(playlist.id),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (selected == null) return;
    final playlist = store.playlists.firstWhere((item) => item.id == selected);
    if (playlist.contains(song)) {
      await store.removeSong(selected, song);
    } else {
      await store.addSong(selected, song);
    }
  }

  Future<void> _createPlaylist() async {
    final controller = TextEditingController();
    final name = await showLauncherDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: widget.settings.theme.surfaceCard,
          title: const Text('新建歌单', style: TextStyle(color: Colors.white)),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(hintText: '输入歌单名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('创建'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    await _player.playlists.createPlaylist(name);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final accent = settings.theme.accent;
    return Material(
      color: settings.theme.surfaceBase,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            children: [
              _buildHeader(accent),
              const SizedBox(height: 12),
              Expanded(
                child: Row(
                  children: [
                    Expanded(flex: 5, child: _buildNowPlaying(accent)),
                    const SizedBox(width: 12),
                    Expanded(flex: 6, child: _buildRightPane(accent)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(Color accent) {
    return Row(
      children: [
        IconButton(
          key: const ValueKey('builtin-music-close'),
          onPressed: BuiltinMusicNav.close,
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        ),
        const Text(
          '内置音乐',
          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: TextField(
            key: const ValueKey('builtin-music-search-field'),
            controller: _searchController,
            style: const TextStyle(color: Colors.white),
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: '搜索网易云 / QQ / 酷我',
              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.45)),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.06),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.settings.cornerRadius),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                key: const ValueKey('builtin-music-search-button'),
                onPressed: _searching ? null : _search,
                icon: Icon(Icons.search_rounded, color: accent),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNowPlaying(Color accent) {
    final song = _player.current;
    final duration = _player.durationMs;
    final position = duration > 0 ? _player.positionMs.clamp(0, duration) : _player.positionMs;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.settings.theme.surfaceCard.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(widget.settings.cornerRadius),
      ),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                _CoverArt(url: song?.coverUrl ?? '', size: 148, radius: widget.settings.cornerRadius),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song?.name.isNotEmpty == true ? song!.name : '尚未播放',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        song?.singer ?? '搜索歌曲后即可播放',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      if (_player.resolving)
                        Text('正在解析播放链接...', style: TextStyle(color: accent, fontSize: 12.5)),
                      if (_player.error.isNotEmpty)
                        Text(
                          _player.error,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.orangeAccent, fontSize: 12.5),
                        ),
                      if (_player.sourceHint.isNotEmpty)
                        Text(
                          _player.sourceHint,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
                        ),
                      const Spacer(),
                      Expanded(child: _buildLyrics(accent)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Slider(
            value: duration > 0 ? position / duration : 0,
            onChanged: duration > 0
                ? (value) => _player.seek(Duration(milliseconds: (value * duration).round()))
                : null,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_formatMs(position), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              Text(_formatMs(duration), style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ),
          Row(
            children: [
              IconButton(
                key: const ValueKey('builtin-music-play-mode'),
                tooltip: _player.playModeLabel,
                onPressed: _player.cyclePlayMode,
                icon: Icon(
                  _playModeIcon(_player.playMode),
                  color: accent,
                  size: 26,
                ),
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: _player.playPrevious,
                      icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 32),
                    ),
                    IconButton(
                      key: const ValueKey('builtin-music-play-pause'),
                      onPressed: _player.playPause,
                      icon: Icon(
                        _player.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
                        color: accent,
                        size: 48,
                      ),
                    ),
                    IconButton(
                      onPressed: _player.playNext,
                      icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 32),
                    ),
                    IconButton(
                      key: const ValueKey('builtin-music-favorite'),
                      onPressed: song == null ? null : _favoriteCurrent,
                      icon: Icon(
                        song != null && _player.playlists.isFavorite(song)
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: song != null && _player.playlists.isFavorite(song) ? accent : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
        ],
      ),
    );
  }

  IconData _playModeIcon(BuiltinPlayMode mode) {
    switch (mode) {
      case BuiltinPlayMode.sequential:
        return Icons.repeat_rounded;
      case BuiltinPlayMode.shuffle:
        return Icons.shuffle_rounded;
      case BuiltinPlayMode.repeatOne:
        return Icons.repeat_one_rounded;
    }
  }

  Widget _buildLyrics(Color accent) {
    if (_player.current == null) {
      return const SizedBox.shrink();
    }
    if (_player.lyrics.isEmpty) {
      return Center(
        child: Text('暂无歌词', style: TextStyle(color: Colors.white.withValues(alpha: 0.5))),
      );
    }
    return ListView.builder(
      controller: _lyricController,
      itemCount: _player.lyrics.length,
      itemBuilder: (context, index) {
        final active = index == _player.lyricIndex;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            _player.lyrics[index].text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active ? accent : Colors.white.withValues(alpha: 0.55),
              fontSize: active ? 16 : 13.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        );
      },
    );
  }

  Widget _buildRightPane(Color accent) {
    return Material(
      color: widget.settings.theme.surfaceCard.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(widget.settings.cornerRadius),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
        children: [
          Row(
            children: [
              _TabChip(
                label: '搜索结果',
                selected: _tabIndex == 0,
                accent: accent,
                onTap: () => setState(() {
                  _tabIndex = 0;
                  _openedPlaylistId = null;
                }),
              ),
              const SizedBox(width: 8),
              _TabChip(
                label: '最近播放',
                selected: _tabIndex == 1,
                accent: accent,
                onTap: () => setState(() {
                  _tabIndex = 1;
                  _openedPlaylistId = null;
                }),
              ),
              const SizedBox(width: 8),
              _TabChip(
                label: '歌单',
                selected: _tabIndex == 2,
                accent: accent,
                onTap: () => setState(() => _tabIndex = 2),
              ),
              const Spacer(),
              if (_tabIndex == 2)
                TextButton.icon(
                  onPressed: _createPlaylist,
                  icon: Icon(Icons.add_rounded, color: accent, size: 18),
                  label: Text('新建歌单', style: TextStyle(color: accent)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: switch (_tabIndex) {
              1 => _buildRecent(),
              2 => _buildPlaylists(accent),
              _ => _buildSearchResults(),
            },
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildSearchResults() {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_searchError.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_searchError, style: const TextStyle(color: Colors.orangeAccent)),
            const SizedBox(height: 12),
            TextButton(
              key: const ValueKey('builtin-music-search-retry'),
              onPressed: _search,
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Text(
          '输入歌名或歌手开始搜索',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.55)),
        ),
      );
    }
    return ListView.separated(
      itemCount: _results.length,
      separatorBuilder: (_, _) => Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
      itemBuilder: (context, index) {
        final song = _results[index];
        return ListTile(
          leading: _CoverArt(url: song.coverUrl, size: 44, radius: 8),
          title: Text(song.name, style: const TextStyle(color: Colors.white)),
          subtitle: Text(
            '${song.singer} · ${song.sourceLabel}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.62)),
          ),
          onTap: () => _playSong(song, queue: _results),
        );
      },
    );
  }

  Widget _buildRecent() {
    final songs = _player.history.recent;
    if (songs.isEmpty) {
      return Center(
        child: Text(
          '还没有最近播放',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.55)),
        ),
      );
    }
    return ListView.separated(
      key: const ValueKey('builtin-music-recent-list'),
      itemCount: songs.length,
      separatorBuilder: (_, _) => Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
      itemBuilder: (context, index) {
        final song = songs[index];
        return ListTile(
          leading: _CoverArt(url: song.coverUrl, size: 44, radius: 8),
          title: Text(song.name, style: const TextStyle(color: Colors.white)),
          subtitle: Text(
            '${song.singer} · ${song.sourceLabel}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.62)),
          ),
          onTap: () => _playSong(song, queue: songs),
        );
      },
    );
  }

  Widget _buildPlaylists(Color accent) {
    final store = _player.playlists;
    final opened = _openedPlaylistId == null
        ? null
        : store.playlists.cast<MusicPlaylist?>().firstWhere(
              (item) => item?.id == _openedPlaylistId,
              orElse: () => null,
            );
    if (opened != null) {
      return Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _openedPlaylistId = null),
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white70, size: 18),
              label: Text(opened.name, style: const TextStyle(color: Colors.white)),
            ),
          ),
          Expanded(
            child: opened.songs.isEmpty
                ? Center(
                    child: Text('歌单还是空的', style: TextStyle(color: Colors.white.withValues(alpha: 0.55))),
                  )
                : ListView.builder(
                    itemCount: opened.songs.length,
                    itemBuilder: (context, index) {
                      final song = opened.songs[index];
                      return ListTile(
                        leading: _CoverArt(url: song.coverUrl, size: 44, radius: 8),
                        title: Text(song.name, style: const TextStyle(color: Colors.white)),
                        subtitle: Text(song.singer, style: TextStyle(color: Colors.white.withValues(alpha: 0.62))),
                        onTap: () => _playSong(song, queue: opened.songs),
                      );
                    },
                  ),
          ),
        ],
      );
    }
    return ListView.builder(
      itemCount: store.playlists.length,
      itemBuilder: (context, index) {
        final playlist = store.playlists[index];
        return ListTile(
          leading: Icon(
            playlist.builtin ? Icons.favorite_rounded : Icons.queue_music_rounded,
            color: accent,
          ),
          title: Text(playlist.name, style: const TextStyle(color: Colors.white)),
          subtitle: Text(
            '${playlist.songs.length} 首',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.62)),
          ),
          onTap: () => setState(() => _openedPlaylistId = playlist.id),
        );
      },
    );
  }

  String _formatMs(int ms) {
    if (ms <= 0) return '00:00';
    final total = ms ~/ 1000;
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? accent : Colors.white70,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _CoverArt extends StatelessWidget {
  const _CoverArt({
    required this.url,
    required this.size,
    required this.radius,
  });

  final String url;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        color: Colors.white.withValues(alpha: 0.08),
        child: url.startsWith('http')
            ? Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.album_rounded, color: Colors.white54),
              )
            : const Icon(Icons.album_rounded, color: Colors.white54),
      ),
    );
  }
}
