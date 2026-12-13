import 'dart:async';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/track.dart';
import 'services/audio_handler.dart';
import 'services/audius_service.dart';
import 'services/spotify_service.dart';

late final SpotifyService _spotifyService;
late final PulseAudioHandler _audioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _spotifyService = SpotifyService();
  await _spotifyService.init();

  _audioHandler = await AudioService.init(
    builder: () => PulseAudioHandler(spotifyService: _spotifyService),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.pulse.audio.channel',
      androidNotificationChannelName: 'Pulse Audio Playback',
      androidNotificationOngoing: true,
    ),
  );
  runApp(const PulseSpotifyApp());
}

class PulseSpotifyApp extends StatelessWidget {
  const PulseSpotifyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pulse Audio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF121212),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF1DB954),
          secondary: Color(0xFF38BDF8),
          surface: Color(0xFF181818),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xFF121212),
          indicatorColor: Color(0x331DB954),
        ),
      ),
      home: const MainShell(),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final AudiusService _audius = AudiusService();
  int _tabIndex = 0;

  List<TrackItem> _trending = [];
  List<TrackItem> _electronic = [];
  bool _loadingHome = true;
  String? _homeError;

  final Set<String> _likedIds = {};
  final List<TrackItem> _likedTracks = [];
  final List<UserPlaylist> _playlists = [
    UserPlaylist(id: 'pl-1', name: 'Late Night Mix'),
  ];

  bool _eqEnabled = true;
  final List<double> _eqBands = [0, 0, 0, 0, 0];

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _loadHomeFeeds();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList('liked_ids') ?? [];
    setState(() => _likedIds.addAll(ids));
  }

  Future<void> _toggleLike(TrackItem track) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (_likedIds.contains(track.id)) {
        _likedIds.remove(track.id);
        _likedTracks.removeWhere((t) => t.id == track.id);
      } else {
        _likedIds.add(track.id);
        _likedTracks.add(track);
      }
    });
    await prefs.setStringList('liked_ids', _likedIds.toList());
  }

  Future<void> _loadHomeFeeds() async {
    setState(() {
      _loadingHome = true;
      _homeError = null;
    });
    try {
      final results = await Future.wait([
        _audius.fetchTrending(limit: 16),
        _audius.fetchTrending(genre: 'Electronic', limit: 12),
      ]);
      if (!mounted) return;
      setState(() {
        _trending = results[0];
        _electronic = results[1];
        _loadingHome = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _homeError = e.toString();
        _loadingHome = false;
      });
    }
  }

  Future<void> _playTrack(List<TrackItem> list, int idx) async {
    try {
      await _audioHandler.playFromList(list, idx);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _openSpotifySetupDialog() {
    final clientCtrl = TextEditingController(
      text: _spotifyService.clientId == SpotifyService.defaultClientId ? '' : _spotifyService.clientId,
    );
    final tokenCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Spotify Integration'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Enter your Spotify Developer Client ID (Redirect URI: pulseaudio://callback). On Desktop, you can also paste a temporary Web API token for Spotify Connect.',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: clientCtrl,
              decoration: const InputDecoration(labelText: 'Spotify Client ID'),
            ),
            TextField(
              controller: tokenCtrl,
              decoration: const InputDecoration(labelText: 'Access Token (optional / Desktop)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (clientCtrl.text.trim().isNotEmpty) {
                await _spotifyService.setClientId(clientCtrl.text.trim());
              }
              if (tokenCtrl.text.trim().isNotEmpty) {
                await _spotifyService.setManualToken(tokenCtrl.text.trim());
              }
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              try {
                if (tokenCtrl.text.trim().isEmpty) {
                  await _spotifyService.connect();
                }
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Spotify connected! Switch source to Spotify in Search.')),
                );
                setState(() {});
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
              }
            },
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    );
  }

  void _openNowPlayingSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF121212),
      useSafeArea: true,
      builder: (_) => _NowPlayingSheet(
        audioHandler: _audioHandler,
        isLiked: (id) => _likedIds.contains(id),
        onToggleLike: _toggleLike,
        eqEnabled: _eqEnabled,
        eqBands: _eqBands,
        onEqToggle: (v) => setState(() => _eqEnabled = v),
        onEqBandChanged: (i, v) => setState(() => _eqBands[i] = v),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _HomeTab(
        trending: _trending,
        electronic: _electronic,
        loading: _loadingHome,
        error: _homeError,
        spotifyConnected: _spotifyService.isAuthenticated,
        onOpenSpotifySetup: _openSpotifySetupDialog,
        onRefresh: _loadHomeFeeds,
        onPlayTrack: _playTrack,
      ),
      _SearchTab(
        audius: _audius,
        spotify: _spotifyService,
        likedIds: _likedIds,
        onToggleLike: _toggleLike,
        onPlayTrack: _playTrack,
        onAddToQueue: _audioHandler.addToQueue,
        onOpenSpotifySetup: _openSpotifySetupDialog,
      ),
      _LibraryTab(
        audioHandler: _audioHandler,
        likedTracks: _likedTracks,
        playlists: _playlists,
        onPlayTrack: _playTrack,
        onCreatePlaylist: (name) {
          setState(() {
            _playlists.add(UserPlaylist(id: 'pl-${DateTime.now().millisecondsSinceEpoch}', name: name));
          });
        },
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 840;
        return Scaffold(
          body: Row(
            children: [
              if (isDesktop)
                NavigationRail(
                  backgroundColor: const Color(0xFF0A0A0A),
                  selectedIndex: _tabIndex,
                  onDestinationSelected: (i) => setState(() => _tabIndex = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: const [
                    NavigationRailDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: Text('Home')),
                    NavigationRailDestination(icon: Icon(Icons.search), label: Text('Search')),
                    NavigationRailDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music), label: Text('Library')),
                  ],
                ),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: IndexedStack(index: _tabIndex, children: pages),
                    ),
                    _MiniPlayerBar(
                      audioHandler: _audioHandler,
                      isLiked: (id) => _likedIds.contains(id),
                      onToggleLike: _toggleLike,
                      onTap: _openNowPlayingSheet,
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: isDesktop
              ? null
              : NavigationBar(
                  selectedIndex: _tabIndex,
                  onDestinationSelected: (i) => setState(() => _tabIndex = i),
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
                    NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
                    NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music), label: 'Library'),
                  ],
                ),
        );
      },
    );
  }
}

