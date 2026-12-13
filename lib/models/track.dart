enum TrackSource { audius, spotify }

class LyricLine {
  final Duration timestamp;
  final String text;

  const LyricLine({required this.timestamp, required this.text});
}

class TrackItem {
  final String id;
  final String title;
  final String artist;
  final String streamUrl; // Audius stream URL or spotify:track:<id> URI
  final String artworkUrl;
  final String genre;
  final int durationSeconds;
  final TrackSource source;
  final String lrcLyrics;

  const TrackItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.streamUrl,
    required this.artworkUrl,
    this.genre = 'Music',
    this.durationSeconds = 0,
    this.source = TrackSource.audius,
    this.lrcLyrics = '',
  });

  factory TrackItem.fromAudiusJson(Map<String, dynamic> json, String host) {
    final id = (json['id'] ?? '').toString();
    final user = (json['user'] as Map<String, dynamic>?) ?? {};
    final artwork = (json['artwork'] as Map<String, dynamic>?) ?? {};
    final artUrl = (artwork['480x480'] ?? artwork['150x150'] ?? artwork['1000x1000'] ?? '').toString();

    return TrackItem(
      id: id,
      title: (json['title'] ?? 'Untitled Track').toString(),
      artist: (user['name'] ?? user['handle'] ?? 'Unknown Artist').toString(),
      streamUrl: '$host/v1/tracks/$id/stream?app_name=PulseAudio',
      artworkUrl: artUrl,
      genre: (json['genre'] ?? 'Electronic').toString(),
      durationSeconds: (json['duration'] is int) ? json['duration'] as int : 0,
      source: TrackSource.audius,
    );
  }

  factory TrackItem.fromSpotifyJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final uri = (json['uri'] ?? 'spotify:track:$id').toString();
    final artists = (json['artists'] as List<dynamic>?) ?? [];
    final artistName = artists.isNotEmpty
        ? ((artists.first as Map<String, dynamic>)['name'] ?? 'Unknown Artist').toString()
        : 'Unknown Artist';
    final album = (json['album'] as Map<String, dynamic>?) ?? {};
    final images = (album['images'] as List<dynamic>?) ?? [];
    final artUrl = images.isNotEmpty
        ? ((images.first as Map<String, dynamic>)['url'] ?? '').toString()
        : '';
    final durationMs = (json['duration_ms'] is int) ? json['duration_ms'] as int : 0;

    return TrackItem(
      id: id,
      title: (json['name'] ?? 'Untitled Track').toString(),
      artist: artistName,
      streamUrl: uri,
      artworkUrl: artUrl,
      genre: 'Spotify',
      durationSeconds: (durationMs / 1000).round(),
      source: TrackSource.spotify,
    );
  }

  List<LyricLine> parseLyrics() {
    if (lrcLyrics.trim().isEmpty) return [];
    final regex = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)');
    final lines = <LyricLine>[];
    for (final raw in lrcLyrics.split('\n')) {
      final match = regex.firstMatch(raw);
      if (match != null) {
        final min = int.parse(match.group(1)!);
        final sec = int.parse(match.group(2)!);
        final msStr = (match.group(3) ?? '0').padRight(3, '0');
        final ms = int.parse(msStr.substring(0, 3));
        lines.add(LyricLine(
          timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
          text: (match.group(4) ?? '').trim().isEmpty ? '♪' : match.group(4)!.trim(),
        ));
      }
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }
}

class UserPlaylist {
  final String id;
  final String name;
  final List<TrackItem> tracks;

  UserPlaylist({required this.id, required this.name, List<TrackItem>? tracks})
      : tracks = tracks ?? [];
}
