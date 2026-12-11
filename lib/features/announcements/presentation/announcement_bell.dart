import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../notifications/data/notifications_controller.dart';
import '../../notifications/presentation/activity_list.dart';
import '../../notifications/presentation/open_notification.dart';
import '../data/announcement_repository.dart';
import 'release_update_dialog.dart';

part 'announcement_list.dart';

/// The bell on Home: Activity (hearts, comments, follows) and
/// Announcements (admin posts and app updates) in one sheet.
class AnnouncementBell extends ConsumerStatefulWidget {
  const AnnouncementBell({super.key, this.iconColor = Colors.white});

  /// Bell colour: white on the photo, dark on the light top bar.
  final Color iconColor;

  @override
  ConsumerState<AnnouncementBell> createState() => _AnnouncementBellState();
}

class _AnnouncementBellState extends ConsumerState<AnnouncementBell> {
  final _repository = AnnouncementRepository();
  List<AnnouncementItem> _items = [];
  Set<String> _readIds = {};
  String? _announcementError;
  String? _releaseError;
  bool _loading = true;
  bool _promptOpen = false;
  Future<void>? _initialLoad;
  StreamSubscription<List<AnnouncementItem>>? _announcementSubscription;
  StreamSubscription<String?>? _userSubscription;
  String? _readUserId;

  @override
  void initState() {
    super.initState();
    _readUserId = _repository.currentUserId;
    _userSubscription = _repository.watchCurrentUserId().listen(
      _handleUserChanged,
      onError: (Object error, StackTrace stackTrace) {
        logDebug('Could not watch announcement account changes: $error');
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialLoad = _refresh();
      _watchAnnouncements();
    });
  }

  @override
  void dispose() {
    _announcementSubscription?.cancel();
    _userSubscription?.cancel();
    _repository.dispose();
    super.dispose();
  }

  void _handleUserChanged(String? userId) {
    if (userId == _readUserId) return;
    _readUserId = userId;
    if (!mounted) return;
    setState(() => _readIds = {});
    unawaited(_loadReadIdsForUser(userId));
  }

  Future<void> _loadReadIdsForUser(String? userId) async {
    try {
      final readIds = await _repository.readAnnouncementIds();
      if (!mounted || userId != _repository.currentUserId) return;
      setState(() => _readIds = readIds);
    } catch (e) {
      logDebug('Could not read announcement state: $e');
    }
  }

