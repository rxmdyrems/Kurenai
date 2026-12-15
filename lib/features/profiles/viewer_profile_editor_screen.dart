import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/di/injector.dart';
import '../../core/profiles/profile_avatar_uploader.dart';
import '../../core/profiles/profile_lock_store.dart';
import '../../core/profiles/profile_sources.dart';
import 'profile_lock_gate.dart';
import '../../core/profiles/klipy_gif_service.dart';
import '../../core/profiles/viewer_profile.dart';
import '../../core/profiles/viewer_profile_avatar.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import '../auth/auth_cubit.dart';
import 'klipy_gif_picker.dart';

/// Move [profileId] on or off the main profile's source list. Leaving it gives
/// the profile a list of its own, which starts empty; going back keeps that list
/// asleep until the switch is turned off again.
Future<void> _applySourceMode(
  String profileId, {
  required bool usesPrimary,
}) async {
  if (!sl.isRegistered<ProfileSources>()) return;
  await sl<ProfileSources>().setUsesPrimary(profileId, usesPrimary);
}

Future<void> openViewerProfileEditor(
  BuildContext context,
  ViewerProfileStore profiles, {
  ViewerProfile? profile,
  int initialAvatar = 0,
  Future<bool> Function(BuildContext)? onDelete,
}) async {
  final result = await Navigator.of(context).push<ProfileEditorResult>(
    MaterialPageRoute<ProfileEditorResult>(
      builder: (_) => ViewerProfileEditorScreen(
        profile: profile,
        initialAvatar: initialAvatar,
        onDelete: onDelete,
        klipyGifService: KlipyGifService.shared,
      ),
    ),
  );
  if (result == null) return;
  if (profile == null) {
    final created = await profiles.create(
      result.name,
      bio: result.bio,
      avatar: result.avatar,
      isKids: result.isKids,
      photoUrl: result.photoUrl,
      coverUrl: result.coverUrl,
    );
    if (created != null && !result.usesPrimarySources) {
      await _applySourceMode(created.id, usesPrimary: false);
    }
  } else {
    final auth = sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null;
    final syncAccountName =
        profile.isDefault &&
        result.name != profile.name &&
        auth != null &&
        auth.state.isLoggedIn;
    final oldAccountName = auth?.state.displayName;
    if (syncAccountName && !await auth.updateName(result.name)) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Could not update account name')),
        );
      }
      return;
    }
    final renamed = await profiles.rename(profile.id, result.name);
    if (!renamed && syncAccountName) {
      await profiles.rename(profile.id, profile.name);
      final accountRestored =
          oldAccountName != null && await auth.updateName(oldAccountName);
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              accountRestored
                  ? 'Could not update profile name'
                  : 'Could not restore account name; check your connection',
            ),
          ),
        );
      }
      return;
    }
    if (!profile.isDefault) {
      await _applySourceMode(
        profile.id,
        usesPrimary: result.usesPrimarySources,
      );
    }
    final synced = await profiles.update(
      profile.id,
      bio: result.bio,
      avatar: result.avatar,
      isKids: result.isKids,
      photoUrl: result.photoUrl,
      clearPhotoUrl: result.photoUrl == null,
      coverUrl: result.coverUrl,
      clearCoverUrl: result.coverUrl == null,
    );
    if (!synced && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Saved on this device; cloud sync will retry.'),
        ),
      );
    }
  }
}

class ProfileEditorResult {
  const ProfileEditorResult({
    required this.name,
    required this.bio,
    required this.avatar,
    required this.isKids,
    this.usesPrimarySources = true,
    this.photoUrl,
    this.coverUrl,
  });

  /// Share the main profile's sources (the default) or keep a list of its own.
  final bool usesPrimarySources;
  final String name;
  final String bio;
  final int avatar;
  final bool isKids;
  final String? photoUrl;
  final String? coverUrl;
}

enum _PhotoSource { gallery, fileGif, klipy }

class ViewerProfileEditorScreen extends StatefulWidget {
  const ViewerProfileEditorScreen({
    super.key,
    this.profile,
    this.initialAvatar = 0,
    this.klipyGifService,
    this.onDelete,
  });

  final ViewerProfile? profile;
  final int initialAvatar;
  final KlipyGifService? klipyGifService;
  final Future<bool> Function(BuildContext)? onDelete;

  @override
  State<ViewerProfileEditorScreen> createState() =>
      _ViewerProfileEditorScreenState();
}

