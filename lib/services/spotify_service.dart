import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotify_sdk/spotify_sdk.dart';
import '../models/track.dart';

class SpotifyService {
  static const String defaultClientId = 'YOUR_SPOTIFY_CLIENT_ID';
  static const String mobileRedirectUrl = 'pulseaudio://callback';

  String _clientId = defaultClientId;
  String? _accessToken;
  bool _remoteConnected = false;

  bool get isAuthenticated => _accessToken != null && _accessToken!.isNotEmpty;
  String get clientId => _clientId;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _clientId = prefs.getString('spotify_client_id') ?? defaultClientId;
    _accessToken = prefs.getString('spotify_access_token');
  }

  Future<void> setClientId(String id) async {
    _clientId = id.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('spotify_client_id', _clientId);
  }

  Future<void> setManualToken(String token) async {
    _accessToken = token.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('spotify_access_token', _accessToken!);
  }

  bool get _isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> connect() async {
    if (_clientId.isEmpty || _clientId == defaultClientId) {
      throw Exception('Set your Spotify Client ID first in Spotify Settings.');
    }
    if (_isMobile) {
      _accessToken = await SpotifySdk.getAccessToken(
        clientId: _clientId,
        redirectUrl: mobileRedirectUrl,
        scope: 'app-remote-control,user-modify-playback-state,user-library-read,playlist-read-private',
      );
      final prefs = await SharedPreferences.getInstance();
      if (_accessToken != null) {
        await prefs.setString('spotify_access_token', _accessToken!);
      }
      _remoteConnected = await SpotifySdk.connectToSpotifyRemote(
        clientId: _clientId,
        redirectUrl: mobileRedirectUrl,
      );
    } else {
      throw Exception(
        'On Desktop, authorize via OAuth PKCE (http://127.0.0.1:8000/callback) or paste a Spotify access token for Spotify Connect playback.',
      );
    }
  }

  Future<List<TrackItem>> searchTracks(String query, {int limit = 20}) async {
    if (_accessToken == null || _accessToken!.isEmpty) {
      if (_isMobile) {
        await connect();
      } else {
        throw Exception('Connect Spotify or add an access token first.');
      }
    }
    final uri = Uri.https('api.spotify.com', '/v1/search', {
      'q': query.trim(),
      'type': 'track',
      'limit': limit.toString(),
    });
    final res = await http.get(uri, headers: {'Authorization': 'Bearer $_accessToken'});
    if (res.statusCode == 401) {
      _accessToken = null;
      throw Exception('Spotify token expired. Reconnect Spotify.');
    }
    if (res.statusCode != 200) {
      throw Exception('Spotify search failed (${res.statusCode})');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (data['tracks']?['items'] as List<dynamic>?) ?? [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(TrackItem.fromSpotifyJson)
        .toList();
  }

  Future<List<TrackItem>> fetchLikedTracks({int limit = 20}) async {
    if (_accessToken == null || _accessToken!.isEmpty) return [];
    final uri = Uri.https('api.spotify.com', '/v1/me/tracks', {'limit': limit.toString()});
    final res = await http.get(uri, headers: {'Authorization': 'Bearer $_accessToken'});
    if (res.statusCode != 200) return [];
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>?) ?? [];
    return items
        .whereType<Map<String, dynamic>>()
        .map((entry) => TrackItem.fromSpotifyJson((entry['track'] as Map<String, dynamic>?) ?? {}))
        .toList();
  }

  Future<void> playUri(String spotifyUri) async {
    if (_isMobile) {
      if (!_remoteConnected) await connect();
      await SpotifySdk.play(spotifyUri: spotifyUri);
    } else {
      if (_accessToken == null || _accessToken!.isEmpty) {
        throw Exception('No Spotify access token for Spotify Connect.');
      }
      final res = await http.put(
        Uri.https('api.spotify.com', '/v1/me/player/play'),
        headers: {
          'Authorization': 'Bearer $_accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'uris': [spotifyUri]
        }),
      );
      if (res.statusCode >= 400) {
        throw Exception('Spotify Connect failed (${res.statusCode}): open Spotify on a device first.');
      }
    }
  }

  Future<void> pause() async {
    if (_isMobile && _remoteConnected) {
      await SpotifySdk.pause();
    } else if (_accessToken != null) {
      await http.put(
        Uri.https('api.spotify.com', '/v1/me/player/pause'),
        headers: {'Authorization': 'Bearer $_accessToken'},
      );
    }
  }

  Future<void> resume() async {
    if (_isMobile && _remoteConnected) {
      await SpotifySdk.resume();
    } else if (_accessToken != null) {
      await http.put(
        Uri.https('api.spotify.com', '/v1/me/player/play'),
        headers: {'Authorization': 'Bearer $_accessToken'},
      );
    }
  }
}
