import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import 'music_hub.dart';

/// Opens the music account sheet: optional Google / YouTube Music sign-in,
/// library sync, and "Import from Spotify". Signed out everything still works.
void openMusicAccountSheet(BuildContext context) {
  final hub = MusicHub.instance;
  hub.ensureStarted();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _MusicAccountSheet(hub: hub),
  );
}

class _MusicAccountSheet extends StatelessWidget {
  const _MusicAccountSheet({required this.hub});

  final MusicHub hub;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([hub.auth, hub.spotify]),
      builder: (context, _) {
        final auth = hub.auth;
        final signedIn = auth.signedIn;
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.textTertiary.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      signedIn
                          ? Icons.account_circle_rounded
                          : Icons.account_circle_outlined,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        signedIn
                            ? (auth.account?.name ?? 'YouTube Music')
                            : 'Music account',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.title,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  signedIn
                      ? 'Signed in to YouTube Music. Your liked songs and '
                            'playlists can be synced to this device.'
                      : 'Sign in is optional. Search and playback work '
                            'without an account.',
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                if (auth.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    auth.error!,
                    style: AppText.caption.copyWith(color: AppColors.accent),
                  ),
                ],
                const SizedBox(height: 14),
                if (!signedIn)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: auth.busy
                          ? null
                          : () async {
                              final ok = await Navigator.of(context).push<bool>(
                                MaterialPageRoute<bool>(
                                  builder: (_) => const MusicLoginScreen(),
                                ),
                              );
                              if (ok == true && context.mounted) {
                                Navigator.of(context).pop();
                              }
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                      ),
                      icon: const Icon(Icons.login_rounded),
                      label: const Text('Sign in with Google'),
                    ),
                  ),
                if (signedIn) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: auth.busy
                          ? null
                          : () async {
                              final res = await auth.syncLibrary();
                              if (!context.mounted) return;
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    auth.error ??
                                        'Synced ${res.likedAdded} liked '
                                            'songs and ${res.playlists} '
                                            'playlists.',
                                  ),
                                ),
                              );
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                      ),
                      icon: auth.busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded),
                      label: Text(auth.busy ? 'Syncing…' : 'Sync library'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: auth.busy
                          ? null
                          : () async {
                              await auth.signOut();
                              if (context.mounted) Navigator.of(context).pop();
                            },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                      ),
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Sign out'),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final nav = Navigator.of(context);
                      nav.pop();
                      nav.push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const SpotifyImportScreen(),
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    icon: const Icon(Icons.library_music_outlined),
                    label: const Text('Import from Spotify'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// WebView sign-in pointed at YouTube Music. After the user signs in with
/// Google, Done reads the cookies, confirms the account with InnerTube and
/// saves it in encrypted storage.
class MusicLoginScreen extends StatefulWidget {
  const MusicLoginScreen({super.key});

  @override
  State<MusicLoginScreen> createState() => _MusicLoginScreenState();
}

class _MusicLoginScreenState extends State<MusicLoginScreen> {
  static const String _loginUrl =
      'https://accounts.google.com/ServiceLogin?service=youtube&uilel=3'
      '&passive=true'
      '&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3F'
      'action_handle_signin%3Dtrue%26app%3Ddesktop%26hl%3Den'
      '%26next%3Dhttps%253A%252F%252Fmusic.youtube.com%252F'
      '&hl=en';

  late final WebViewController _web;
  bool _loading = true;
  bool _finishing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.bg)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(_loginUrl));
  }

  Future<void> _done() async {
    if (_finishing) return;
    setState(() {
      _finishing = true;
      _error = null;
    });
    final auth = MusicHub.instance.auth;
    var cookie = await auth.webCookies('https://music.youtube.com');
    if (!cookie.contains('SAPISID')) {
      // The session may still be on youtube.com before the redirect.
      cookie = await auth.webCookies('https://www.youtube.com');
    }
    var authUser = '0';
    try {
      final raw = await _web.runJavaScriptReturningResult(
        "String((window.ytcfg && ytcfg.get('SESSION_INDEX')) ?? '0')",
      );
      final parsed = int.tryParse(raw.toString().replaceAll('"', '').trim());
      if (parsed != null && parsed >= 0) authUser = '$parsed';
    } catch (_) {
      // Default to account 0.
    }
    final ok = await auth.signInWithCookie(cookie, authUser: authUser);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _finishing = false;
        _error =
            auth.error ?? 'Sign-in did not finish. Sign in, then tap Done.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        elevation: 0,
        title: Text(
          'Sign in to YouTube Music',
          style: AppText.title.copyWith(color: AppColors.textPrimary),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton(
              onPressed: _finishing ? null : _done,
              child: Text(_finishing ? 'Checking…' : 'Done'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                _error!,
                style: AppText.caption.copyWith(color: AppColors.accent),
              ),
            ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: WebViewWidget(controller: _web)),
        ],
      ),
    );
  }
}

