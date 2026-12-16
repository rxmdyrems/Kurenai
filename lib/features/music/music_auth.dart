import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'music_store.dart';
import 'ytmusic_api.dart';

/// Optional Google / YouTube Music account, tied to a WebView login.
///
/// The user signs in inside a WebView pointed at `music.youtube.com`. The app
/// then reads the WebView cookies (`extractAuthData`), calls InnerTube's
/// `account/account_menu` to confirm the account, and stores the cookie and
/// account in encrypted storage. Signed out, every music feature still works.
class MusicAuthService extends ChangeNotifier {
  MusicAuthService({required YtMusicApi api, required MusicStore store})
    : _api = api,
      _store = store;

  final YtMusicApi _api;
  final MusicStore _store;
  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  static const MethodChannel _cookies = MethodChannel('kurenai/web_cookies');

  static const String _cookieKey = 'kurenai_music_yt_cookie';
  static const String _authUserKey = 'kurenai_music_yt_auth_user';
  static const String _accountKey = 'kurenai_music_yt_account';

  YtAccount? account;
  bool loaded = false;
  bool busy = false;
  String? error;

  bool get signedIn => _api.signedIn && account != null;

  Future<void> ensureLoaded() async {
    if (loaded) return;
    loaded = true;
    try {
      final cookie = await _secure.read(key: _cookieKey) ?? '';
      final authUser = await _secure.read(key: _authUserKey) ?? '0';
      if (cookie.isNotEmpty) {
        _api.setAuth(cookie: cookie, authUser: authUser);
        final raw = await _secure.read(key: _accountKey);
        if (raw != null && raw.isNotEmpty) {
          account = YtAccount.fromMap(jsonDecode(raw) as Map);
        } else {
          account = await _api.accountsList();
        }
        if (account == null) _api.clearAuth();
      }
    } catch (_) {
      // Storage failure: remain signed out.
    }
    notifyListeners();
  }

  /// Read the platform cookie store for [url] (HttpOnly cookies included).
  Future<String> webCookies(String url) async {
    try {
      final raw = await _cookies.invokeMethod<String>('getCookies', {
        'url': url,
      });
      return raw ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Confirm cookies from the login WebView with InnerTube and save the
  /// account when it answers. Returns true on success.
  Future<bool> signInWithCookie(String cookie, {String authUser = '0'}) async {
    final trimmed = cookie.trim();
    if (trimmed.isEmpty || !trimmed.contains('SAPISID')) {
      error = 'Sign-in did not finish. Sign in with Google, then tap Done.';
      notifyListeners();
      return false;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      _api.setAuth(cookie: trimmed, authUser: authUser);
      final acc = await _api.accountsList();
      if (acc == null) {
        _api.clearAuth();
        error = 'Could not confirm the YouTube Music account. Try again.';
        busy = false;
        notifyListeners();
        return false;
      }
      account = acc;
      await _secure.write(key: _cookieKey, value: trimmed);
      await _secure.write(key: _authUserKey, value: authUser);
      await _secure.write(key: _accountKey, value: jsonEncode(acc.toMap()));
      busy = false;
      notifyListeners();
      return true;
    } catch (_) {
      _api.clearAuth();
      account = null;
      error = 'Sign-in failed. Check your connection.';
      busy = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> signOut() async {
    _api.clearAuth();
    account = null;
    error = null;
    try {
      await _secure.delete(key: _cookieKey);
      await _secure.delete(key: _authUserKey);
      await _secure.delete(key: _accountKey);
    } catch (_) {
      /* best-effort */
    }
    notifyListeners();
  }

  /// Pull the account's YouTube Music library into the local store: liked
  /// songs and each library playlist. Returns (likedAdded, playlists).
  Future<({int likedAdded, int playlists})> syncLibrary() async {
    if (!signedIn) return (likedAdded: 0, playlists: 0);
    busy = true;
    error = null;
    notifyListeners();
    var likedAdded = 0;
    var playlistCount = 0;
    try {
      final liked = await _api.likedSongs();
      likedAdded = await _store.mergeLiked(liked);
      final collections = await _api.libraryPlaylists();
      for (final c in collections) {
        if (c.browseId.isEmpty) continue;
        try {
          final page = await _api.browse(c.browseId);
          if (page.tracks.isEmpty) continue;
          await _store.upsertPlaylist(
            'yt_${c.browseId}',
            page.title.isNotEmpty ? page.title : c.title,
            page.tracks,
          );
          playlistCount++;
        } catch (_) {
          // Skip a playlist that fails; the rest still sync.
        }
      }
      error = null;
      return (likedAdded: likedAdded, playlists: playlistCount);
    } catch (_) {
      error = 'Could not sync the library. Check your connection.';
      return (likedAdded: likedAdded, playlists: playlistCount);
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
