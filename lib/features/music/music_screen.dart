import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import '../player/engine/z_player.dart';
import '../player/engine/z_player_factory.dart';

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key});

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicTrack {
  const _MusicTrack({required this.name, required this.path});

  final String name;
  final String path;
}

class _MusicScreenState extends State<MusicScreen> {
  late final ZPlayer _player = createZPlayer(audioOnly: true);
  final _search = TextEditingController();
  final _tracks = <_MusicTrack>[];
  final _subscriptions = <StreamSubscription<dynamic>>[];

  int _selected = -1;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _subscriptions
      ..add(_player.stream.playing.listen((value) {
        if (mounted) setState(() => _playing = value);
      }))
      ..add(_player.stream.position.listen((value) {
        if (mounted) setState(() => _position = value);
      }))
      ..add(_player.stream.duration.listen((value) {
        if (mounted) setState(() => _duration = value);
      }))
      ..add(_player.stream.completed.listen((done) {
        if (done) _playNext();
      }))
      ..add(_player.stream.error.listen((message) {
        if (!mounted || message.isEmpty) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not play this audio file: $message')),
        );
      }));
  }

  @override
  void dispose() {
    _search.dispose();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_stopAndDisposePlayer());
    super.dispose();
  }

  Future<void> _stopAndDisposePlayer() async {
    try {
      await _player.stop();
    } catch (_) {
      // The player may not have finished initializing before this screen closed.
    }
    try {
      await _player.dispose();
    } catch (_) {
      // Teardown is best-effort; the screen is already gone.
    }
  }

  Future<void> _addAudioFiles() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: true,
        withData: false,
      );
      if (result == null || !mounted) return;
      final existing = _tracks.map((track) => track.path).toSet();
      final additions = <_MusicTrack>[];
      var unavailable = 0;
      for (final file in result.files) {
        final path = file.path;
        if (path == null || path.isEmpty) {
          unavailable++;
          continue;
        }
        if (existing.add(path)) {
          additions.add(_MusicTrack(name: _displayName(file.name), path: path));
        }
      }
      if (mounted) {
        setState(() => _tracks.addAll(additions));
        if (unavailable > 0) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text('Some selected files could not be opened on this device.'),
            ),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not read audio files: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _displayName(String name) =>
      name.replaceFirst(RegExp(r'\.[^.]+$'), '').trim().isEmpty
      ? name
      : name.replaceFirst(RegExp(r'\.[^.]+$'), '').trim();

  Future<void> _play(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    final track = _tracks[index];
    setState(() {
      _selected = index;
      _playing = true;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    try {
      final uri = track.path.startsWith('content://')
          ? track.path
          : Uri.file(track.path).toString();
      await _player.open(Media(uri), play: true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _playing = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Could not play ${track.name}: $error')),
      );
    }
  }

  Future<void> _togglePlayback() async {
    if (_selected < 0) {
      if (_tracks.isEmpty) {
        await _addAudioFiles();
      } else {
        await _play(0);
      }
      return;
    }
    if (_playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> _playNext() async {
    if (!mounted || _tracks.isEmpty) return;
    final next = _selected + 1;
    if (next < _tracks.length) {
      await _play(next);
    } else {
      setState(() => _playing = false);
    }
  }

  Future<void> _playPrevious() async {
    if (_selected > 0) {
      await _play(_selected - 1);
    } else if (_selected == 0) {
      await _player.seek(Duration.zero);
    }
  }

  Future<void> _seek(Duration position) async {
    if (_duration <= Duration.zero) return;
    final bounded = Duration(
      milliseconds: position.inMilliseconds.clamp(0, _duration.inMilliseconds),
    );
    setState(() => _position = bounded);
    await _player.seek(bounded);
  }

  Future<void> _openYouTubeMusic({String? query}) async {
    final term = (query ?? '').trim();
    final uri = term.isEmpty
        ? Uri.parse('https://music.youtube.com/')
        : Uri.https('music.youtube.com', '/search', {'q': term});
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Could not open YouTube Music.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Could not open YouTube Music.')),
        );
      }
    }
  }

  String _time(Duration duration) {
    final seconds = duration.inSeconds;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    final hours = minutes ~/ 60;
    final minutePart = minutes % 60;
    if (hours > 0) {
      return '$hours:${minutePart.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
    }
    return '$minutes:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final durationMs = _duration.inMilliseconds;
    final positionMs = _position.inMilliseconds.clamp(
      0,
      durationMs > 0 ? durationMs : 0,
    );
    final current = _selected >= 0 && _selected < _tracks.length
        ? _tracks[_selected]
        : null;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar('Music'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              SettingsCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.library_music_rounded,
                              color: AppColors.accent,
                              size: 28,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Music on this device',
                                style: AppText.headline.copyWith(
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Add audio files',
                              onPressed: _busy ? null : _addAudioFiles,
                              icon: _busy
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.add_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Choose audio files from your device. Your selection stays local and does not require an account.',
                          style: AppText.body.copyWith(
                            color: AppColors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                        if (_tracks.isEmpty) ...[
                          const SizedBox(height: 18),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _addAudioFiles,
                            icon: const Icon(Icons.folder_open_rounded),
                            label: const Text('Choose audio files'),
                          ),
                        ] else ...[
                          const SizedBox(height: 20),
                          Text(
                            current?.name ?? 'Select a track',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.button.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Slider(
                            min: 0,
                            max: durationMs > 0 ? durationMs.toDouble() : 1,
                            value: durationMs > 0 ? positionMs.toDouble() : 0,
                            onChanged: durationMs > 0
                                ? (value) => setState(
                                    () => _position = Duration(
                                      milliseconds: value.round(),
                                    ),
                                  )
                                : null,
                            onChangeEnd: durationMs > 0
                                ? (value) => _seek(
                                    Duration(milliseconds: value.round()),
                                  )
                                : null,
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(_time(_position), style: AppText.caption),
                              Text(_time(_duration), style: AppText.caption),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Previous track',
                                onPressed: _selected > 0 ? _playPrevious : null,
                                icon: const Icon(Icons.skip_previous_rounded),
                                iconSize: 34,
                              ),
                              const SizedBox(width: 10),
                              FilledButton(
                                onPressed: _togglePlayback,
                                style: FilledButton.styleFrom(
                                  shape: const CircleBorder(),
                                  padding: const EdgeInsets.all(16),
                                  backgroundColor: AppColors.accent,
                                  foregroundColor: AppColors.bg,
                                ),
                                child: Icon(
                                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  size: 30,
                                ),
                              ),
                              const SizedBox(width: 10),
                              IconButton(
                                tooltip: 'Next track',
                                onPressed: _selected >= 0 && _selected + 1 < _tracks.length
                                    ? _playNext
                                    : null,
                                icon: const Icon(Icons.skip_next_rounded),
                                iconSize: 34,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SettingsSectionLabel('YouTube Music', first: true, muted: true),
              SettingsCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _search,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (query) => _openYouTubeMusic(query: query),
                          decoration: InputDecoration(
                            hintText: 'Search YouTube Music',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: IconButton(
                              tooltip: 'Search in YouTube Music',
                              onPressed: () => _openYouTubeMusic(query: _search.text),
                              icon: const Icon(Icons.arrow_outward_rounded),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => _openYouTubeMusic(),
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: const Text('Open YouTube Music'),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'YouTube playback opens in YouTube Music or its official web player. Kurenai does not capture, download, or cache YouTube audio.',
                          style: AppText.caption.copyWith(
                            color: AppColors.textTertiary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_tracks.isNotEmpty) ...[
                const SizedBox(height: 18),
                SettingsSectionLabel('Selected audio files', muted: true),
                SettingsCard(
                  children: [
                    for (var index = 0; index < _tracks.length; index++)
                      ListTile(
                        leading: Icon(
                          index == _selected && _playing
                              ? Icons.equalizer_rounded
                              : Icons.music_note_rounded,
                          color: index == _selected
                              ? AppColors.accent
                              : AppColors.textSecondary,
                        ),
                        title: Text(
                          _tracks[index].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        trailing: index == _selected
                            ? IconButton(
                                tooltip: _playing ? 'Pause' : 'Play',
                                onPressed: _togglePlayback,
                                icon: Icon(
                                  _playing
                                      ? Icons.pause_circle_outline_rounded
                                      : Icons.play_circle_outline_rounded,
                                ),
                              )
                            : const Icon(Icons.play_arrow_rounded),
                        onTap: () => _play(index),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