/// "Import from Spotify": sign in inside a WebView, list the account's
/// playlists, and turn a chosen playlist into a local Kurenai playlist by
/// matching each song on YouTube Music.
class SpotifyImportScreen extends StatefulWidget {
  const SpotifyImportScreen({super.key});

  @override
  State<SpotifyImportScreen> createState() => _SpotifyImportScreenState();
}

class _SpotifyImportScreenState extends State<SpotifyImportScreen> {
  static const String _loginUrl =
      'https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F';

  final _hub = MusicHub.instance;
  late final WebViewController _web;
  bool _checking = true;
  bool _showWeb = false;
  bool _loadingPage = true;
  bool _connecting = false;
  String? _error;
  int _importDone = 0;
  int _importTotal = 0;

  @override
  void initState() {
    super.initState();
    _hub.ensureStarted();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.bg)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loadingPage = false);
          },
        ),
      );
    unawaited(_init());
  }

  Future<void> _init() async {
    final connected = await _hub.spotify.ensureConnected();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _showWeb = !connected;
    });
    if (!connected) {
      _web.loadRequest(Uri.parse(_loginUrl));
    }
  }

  Future<void> _doneWeb() async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    final cookie = await _hub.spotify.webCookies('https://open.spotify.com');
    final ok = await _hub.spotify.connectWithCookie(cookie);
    if (!mounted) return;
    setState(() {
      _connecting = false;
      if (ok) _showWeb = false;
      _error = ok ? null : (_hub.spotify.error ?? 'Could not connect.');
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(backgroundColor: AppColors.bg, elevation: 0),
        body: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_showWeb) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          title: Text(
            'Sign in to Spotify',
            style: AppText.title.copyWith(color: AppColors.textPrimary),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton(
                onPressed: _connecting ? null : _doneWeb,
                child: Text(_connecting ? 'Checking…' : 'Done'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Text(
                'Kurenai only imports the playlist. Songs play from '
                'YouTube Music.',
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  _error!,
                  style: AppText.caption.copyWith(color: AppColors.accent),
                ),
              ),
            if (_loadingPage) const LinearProgressIndicator(minHeight: 2),
            Expanded(child: WebViewWidget(controller: _web)),
          ],
        ),
      );
    }
    return AnimatedBuilder(
      animation: _hub.spotify,
      builder: (context, _) {
        final spotify = _hub.spotify;
        final playlists = spotify.playlists;
        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(
            backgroundColor: AppColors.bg,
            elevation: 0,
            title: Text(
              'Import from Spotify',
              style: AppText.title.copyWith(color: AppColors.textPrimary),
            ),
          ),
          body: playlists.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      spotify.error ??
                          'No Spotify playlists found on this account.',
                      textAlign: TextAlign.center,
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    if (spotify.status != null) ...[
                      Text(
                        spotify.status!,
                        style: AppText.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (_importTotal > 0 && spotify.busy)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: LinearProgressIndicator(
                          value: _importTotal > 0
                              ? _importDone / _importTotal
                              : null,
                          minHeight: 2,
                          color: AppColors.accent,
                          backgroundColor: AppColors.surface2,
                        ),
                      ),
                    if (spotify.error != null) ...[
                      Text(
                        spotify.error!,
                        style: AppText.caption.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    for (final p in playlists)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: p.image.isEmpty
                              ? Container(
                                  width: 46,
                                  height: 46,
                                  color: AppColors.surface2,
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    color: AppColors.textTertiary,
                                  ),
                                )
                              : CachedNetworkImage(
                                  imageUrl: p.image,
                                  width: 46,
                                  height: 46,
                                  fit: BoxFit.cover,
                                ),
                        ),
                        title: Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          '${p.trackCount} songs',
                          style: AppText.caption.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        trailing: FilledButton(
                          onPressed: spotify.busy
                              ? null
                              : () async {
                                  final messenger = ScaffoldMessenger.maybeOf(
                                    context,
                                  );
                                  setState(() {
                                    _importDone = 0;
                                    _importTotal = 0;
                                  });
                                  final count = await spotify.importPlaylist(
                                    p,
                                    onProgress: (done, total) {
                                      if (!mounted) return;
                                      setState(() {
                                        _importDone = done;
                                        _importTotal = total;
                                      });
                                    },
                                  );
                                  if (!mounted) return;
                                  messenger?.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        spotify.error ??
                                            'Imported $count songs.',
                                      ),
                                    ),
                                  );
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Import'),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}
