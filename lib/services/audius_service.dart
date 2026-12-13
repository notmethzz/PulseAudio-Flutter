import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/track.dart';

class AudiusService {
  static const String _fallbackHost = 'https://discoveryprovider.audius.co';
  static const String _appName = 'PulseAudio';
  String? _cachedHost;

  Future<String> getHost() async {
    if (_cachedHost != null) return _cachedHost!;
    try {
      final res = await http
          .get(Uri.parse('https://api.audius.co'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final hosts = (body['data'] as List<dynamic>?) ?? [];
        if (hosts.isNotEmpty) {
          _cachedHost = hosts.first.toString();
          return _cachedHost!;
        }
      }
    } catch (_) {}
    _cachedHost = _fallbackHost;
    return _cachedHost!;
  }

  Future<List<TrackItem>> fetchTrending({String? genre, int limit = 20}) async {
    final host = await getHost();
    final queryParams = {
      'app_name': _appName,
      'limit': limit.toString(),
      if (genre != null && genre.isNotEmpty) 'genre': genre,
    };
    final uri = Uri.parse('$host/v1/tracks/trending').replace(queryParameters: queryParams);
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Failed to load trending tracks (${res.statusCode})');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (body['data'] as List<dynamic>?) ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map((item) => TrackItem.fromAudiusJson(item, host))
        .toList();
  }

  Future<List<TrackItem>> searchTracks(String query, {int limit = 25}) async {
    if (query.trim().isEmpty) return [];
    final host = await getHost();
    final uri = Uri.parse('$host/v1/tracks/search').replace(queryParameters: {
      'query': query.trim(),
      'app_name': _appName,
      'limit': limit.toString(),
    });
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Search failed (${res.statusCode})');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (body['data'] as List<dynamic>?) ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map((item) => TrackItem.fromAudiusJson(item, host))
        .toList();
  }
}