class _ViewerProfileEditorScreenState extends State<ViewerProfileEditorScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.profile?.name ?? '',
  );
  late final TextEditingController _bio = TextEditingController(
    text: widget.profile?.bio ?? '',
  );
  late final int _avatar = widget.profile?.avatar ?? widget.initialAvatar;
  late bool _isKids = widget.profile?.isKids ?? false;
  late bool _usesPrimary = widget.profile == null
      ? true
      : (!sl.isRegistered<ProfileSources>() ||
            sl<ProfileSources>().usesPrimary(widget.profile!.id));
  late String? _photoUrl = widget.profile?.photoUrl;
  late String? _coverUrl = widget.profile?.coverUrl;
  bool _uploading = false;
  bool _deleting = false;
  bool _locked = false;
  String? _photoError;
  String? _coverError;


  ProfileLockStore? get _locks =>
      sl.isRegistered<ProfileLockStore>() ? sl<ProfileLockStore>() : null;

  @override
  void initState() {
    super.initState();
    final id = widget.profile?.id;
    final locks = _locks;
    if (id != null && locks != null) {
      locks
          .isLocked(id)
          .then(
            (v) {
              if (mounted) setState(() => _locked = v);
            },
            onError: (Object error) {
              if (mounted) setState(() => _locked = true);
            },
          );
    }
  }

  Future<void> _manageLock() async {
    final profile = widget.profile;
    final locks = _locks;
    if (profile == null || locks == null) return;
    final result = await manageProfilePin(
      context,
      profileId: profile.id,
      profileName: profile.name,
      locks: locks,
    );
    if (result != null && mounted) setState(() => _locked = result);
  }

  bool get _canSave =>
      _name.text.trim().isNotEmpty &&
      _bio.text.trim().runes.length <= ViewerProfileStore.maxBioLength &&
      !_uploading;

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  /// Copies image bytes into this app's private folder. Every avatar and cover
  /// stays on this phone; nothing is uploaded and no account is needed.
  Future<String> _saveLocalMedia(Uint8List bytes, String extension) async {
    final dir = await getApplicationSupportDirectory();
    final media = Directory('${dir.path}/profile_media');
    if (!await media.exists()) await media.create(recursive: true);
    final id = (widget.profile?.id ?? 'new')
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final name =
        '${id}_${DateTime.now().microsecondsSinceEpoch}.$extension';
    final file = File('${media.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  bool _isLocalMedia(String url) =>
      url.startsWith('file://') ||
      (!url.startsWith('http://') && !url.startsWith('https://'));

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<_PhotoSource>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Text('Choose avatar', style: AppText.title),
              ),
              ListTile(
                tileColor: AppColors.surface2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: Icon(Icons.photo_outlined, color: AppColors.accent),
                title: const Text('Photo from gallery'),
                subtitle: const Text('Choose an image on this device'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_PhotoSource.gallery),
              ),
              const SizedBox(height: 8),
              ListTile(
                tileColor: AppColors.surface2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: Icon(
                  Icons.movie_filter_outlined,
                  color: AppColors.accent,
                ),
                title: const Text('Animated GIF file'),
                subtitle: const Text('Choose a GIF on this device'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_PhotoSource.fileGif),
              ),
              const SizedBox(height: 8),
              ListTile(
                tileColor: AppColors.surface2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: Icon(Icons.search_rounded, color: AppColors.accent),
                title: const Text('Search GIFs'),
                subtitle: const Text('Find an animated avatar online'),
                onTap: () => Navigator.of(sheetContext).pop(_PhotoSource.klipy),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;
    if (source == _PhotoSource.fileGif) {
      await _pickGif();
      return;
    }
    if (source == _PhotoSource.klipy) {
      final service = widget.klipyGifService ?? KlipyGifService.shared;
      final gif = await showProfileKlipyGifPicker(context, service);
      if (gif == null || !mounted) return;
      setState(() {
        _photoUrl = gif.avatarUrl;
        _photoError = null;
      });
      return;
    }
    await _pickStillPhoto();
  }

  Future<void> _pickStillPhoto() async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: ProfileAvatarUploader.maxAvatarDimension.toDouble(),
      maxHeight: ProfileAvatarUploader.maxAvatarDimension.toDouble(),
      imageQuality: 100,
    );
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    if (!mounted) return;
    await _savePhotoBytes(bytes, extension: 'jpg');
  }

  Future<void> _pickGif() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['gif'],
      );
      if (file == null || !mounted) return;
      final size = await file.length();
      if (!mounted) return;
      if (size > ProfileAvatarUploader.maxGifSourceBytes) {
        setState(
          () => _photoError =
              'This GIF is too large. Try a smaller file.',
        );
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      await _savePhotoBytes(
        bytes,
        extension: 'gif',
        failureMessage: "Couldn't save this GIF. Try a smaller file.",
      );
    } catch (_) {
      if (mounted) {
        setState(() => _photoError = 'Could not read that GIF file.');
      }
    }
  }

  Future<void> _savePhotoBytes(
    Uint8List bytes, {
    String extension = 'jpg',
    String failureMessage = "Couldn't save photo",
  }) async {
    setState(() {
      _uploading = true;
      _photoError = null;
    });
    String? url;
    try {
      url = await _saveLocalMedia(bytes, extension);
    } catch (_) {
      url = null;
    }
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (url != null) {
        _photoUrl = url;
      } else {
        _photoError = failureMessage;
      }
    });
  }

  Future<void> _pickCover() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 900,
      imageQuality: 100,
    );
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() {
      _uploading = true;
      _coverError = null;
    });
    String? url;
    try {
      url = await _saveLocalMedia(bytes, 'jpg');
    } catch (_) {
      url = null;
    }
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (url != null) {
        _coverUrl = url;
      } else {
        _coverError = "Couldn't save cover. Try another image.";
      }
    });
  }

  /// Clears the local bio, avatar photo and cover. The user taps Save after.
  void _clearDetails() {
    _bio.clear();
    setState(() {
      _photoUrl = null;
      _coverUrl = null;
      _photoError = null;
      _coverError = null;
    });
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty || _uploading) return;
    Navigator.of(context).pop(
      ProfileEditorResult(
        name: name,
        bio: _bio.text.trim(),
        avatar: _avatar,
        isKids: _isKids,
        usesPrimarySources: _usesPrimary,
        photoUrl: _photoUrl,
        coverUrl: _coverUrl,
      ),
    );
  }

  Future<void> _deleteProfile() async {
    final onDelete = widget.onDelete;
    if (onDelete == null || _uploading || _deleting) return;
    setState(() => _deleting = true);
    try {
      final deleted = await onDelete(context);
      if (mounted && deleted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _editorCard(String keyName, Widget child) => Card(
    key: ValueKey(keyName),
    margin: EdgeInsets.zero,
    color: AppColors.settingsCard,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(26),
      side: const BorderSide(color: AppColors.hairline),
    ),
    child: Padding(padding: const EdgeInsets.all(18), child: child),
  );

  InputDecoration _fieldDecoration({
    required String label,
    String? hint,
    String? errorText,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: errorText,
    filled: true,
    fillColor: AppColors.bg,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide(color: AppColors.hairline),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide(color: AppColors.hairline),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide(color: AppColors.accent, width: 1.5),
    ),
    counterStyle: AppText.caption,
  );

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final previewProfile = ViewerProfile(
      id: profile?.id ?? 'new-profile-preview',
      name: _name.text,
      avatar: _avatar,
      isKids: _isKids,
      photoUrl: _photoUrl,
    );
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(
        profile == null ? 'Add profile' : 'Edit profile',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton.tonal(
              onPressed: _canSave && !_deleting ? _save : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(64, 40),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 24,
            ),
            children: [
              _editorCard(
                'profile-editor-form-card',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        SizedBox.square(
                          dimension: 76,
                          child: CircleAvatar(
                            backgroundColor: viewerProfileAvatarColor(_avatar),
                            child: ProfileAvatarFace(
                              profile: previewProfile,
                              photoUrl: _photoUrl,
                              iconSize: 36,
                              photoDiameter: 70,
                              klipyGifService: widget.klipyGifService,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Profile avatar',
                                style: AppText.caption.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _name.text.trim().isEmpty
                                    ? 'New profile'
                                    : _name.text.trim(),
                                key: const ValueKey(
                                  'profile-editor-preview-name',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.title,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  FilledButton.tonalIcon(
                                    onPressed: _uploading ? null : _pickPhoto,
                                    icon: _uploading
                                        ? const SizedBox.square(
                                            dimension: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.photo_outlined,
                                            size: 18,
                                          ),
                                    label: Text(
                                      _uploading
                                          ? 'Uploading…'
                                          : _photoUrl == null
                                          ? 'Choose avatar'
                                          : 'Change avatar',
                                    ),
                                  ),
                                  if (_photoUrl != null)
                                    IconButton.filledTonal(
                                      tooltip: 'Remove avatar',
                                      onPressed: _uploading
                                          ? null
                                          : () => setState(
                                              () => _photoUrl = null,
                                            ),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                      ),
                                    ),
                                ],
                              ),
                              if (_photoError != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _photoError!,
                                  style: AppText.caption.copyWith(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      key: const ValueKey('profile-editor-name'),
                      controller: _name,
                      maxLength: ViewerProfileStore.maxNameLength,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => setState(() {}),
                      decoration: _fieldDecoration(label: 'Name'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('profile-editor-bio'),
                      controller: _bio,
                      maxLength: ViewerProfileStore.maxBioLength,
                      maxLines: 3,
                      minLines: 2,
                      onChanged: (_) => setState(() {}),
                      textCapitalization: TextCapitalization.sentences,
                      decoration: _fieldDecoration(
                        label: 'Bio',
                        hint: 'Add a short bio',
                        errorText:
                            _bio.text.trim().runes.length >
                                ViewerProfileStore.maxBioLength
                            ? 'Bio is too long'
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _editorCard(
                'profile-editor-cover-card',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Profile cover', style: AppText.headline),
                              const SizedBox(height: 2),
                              Text(
                                'Optional image for your profile',
                                style: AppText.caption.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.image_outlined,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                    if (_coverUrl != null) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: AspectRatio(
                          aspectRatio: 2.7,
                          child: _isLocalMedia(_coverUrl!)
                              ? Image.file(
                                  File(
                                    _coverUrl!.startsWith('file://')
                                        ? _coverUrl!.substring(7)
                                        : _coverUrl!,
                                  ),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      ColoredBox(color: AppColors.accentSoft),
                                )
                              : Image.network(
                                  _coverUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      ColoredBox(color: AppColors.accentSoft),
                                ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _uploading ? null : _pickCover,
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _coverUrl == null ? 'Add cover' : 'Change cover',
                          ),
                        ),
                        if (_coverUrl != null)
                          TextButton.icon(
                            onPressed: _uploading
                                ? null
                                : () => setState(() => _coverUrl = null),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: const Text('Remove cover'),
                          ),
                      ],
                    ),
                    if (_coverError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _coverError!,
                        style: AppText.caption.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SettingsCard(
                key: const ValueKey('profile-editor-kids-card'),
                margin: EdgeInsets.zero,
                children: [
                  SettingsTile(
                    icon: Icons.child_care_rounded,
                    title: 'Kids profile',
                    subtitle: 'Hide adult-rated catalogue titles',
                    trailing: Switch.adaptive(
                      value: _isKids,
                      onChanged: (value) => setState(() => _isKids = value),
                    ),
                    onTap: () => setState(() => _isKids = !_isKids),
                  ),
                ],
              ),
              if (sl.isRegistered<ProfileSources>() &&
                  !(widget.profile?.isDefault ?? false)) ...[
                const SizedBox(height: 10),
                SettingsCard(
                  key: const ValueKey('profile-editor-primary-sources-card'),
                  margin: EdgeInsets.zero,
                  children: [
                    SettingsTile(
                      icon: Icons.extension_rounded,
                      title: 'Use primary sources',
                      subtitle: _usesPrimary
                          ? "Shares the main profile's sources. Only it can add or remove them."
                          : 'This profile keeps its own list of sources, starting empty.',
                      trailing: Switch.adaptive(
                        value: _usesPrimary,
                        onChanged: (value) =>
                            setState(() => _usesPrimary = value),
                      ),
                      onTap: () => setState(() => _usesPrimary = !_usesPrimary),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              SettingsCard(
                margin: EdgeInsets.zero,
                children: [
                  SettingsTile(
                    icon: Icons.lock_rounded,
                    title: 'Profile lock',
                    subtitle: _locked
                        ? 'PIN required to open this profile'
                        : 'Ask for a PIN before opening this profile',
                    trailing: Icon(
                      _locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                      color: _locked
                          ? AppColors.accent
                          : AppColors.textTertiary,
                    ),
                    onTap: _manageLock,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Kids profiles hide adult-rated catalogue titles only when ratings are available. This is not a parental lock.',
                  style: AppText.caption.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
              if (widget.profile != null) ...[
                const SizedBox(height: 8),
                SettingsCard(
                  key: const ValueKey('profile-editor-clear-card'),
                  margin: EdgeInsets.zero,
                  children: [
                    SettingsTile(
                      icon: Icons.delete_sweep_outlined,
                      title: 'Clear profile info',
                      subtitle: 'Remove photo, cover and bio from this phone',
                      onTap: _uploading || _deleting ? null : _clearDetails,
                    ),
                  ],
                ),
              ],
              if (widget.onDelete != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _uploading || _deleting ? null : _deleteProfile,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Delete profile'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