class _HomeTab extends StatelessWidget {
  final List<TrackItem> trending;
  final List<TrackItem> electronic;
  final bool loading;
  final String? error;
  final bool spotifyConnected;
  final VoidCallback onOpenSpotifySetup;
  final Future<void> Function() onRefresh;
  final void Function(List<TrackItem>, int) onPlayTrack;

  const _HomeTab({
    required this.trending,
    required this.electronic,
    required this.loading,
    required this.error,
    required this.spotifyConnected,
    required this.onOpenSpotifySetup,
    required this.onRefresh,
    required this.onPlayTrack,
  });

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_greeting(), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                ActionChip(
                  avatar: Icon(Icons.podcasts, size: 16, color: spotifyConnected ? const Color(0xFF1DB954) : Colors.white70),
                  label: Text(spotifyConnected ? 'Spotify Ready' : 'Connect Spotify', style: const TextStyle(fontSize: 12)),
                  backgroundColor: const Color(0xFF282828),
                  side: BorderSide.none,
                  onPressed: onOpenSpotifySetup,
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (error != null)
              Card(
                color: const Color(0xFF282828),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Text('Could not reach Audius API', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text(error!, style: const TextStyle(fontSize: 12, color: Colors.white60)),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: onRefresh, child: const Text('Retry')),
                    ],
                  ),
                ),
              )
            else ...[
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 3.1,
                ),
                itemCount: min(6, trending.length),
                itemBuilder: (ctx, i) {
                  final t = trending[i];
                  return InkWell(
                    onTap: () => onPlayTrack(trending, i),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF282828),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          _ArtworkBox(url: t.artworkUrl, size: 54, radius: 6),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              t.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 24),
              const Text('Trending on Audius', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              _HorizontalTrackShelf(tracks: trending, onPlay: onPlayTrack),
              const SizedBox(height: 24),
              const Text('Electronic & Club Picks', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              _HorizontalTrackShelf(tracks: electronic, onPlay: onPlayTrack),
            ],
          ],
        ),
      ),
    );
  }
}

