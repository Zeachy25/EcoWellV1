part of 'announcement_bell.dart';

// The announcements list sheet and the unread count badge.

enum _AnnouncementFilter { all, unread, updates }

class _AnnouncementList extends StatefulWidget {
  const _AnnouncementList({
    required this.items,
    required this.loading,
    required this.announcementError,
    required this.releaseError,
    required this.readIds,
    required this.onMarkAllRead,
    required this.onOpen,
  });

  final List<AnnouncementItem> items;
  final bool loading;
  final String? announcementError;
  final String? releaseError;
  final Set<String> readIds;
  final Future<void> Function() onMarkAllRead;
  final ValueChanged<AnnouncementItem> onOpen;

  @override
  State<_AnnouncementList> createState() => _AnnouncementListState();
}

class _AnnouncementListState extends State<_AnnouncementList> {
  _AnnouncementFilter _filter = _AnnouncementFilter.all;

  @override
  Widget build(BuildContext context) {
    final errors = [
      if (widget.announcementError != null) widget.announcementError!,
      if (widget.releaseError != null) widget.releaseError!,
    ];
    final unreadCount = widget.items
        .where((item) => !widget.readIds.contains(item.id))
        .length;
    final filteredItems = widget.items.where((item) {
      return switch (_filter) {
        _AnnouncementFilter.all => true,
        _AnnouncementFilter.unread => !widget.readIds.contains(item.id),
        _AnnouncementFilter.updates => item.isUpdate,
      };
    }).toList();
    final notificationRows = <Widget>[];
    for (final group in _groupItems(filteredItems)) {
      notificationRows.add(_buildGroupHeader(context, group));
      for (final item in group.value) {
        notificationRows.add(_buildCard(context, item));
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final requestedHeight = MediaQuery.sizeOf(context).height * 0.86;
        final height =
            constraints.maxHeight.isFinite &&
                constraints.maxHeight < requestedHeight
            ? constraints.maxHeight
            : requestedHeight;
        return SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Notifications',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _CountBadge(count: unreadCount, label: 'new'),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    TextButton.icon(
                      onPressed: unreadCount == 0 ? null : widget.onMarkAllRead,
                      icon: const Icon(Icons.done_all, size: 18),
                      label: const Text('Mark all as read'),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  children: [
                    _filterChip(
                      _AnnouncementFilter.all,
                      'All',
                      widget.items.length,
                    ),
                    _filterChip(
                      _AnnouncementFilter.unread,
                      'Unread',
                      unreadCount,
                    ),
                    _filterChip(
                      _AnnouncementFilter.updates,
                      'Updates',
                      widget.items.where((item) => item.isUpdate).length,
                    ),
                  ],
                ),
              ),
              if (errors.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      errors.join('\n'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              if (widget.loading) const AppLinearProgress(),
              Expanded(
                child: widget.loading && widget.items.isEmpty
                    ? ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        itemCount: 3,
                        itemBuilder: (_, _) => const NotificationSkeleton(),
                      )
                    : filteredItems.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.items.isEmpty
                                    ? Icons.notifications_none
                                    : Icons.filter_alt_off_outlined,
                                size: 40,
                                color: context.eco.textTertiary,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                widget.items.isEmpty
                                    ? 'No notifications yet.'
                                    : 'No notifications in this filter.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(color: context.eco.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        itemCount: notificationRows.length,
                        itemBuilder: (context, index) =>
                            notificationRows[index],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _filterChip(_AnnouncementFilter filter, String label, int count) {
    final selected = _filter == filter;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text('$label ($count)'),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _filter = filter),
        backgroundColor: context.eco.infoLight,
        selectedColor: AppColors.primaryGreen,
        labelStyle: TextStyle(
          color: selected ? Colors.white : context.eco.textPrimary,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget _buildGroupHeader(
    BuildContext context,
    MapEntry<DateTime, List<AnnouncementItem>> group,
  ) {
    final unreadCount = group.value
        .where((item) => !widget.readIds.contains(item.id))
        .length;
    final readCount = group.value.length - unreadCount;
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final label = DateUtils.isSameDay(group.key, today)
        ? 'Today'
        : DateUtils.isSameDay(group.key, yesterday)
        ? 'Yesterday'
        : _formatDate(group.key);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: context.eco.textSecondary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const Spacer(),
          if (unreadCount > 0)
            Text(
              '$unreadCount Unread',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: context.eco.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (unreadCount > 0 && readCount > 0)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 5),
              child: Text('·'),
            ),
          if (readCount > 0)
            Text(
              '$readCount Read',
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: context.eco.textTertiary),
            ),
        ],
      ),
    );
  }

  Widget _buildCard(BuildContext context, AnnouncementItem item) {
    final unread = !widget.readIds.contains(item.id);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: unread ? context.eco.infoLight : context.eco.surface,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: () => widget.onOpen(item),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: unread
                    ? AppColors.primaryGreen.withValues(alpha: 0.16)
                    : context.eco.cardBorder,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: unread ? AppColors.primaryGreen : Colors.transparent,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(15),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 13),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: item.isUpdate
                                ? context.eco.mintLight
                                : context.eco.infoLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            item.isUpdate
                                ? Icons.system_update_alt
                                : Icons.campaign_outlined,
                            color: item.isUpdate
                                ? context.eco.accent
                                : colorScheme.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.source.toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: context.eco.textSecondary,
                                            letterSpacing: 0.35,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                  if (unread) ...[
                                    const SizedBox(width: 5),
                                    _CountBadge(count: 0, label: 'Unread'),
                                  ],
                                  const SizedBox(width: 7),
                                  Text(
                                    _formatTimeAgo(item.publishedAt),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: context.eco.textSecondary,
                                        ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 7),
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: context.eco.textPrimary,
                                      fontWeight: unread
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: context.eco.textSecondary,
                                      height: 1.35,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          item.isUpdate
                              ? Icons.download_outlined
                              : item.linkUrl == null
                              ? Icons.chevron_right
                              : Icons.open_in_new,
                          size: 18,
                          color: context.eco.textTertiary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<MapEntry<DateTime, List<AnnouncementItem>>> _groupItems(
    List<AnnouncementItem> items,
  ) {
    final groups = <DateTime, List<AnnouncementItem>>{};
    for (final item in items) {
      final day = DateUtils.dateOnly(item.publishedAt);
      groups.putIfAbsent(day, () => []).add(item);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final day in days) MapEntry(day, groups[day]!)];
  }

  String _formatDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _formatTimeAgo(DateTime date) {
    final elapsed = DateTime.now().difference(date);
    if (elapsed.isNegative || elapsed.inMinutes < 1) return 'Just now';
    if (elapsed.inMinutes < 60) return '${elapsed.inMinutes}m ago';
    if (elapsed.inHours < 24) return '${elapsed.inHours}h ago';
    if (elapsed.inDays == 1) return 'Yesterday';
    if (elapsed.inDays < 7) return '${elapsed.inDays}d ago';
    return '${date.month}/${date.day}';
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, required this.label});

  final int count;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: count == 0
            ? AppColors.primaryGreen
            : AppColors.primaryGreen.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        count == 0 ? label : '$count $label',
        style: TextStyle(
          color: count == 0 ? Colors.white : context.eco.accent,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
