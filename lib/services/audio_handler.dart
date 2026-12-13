import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import '../models/track.dart';
import 'spotify_service.dart';

class PulseAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  final SpotifyService spotifyService;
  final List<TrackItem> _queue = [];
  int _currentIndex = -1;
  bool shuffleEnabled = false;
  LoopMode loopMode = LoopMode.off;
  final ValueNotifier<int> queueVersion = ValueNotifier<int>(0);
  bool _spotifyPlaying = false;

  AudioPlayer get player => _player;
  List<TrackItem> get tracks => _queue;
  int get currentIndex => _currentIndex;
  TrackItem? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length) ? _queue[_currentIndex] : null;

  PulseAudioHandler({required this.spotifyService}) {
    _init();
  }

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    _player.playbackEventStream.map(_transformEvent).pipe(playbackState);
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        if (loopMode == LoopMode.one) {
          _player.seek(Duration.zero);
          _player.play();
        } else {
          skipToNext();
        }
      }
    });
  }

  Future<void> playFromList(List<TrackItem> list, int index) async {
    if (list.isEmpty || index < 0 || index >= list.length) return;
    _queue
      ..clear()
      ..addAll(list);
    queueVersion.value++;
    await loadTrack(index, autoplay: true);
  }

  Future<void> loadTrack(int index, {bool autoplay = true}) async {
    if (index < 0 || index >= _queue.length) return;
    _currentIndex = index;
    final track = _queue[index];
    queueVersion.value++;

    mediaItem.add(MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: track.genre,
      duration: track.durationSeconds > 0 ? Duration(seconds: track.durationSeconds) : null,
      artUri: track.artworkUrl.isNotEmpty ? Uri.tryParse(track.artworkUrl) : null,
    ));

    if (track.source == TrackSource.spotify) {
      await _player.pause();
      if (autoplay) {
        await spotifyService.playUri(track.streamUrl);
        _spotifyPlaying = true;
        playbackState.add(playbackState.value.copyWith(playing: true));
      }
    } else {
      _spotifyPlaying = false;
      await _player.setUrl(track.streamUrl);
      if (autoplay) {
        await _player.play();
      }
    }
  }

  void addToQueue(TrackItem item) {
    _queue.add(item);
    queueVersion.value++;
  }

  void reorderTrack(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) newIndex -= 1;
    final currentId = currentTrack?.id;
    final moved = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, moved);
    if (currentId != null) {
      _currentIndex = _queue.indexWhere((t) => t.id == currentId);
    }
    queueVersion.value++;
  }

  void toggleShuffle() {
    shuffleEnabled = !shuffleEnabled;
    queueVersion.value++;
  }

  void cycleLoopMode() {
    loopMode = switch (loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    queueVersion.value++;
  }

  @override
  Future<void> play() async {
    if (currentTrack?.source == TrackSource.spotify) {
      await spotifyService.resume();
      _spotifyPlaying = true;
      playbackState.add(playbackState.value.copyWith(playing: true));
    } else {
      await _player.play();
    }
  }

  @override
  Future<void> pause() async {
    if (currentTrack?.source == TrackSource.spotify) {
      await spotifyService.pause();
      _spotifyPlaying = false;
      playbackState.add(playbackState.value.copyWith(playing: false));
    } else {
      await _player.pause();
    }
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_queue.isEmpty) return;
    if (shuffleEnabled && _queue.length > 1) {
      final rng = Random();
      int nextIdx = _currentIndex;
      while (nextIdx == _currentIndex) {
        nextIdx = rng.nextInt(_queue.length);
      }
      await loadTrack(nextIdx);
      return;
    }
    if (_currentIndex + 1 < _queue.length) {
      await loadTrack(_currentIndex + 1);
    } else if (loopMode == LoopMode.all) {
      await loadTrack(0);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_queue.isEmpty) return;
    if (_player.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
    } else {
      final prevIdx = (_currentIndex - 1 + _queue.length) % _queue.length;
      await loadTrack(prevIdx);
    }
  }

  PlaybackState _transformEvent(PlaybackEvent event) {
    final isSpotify = currentTrack?.source == TrackSource.spotify;
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (isSpotify ? _spotifyPlaying : _player.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: isSpotify ? _spotifyPlaying : _player.playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
    );
  }
}