class _HorizontalTrackShelf extends StatelessWidget {
  final List<TrackItem> tracks;
  final void Function(List<TrackItem>, int) onPlay;
  const _HorizontalTrackShelf({required this.tracks, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tracks.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (ctx, i) {
          final t = tracks[i];
          return InkWell(
            onTap: () => onPlay(tracks, i),
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 140,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ArtworkBox(url: t.artworkUrl, size: 140, radius: 8),
                  const SizedBox(height: 8),
                  Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SearchTab extends StatefulWidget {
  final AudiusService audius;
  final SpotifyService spotify;
  final Set<String> likedIds;
  final ValueChanged<TrackItem> onToggleLike;
  final void Function(List<TrackItem>, int) onPlayTrack;
  final ValueChanged<TrackItem> onAddToQueue;
  final VoidCallback onOpenSpotifySetup;

  const _SearchTab({
    required this.audius,
    required this.spotify,
    required this.likedIds,
    required this.onToggleLike,
    required this.onPlayTrack,
    required this.onAddToQueue,
    required this.onOpenSpotifySetup,
  });

  @override
  State<_SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<_SearchTab> {
  final TextEditingController _ctrl = TextEditingController();
  TrackSource _source = TrackSource.audius;
  List<TrackItem> _results = [];
  bool _searching = false;
  String? _searchError;

  static const _genres = [
    ('Electronic', Color(0xFF0E7490)),
    ('Hip-Hop/Rap', Color(0xFF9333EA)),
    ('Lo-Fi', Color(0xFFB45309)),
    ('Ambient', Color(0xFF1D4ED8)),
    ('Pop', Color(0xFFBE185D)),
    ('Rock', Color(0xFFDC2626)),
  ];

  Future<void> _runSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _results = [];
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final list = _source == TrackSource.spotify
          ? await widget.spotify.searchTracks(query)
          : await widget.audius.searchTracks(query);
      if (mounted) setState(() => _results = list);
    } catch (e) {
      if (mounted) setState(() => _searchError = e.toString());
    }
    if (mounted) setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Search', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                SegmentedButton<TrackSource>(
                  segments: const [
                    ButtonSegment(value: TrackSource.audius, label: Text('Audius')),
                    ButtonSegment(value: TrackSource.spotify, label: Text('Spotify')),
                  ],
                  selected: {_source},
                  onSelectionChanged: (s) {
                    setState(() {
                      _source = s.first;
                      _results = [];
                      _searchError = null;
                    });
                    if (_ctrl.text.trim().isNotEmpty) _runSearch(_ctrl.text);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              textInputAction: TextInputAction.search,
              onSubmitted: _runSearch,
              decoration: InputDecoration(
                hintText: _source == TrackSource.spotify
                    ? 'Search mainstream catalog on Spotify...'
                    : 'Search artists, songs, or genres on Audius...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _ctrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _ctrl.clear();
                          setState(() {
                            _results = [];
                            _searchError = null;
                          });
                        },
                      )
                    : null,
                filled: true,
                fillColor: const Color(0xFF282828),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 16),
            if (_searching)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_searchError != null)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_searchError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 12),
                      if (_source == TrackSource.spotify)
                        FilledButton(onPressed: widget.onOpenSpotifySetup, child: const Text('Configure Spotify')),
                    ],
                  ),
                ),
              )
            else if (_results.isEmpty)
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.85,
                  ),
                  itemCount: _genres.length,
                  itemBuilder: (ctx, i) {
                    final (label, color) = _genres[i];
                    return InkWell(
                      onTap: () {
                        _ctrl.text = label;
                        _runSearch(label);
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
                        child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ),
                    );
                  },
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (ctx, i) {
                    final t = _results[i];
                    final liked = widget.likedIds.contains(t.id);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: _ArtworkBox(url: t.artworkUrl, size: 48, radius: 6),
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${t.artist} • ${t.source == TrackSource.spotify ? 'Spotify' : 'Audius'}',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: Icon(liked ? Icons.favorite : Icons.favorite_border,
                                color: liked ? const Color(0xFF1DB954) : Colors.white54),
                            onPressed: () => widget.onToggleLike(t),
                          ),
                          IconButton(
                            icon: const Icon(Icons.playlist_add),
                            onPressed: () {
                              widget.onAddToQueue(t);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Added "${t.title}" to queue')),
                              );
                            },
                          ),
                        ],
                      ),
                      onTap: () => widget.onPlayTrack(_results, i),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LibraryTab extends StatefulWidget {
  final PulseAudioHandler audioHandler;
  final List<TrackItem> likedTracks;
  final List<UserPlaylist> playlists;
  final void Function(List<TrackItem>, int) onPlayTrack;
  final ValueChanged<String> onCreatePlaylist;

  const _LibraryTab({
    required this.audioHandler,
    required this.likedTracks,
    required this.playlists,
    required this.onPlayTrack,
    required this.onCreatePlaylist,
  });

  @override
  State<_LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<_LibraryTab> {
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Your Library', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'New Playlist',
                  onPressed: () => _promptNewPlaylist(context),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(label: const Text('Up Next Queue'), selected: _filter == 0, onSelected: (_) => setState(() => _filter = 0)),
                ChoiceChip(label: Text('Liked (${widget.likedTracks.length})'), selected: _filter == 1, onSelected: (_) => setState(() => _filter = 1)),
                ChoiceChip(label: Text('Playlists (${widget.playlists.length})'), selected: _filter == 2, onSelected: (_) => setState(() => _filter = 2)),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: switch (_filter) {
                0 => ValueListenableBuilder<int>(
                    valueListenable: widget.audioHandler.queueVersion,
                    builder: (_, __, ___) {
                      final q = widget.audioHandler.tracks;
                      if (q.isEmpty) {
                        return const Center(child: Text('Tap any track in Home or Search to start streaming.', style: TextStyle(color: Colors.white54)));
                      }
                      return ReorderableListView.builder(
                        itemCount: q.length,
                        onReorder: widget.audioHandler.reorderTrack,
                        itemBuilder: (ctx, i) {
                          final t = q[i];
                          final active = i == widget.audioHandler.currentIndex;
                          return ListTile(
                            key: ValueKey('${t.id}_$i'),
                            leading: _ArtworkBox(url: t.artworkUrl, size: 44, radius: 6),
                            title: Text(t.title, style: TextStyle(color: active ? const Color(0xFF1DB954) : Colors.white)),
                            subtitle: Text(t.artist),
                            trailing: const Icon(Icons.drag_handle),
                            onTap: () => widget.audioHandler.loadTrack(i),
                          );
                        },
                      );
                    },
                  ),
                1 => widget.likedTracks.isEmpty
                    ? const Center(child: Text('No liked tracks yet.', style: TextStyle(color: Colors.white54)))
                    : ListView.builder(
                        itemCount: widget.likedTracks.length,
                        itemBuilder: (ctx, i) {
                          final t = widget.likedTracks[i];
                          return ListTile(
                            leading: _ArtworkBox(url: t.artworkUrl, size: 44, radius: 6),
                            title: Text(t.title),
                            subtitle: Text(t.artist),
                            onTap: () => widget.onPlayTrack(widget.likedTracks, i),
                          );
                        },
                      ),
                _ => ListView.builder(
                    itemCount: widget.playlists.length,
                    itemBuilder: (ctx, i) {
                      final p = widget.playlists[i];
                      return ListTile(
                        leading: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(color: const Color(0xFF282828), borderRadius: BorderRadius.circular(6)),
                          child: const Icon(Icons.music_note, color: Color(0xFF1DB954)),
                        ),
                        title: Text(p.name),
                        subtitle: Text('${p.tracks.length} tracks'),
                      );
                    },
                  ),
              },
            ),
          ],
        ),
      ),
    );
  }

  void _promptNewPlaylist(BuildContext context) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Playlist'),
        content: TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'Playlist name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (ctrl.text.trim().isNotEmpty) widget.onCreatePlaylist(ctrl.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }
}