  void _watchAnnouncements() {
    _announcementSubscription = _repository.watchAnnouncements().listen(
      (announcements) {
        if (!mounted) return;
        setState(() {
          final releases = _items.where((item) => item.isUpdate);
          _items = [...announcements, ...releases]
            ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
          _announcementError = null;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        logDebug('Announcement realtime stream failed: $error');
        if (!mounted) return;
        setState(
          () => _announcementError = 'Live announcements are unavailable.',
        );
      },
    );
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final readUserId = _repository.currentUserId;
    setState(() => _loading = true);

    String currentVersion = '';
    try {
      final package = await PackageInfo.fromPlatform();
      currentVersion = package.version;
    } catch (e) {
      logDebug('Could not read app version: $e');
    }

    List<AnnouncementItem> announcements = [];
    AnnouncementItem? release;
    String? announcementError;
    String? releaseError;
    final results = await Future.wait([
      _repository.fetchAnnouncements().then<Object?>(
        (value) => value,
        onError: (Object error) {
          logDebug('Announcement fetch failed: $error');
          announcementError = 'Could not load Supabase announcements.';
          return null;
        },
      ),
      _repository
          .fetchLatestRelease(currentVersion: currentVersion)
          .then<Object?>(
            (value) => value,
            onError: (Object error) {
              logDebug('GitHub release check failed: $error');
              releaseError = 'Could not check GitHub Releases.';
              return null;
            },
          ),
    ]);
    final announcementResult = results[0];
    if (announcementResult is List<AnnouncementItem>) {
      announcements = announcementResult;
    }
    final releaseResult = results[1];
    if (releaseResult is AnnouncementItem) {
      release = releaseResult;
    }
    try {
      final readIds = await _repository.readAnnouncementIds();
      if (readUserId == _repository.currentUserId) _readIds = readIds;
    } catch (e) {
      logDebug('Could not read announcement state: $e');
    }
    if (!mounted) return;
    setState(() {
      _items = [...announcements, ?release]
        ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
      _announcementError = announcementError;
      _releaseError = releaseError;
      _loading = false;
    });

    final update = release;
    if (update != null &&
        update.isUpdate &&
        await _repository.shouldPromptForRelease(update.versionTag)) {
      unawaited(_showUpdateDialog(update));
    }
  }

  Future<void> _showUpdateDialog(AnnouncementItem release) async {
    if (!mounted || _promptOpen) return;
    _promptOpen = true;
    try {
      await showReleaseUpdateDialog(context, release);
    } finally {
      _promptOpen = false;
    }
  }

  Future<void> _openLink(String? value, String errorMessage) async {
    if (value == null) return;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      _showError(errorMessage);
      return;
    }
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        _showError(errorMessage);
      }
    } catch (e) {
      logDebug('Could not open announcement link: $e');
      _showError(errorMessage);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openAnnouncements() async {
    // Opening the bell refreshes Activity in case a live update was missed.
    unawaited(ref.read(notificationsProvider.notifier).refresh());
    await _initialLoad;
    if (!mounted) return;
    await showEcoSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.92,
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => _BellSheet(
          startOnActivity:
              ref.read(notificationsProvider).unreadCount > 0 ||
              _unreadAnnouncements == 0,
          announcementsUnread: _unreadAnnouncements,
          activity: ActivityList(
            onOpen: (group) {
              Navigator.pop(sheetContext);
              unawaited(openNotification(this.context, ref, group));
            },
            onFollowBack: (n) => unawaited(followBack(this.context, ref, n)),
          ),
          announcements: _AnnouncementList(
            items: _items,
            loading: _loading,
            announcementError: _announcementError,
            releaseError: _releaseError,
            readIds: _readIds,
            onMarkAllRead: () => _markAllRead(setSheetState, sheetContext),
            onOpen: (item) {
              unawaited(_markRead(item, setSheetState));
              _openItem(item);
            },
          ),
        ),
      ),
    );
  }

  int get _unreadAnnouncements =>
      _items.where((item) => !_readIds.contains(item.id)).length;

  Future<void> _markAllRead(
    StateSetter setSheetState,
    BuildContext sheetContext,
  ) async {
    final unreadIds = _items
        .where((item) => !_readIds.contains(item.id))
        .map((item) => item.id)
        .toList();
    if (unreadIds.isEmpty) return;

    _readIds.addAll(unreadIds);
    setState(() {});
    setSheetState(() {});
    try {
      await _repository.markAnnouncementsRead(unreadIds);
    } catch (e) {
      logDebug('Could not save announcement read state: $e');
      if (!mounted) return;
      _readIds.removeAll(unreadIds);
      setState(() {});
      if (sheetContext.mounted) setSheetState(() {});
      _showError('Could not mark announcements as read.');
    }
  }

  Future<void> _markRead(
    AnnouncementItem item,
    StateSetter setSheetState,
  ) async {
    if (!_readIds.add(item.id)) return;
    setState(() {});
    setSheetState(() {});
    try {
      await _repository.markAnnouncementsRead([item.id]);
    } catch (e) {
      logDebug('Could not save announcement read state: $e');
      if (!mounted) return;
      _readIds.remove(item.id);
      setState(() {});
      setSheetState(() {});
      _showError('Could not save that this announcement was read.');
    }
  }

  Future<void> _openItem(AnnouncementItem item) async {
    final link = item.isUpdate
        ? item.downloadUrl ?? item.linkUrl
        : item.linkUrl;
    final attachmentName = item.downloadUrl == null
        ? null
        : Uri.tryParse(item.downloadUrl!)?.pathSegments.lastOrNull;
    final actionLabel = item.isUpdate
        ? (item.downloadUrl == null ? 'View release' : 'Download update')
        : 'Open announcement link';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.88,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: context.eco.mintLight,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.notifications_outlined,
                                  size: 16,
                                  color: context.eco.accent,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Notification',
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: context.eco.greenInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: context.eco.surfaceMuted,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.lock_outline, size: 14),
                                SizedBox(width: 4),
                                Text(
                                  'Read-only',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.eco.surfaceMuted,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: context.eco.mintSoft,
                              foregroundColor: context.eco.greenInk,
                              child: Icon(
                                item.isUpdate
                                    ? Icons.system_update_alt
                                    : Icons.campaign_outlined,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.source,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.isUpdate
                                        ? 'App update'
                                        : 'Announcement',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: context.eco.textSecondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _formatPublishedAt(item.publishedAt),
                              textAlign: TextAlign.end,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: context.eco.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        item.title,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: context.eco.textPrimary,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SelectableText(
                        item.message,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: context.eco.textSecondary,
                          height: 1.55,
                        ),
                      ),
                      if (link != null) ...[
                        const SizedBox(height: 20),
                        Material(
                          color: context.eco.surfaceMuted,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              Navigator.pop(dialogContext);
                              _openLink(
                                link,
                                item.isUpdate
                                    ? 'Could not open the APK download.'
                                    : 'Could not open the announcement link.',
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: context.eco.cardBorder),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: context.eco.mintLight,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      item.isUpdate
                                          ? Icons.android
                                          : Icons.link,
                                      color: context.eco.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          attachmentName ??
                                              (item.isUpdate
                                                  ? item.versionTag ??
                                                        'App release'
                                                  : actionLabel),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          item.downloadUrl != null
                                              ? 'APK file · ${item.versionTag ?? 'Latest version'}'
                                              : item.isUpdate
                                              ? 'Release details'
                                              : 'Related link',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: context.eco.textSecondary,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.open_in_new,
                                    color: context.eco.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: context.eco.mintLight.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 18,
                              color: context.eco.textSecondary,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                item.isUpdate
                                    ? 'App update information'
                                    : 'Announcement from ${item.source}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: context.eco.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatPublishedAt(DateTime date) {
    final today = DateUtils.isSameDay(date, DateTime.now());
    final yesterday = DateUtils.isSameDay(
      date,
      DateTime.now().subtract(const Duration(days: 1)),
    );
    final day = today
        ? 'Today'
        : yesterday
        ? 'Yesterday'
        : '${date.month}/${date.day}/${date.year}';
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour < 12 ? 'AM' : 'PM';
    return '$day · $hour:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    // Count announcements only once their read state has loaded, so the
    // badge never flashes every announcement as unread first.
    final unreadCount =
        (_loading ? 0 : _unreadAnnouncements) +
        ref.watch(notificationsProvider).unreadCount;
    return IconButton(
      tooltip: unreadCount == 0
          ? 'Notifications'
          : 'Notifications, $unreadCount unread',
      onPressed: _openAnnouncements,
      icon: Badge(
        isLabelVisible: unreadCount > 0,
        label: Text(unreadCount > 9 ? '9+' : '$unreadCount'),
        child: Icon(Icons.notifications_none, color: widget.iconColor),
      ),
    );
  }
}

/// Activity · N | Announcements chips above the two lists.
class _BellSheet extends ConsumerStatefulWidget {
  const _BellSheet({
    required this.startOnActivity,
    required this.announcementsUnread,
    required this.activity,
    required this.announcements,
  });

  final bool startOnActivity;
  final int announcementsUnread;
  final Widget activity;
  final Widget announcements;

  @override
  ConsumerState<_BellSheet> createState() => _BellSheetState();
}

class _BellSheetState extends ConsumerState<_BellSheet> {
  late bool _activity = widget.startOnActivity;

  @override
  Widget build(BuildContext context) {
    final activityUnread = ref.watch(notificationsProvider).unreadCount;
    Widget chip(String label, int count, bool selected, VoidCallback onTap) {
      final eco = context.eco;
      return Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? eco.greenInk : eco.surfaceMuted,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Text(
                count > 0 ? '$label \u00b7 $count' : label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                  color: selected ? Colors.white : eco.textPrimary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.86,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                chip('Activity', activityUnread, _activity, () {
                  setState(() => _activity = true);
                }),
                const SizedBox(width: 8),
                chip(
                  'Announcements',
                  widget.announcementsUnread,
                  !_activity,
                  () => setState(() => _activity = false),
                ),
              ],
            ),
          ),
          Expanded(
            child: _activity ? widget.activity : widget.announcements,
          ),
        ],
      ),
    );
  }
}