class _MiniPlayerBar extends StatelessWidget {
  final PulseAudioHandler audioHandler;
  final bool Function(String) isLiked;
  final ValueChanged<TrackItem> onToggleLike;
  final VoidCallback onTap;

  const _MiniPlayerBar({
    required this.audioHandler,
    required this.isLiked,
    required this.onToggleLike,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      builder: (context, snap) {
        final item = snap.data;
        final currentTrack = audioHandler.currentTrack;
        if (item == null || currentTrack == null) return const SizedBox.shrink();

        return GestureDetector(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            decoration: BoxDecoration(
              color: const Color(0xFF282828),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    children: [
                      _ArtworkBox(url: currentTrack.artworkUrl, size: 40, radius: 6),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                            Text(item.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white60)),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(isLiked(currentTrack.id) ? Icons.favorite : Icons.favorite_border,
                            size: 20, color: isLiked(currentTrack.id) ? const Color(0xFF1DB954) : Colors.white70),
                        onPressed: () => onToggleLike(currentTrack),
                      ),
                      StreamBuilder<PlaybackState>(
                        stream: audioHandler.playbackState,
                        builder: (_, stateSnap) {
                          final playing = stateSnap.data?.playing ?? false;
                          return IconButton(
                            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 28),
                            onPressed: playing ? audioHandler.pause : audioHandler.play,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                StreamBuilder<Duration>(
                  stream: audioHandler.player.positionStream,
                  builder: (_, posSnap) {
                    final pos = posSnap.data?.inMilliseconds ?? 0;
                    final dur = audioHandler.player.duration?.inMilliseconds ?? 1;
                    return ClipRRect(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                      child: LinearProgressIndicator(
                        minHeight: 2.5,
                        value: (pos / max(1, dur)).clamp(0.0, 1.0),
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation(Color(0xFF1DB954)),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NowPlayingSheet extends StatefulWidget {
  final PulseAudioHandler audioHandler;
  final bool Function(String) isLiked;
  final ValueChanged<TrackItem> onToggleLike;
  final bool eqEnabled;
  final List<double> eqBands;
  final ValueChanged<bool> onEqToggle;
  final void Function(int, double) onEqBandChanged;

  const _NowPlayingSheet({
    required this.audioHandler,
    required this.isLiked,
    required this.onToggleLike,
    required this.eqEnabled,
    required this.eqBands,
    required this.onEqToggle,
    required this.onEqBandChanged,
  });

  @override
  State<_NowPlayingSheet> createState() => _NowPlayingSheetState();
}

class _NowPlayingSheetState extends State<_NowPlayingSheet> {
  int _panel = 0;
  Timer? _vizTimer;
  final Random _rng = Random();
  List<double> _bars = List.filled(24, 0.2);

  @override
  void initState() {
    super.initState();
    _vizTimer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!mounted) return;
      final playing = widget.audioHandler.player.playing;
      setState(() {
        _bars = List.generate(24, (_) => playing ? 0.15 + _rng.nextDouble() * 0.85 : 0.1);
      });
    });
  }

  @override
  void dispose() {
    _vizTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: widget.audioHandler.mediaItem,
      builder: (context, snap) {
        final track = widget.audioHandler.currentTrack;
        if (track == null) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(icon: const Icon(Icons.keyboard_arrow_down, size: 30), onPressed: () => Navigator.pop(context)),
                  Text(track.source == TrackSource.spotify ? 'SPOTIFY REMOTE' : 'NOW PLAYING',
                      style: const TextStyle(fontSize: 12, letterSpacing: 1.4, fontWeight: FontWeight.w600)),
                  IconButton(
                    icon: Icon(widget.isLiked(track.id) ? Icons.favorite : Icons.favorite_border,
                        color: widget.isLiked(track.id) ? const Color(0xFF1DB954) : Colors.white),
                    onPressed: () {
                      widget.onToggleLike(track);
                      setState(() {});
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _ArtworkBox(url: track.artworkUrl, size: 220, radius: 14),
              const SizedBox(height: 18),
              Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(track.artist, style: const TextStyle(color: Colors.white60)),
              const SizedBox(height: 14),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Visualizer')),
                  ButtonSegment(value: 1, label: Text('Equalizer')),
                  ButtonSegment(value: 2, label: Text('Lyrics')),
                ],
                selected: {_panel},
                onSelectionChanged: (s) => setState(() => _panel = s.first),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: switch (_panel) {
                  0 => Center(
                      child: SizedBox(
                        height: 80,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: _bars
                              .map((h) => AnimatedContainer(
                                    duration: const Duration(milliseconds: 80),
                                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                                    width: 7,
                                    height: 80 * h,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(4),
                                      color: const Color(0xFF1DB954),
                                    ),
                                  ))
                              .toList(),
                        ),
                      ),
                    ),
                  1 => Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(5, (i) {
                        const labels = ['60Hz', '230Hz', '910Hz', '3.6k', '14k'];
                        return Column(
                          children: [
                            Text('${widget.eqBands[i].toStringAsFixed(0)}dB', style: const TextStyle(fontSize: 11)),
                            Expanded(
                              child: RotatedBox(
                                quarterTurns: 3,
                                child: Slider(
                                  min: -12,
                                  max: 12,
                                  value: widget.eqBands[i],
                                  onChanged: (v) {
                                    widget.onEqBandChanged(i, v);
                                    setState(() {});
                                  },
                                ),
                              ),
                            ),
                            Text(labels[i], style: const TextStyle(fontSize: 11, color: Colors.white60)),
                          ],
                        );
                      }),
                    ),
                  _ => Center(
                      child: Text(
                        track.lrcLyrics.isEmpty
                            ? 'Synced lyrics unavailable for this stream.'
                            : track.lrcLyrics,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                },
              ),
              StreamBuilder<Duration>(
                stream: widget.audioHandler.player.positionStream,
                builder: (_, posSnap) {
                  final pos = posSnap.data ?? Duration.zero;
                  final dur = widget.audioHandler.player.duration ?? Duration(seconds: max(1, track.durationSeconds));
                  final maxSec = max(1, dur.inSeconds).toDouble();
                  return Column(
                    children: [
                      Slider(
                        value: pos.inSeconds.clamp(0, maxSec.toInt()).toDouble(),
                        max: maxSec,
                        onChanged: (v) => widget.audioHandler.seek(Duration(seconds: v.toInt())),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_fmt(pos), style: const TextStyle(fontSize: 12, color: Colors.white54)),
                          Text(_fmt(dur), style: const TextStyle(fontSize: 12, color: Colors.white54)),
                        ],
                      ),
                    ],
                  );
                },
              ),
              StreamBuilder<PlaybackState>(
                stream: widget.audioHandler.playbackState,
                builder: (_, stateSnap) {
                  final playing = stateSnap.data?.playing ?? false;
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        icon: Icon(Icons.shuffle,
                            color: widget.audioHandler.shuffleEnabled ? const Color(0xFF1DB954) : Colors.white54),
                        onPressed: () {
                          widget.audioHandler.toggleShuffle();
                          setState(() {});
                        },
                      ),
                      IconButton(iconSize: 36, icon: const Icon(Icons.skip_previous_rounded), onPressed: widget.audioHandler.skipToPrevious),
                      FilledButton(
                        style: FilledButton.styleFrom(shape: const CircleBorder(), padding: const EdgeInsets.all(16)),
                        onPressed: playing ? widget.audioHandler.pause : widget.audioHandler.play,
                        child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 36),
                      ),
                      IconButton(iconSize: 36, icon: const Icon(Icons.skip_next_rounded), onPressed: widget.audioHandler.skipToNext),
                      IconButton(
                        icon: Icon(
                          widget.audioHandler.loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                          color: widget.audioHandler.loopMode != LoopMode.off ? const Color(0xFF1DB954) : Colors.white54,
                        ),
                        onPressed: () {
                          widget.audioHandler.cycleLoopMode();
                          setState(() {});
                        },
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _ArtworkBox extends StatelessWidget {
  final String url;
  final double size;
  final double radius;
  const _ArtworkBox({required this.url, required this.size, required this.radius});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url.isNotEmpty
          ? Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(),
            )
          : _fallback(),
    );
  }

  Widget _fallback() => Container(
        width: size,
        height: size,
        color: const Color(0xFF282828),
        child: Icon(Icons.music_note, size: size * 0.45, color: const Color(0xFF1DB954)),
      );
}
