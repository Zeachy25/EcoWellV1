import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../data/photo_location.dart';

/// One photo chosen in [PostPhotoPickerScreen]: the original file (with its
/// location data, which the upload removes) and where it was taken.
class PickedPostPhoto {
  const PickedPostPhoto(this.file, this.spot);
  final XFile file;
  final PhotoSpot? spot;
}

/// EcoWell's own photo picker for posts (Android). The system photo picker
/// removes photo locations on most Android phones; this one asks for
/// "media location" access, so photos keep theirs. A pin on a photo means
/// it has a location. Returns the chosen photos, or null when closed.
class PostPhotoPickerScreen extends StatefulWidget {
  const PostPhotoPickerScreen({super.key, required this.maxPhotos});

  /// How many more photos the post can take.
  final int maxPhotos;

  @override
  State<PostPhotoPickerScreen> createState() => _PostPhotoPickerScreenState();
}

class _PostPhotoPickerScreenState extends State<PostPhotoPickerScreen> {
  static const _pageSize = 90;

  final _scroll = ScrollController();
  final List<AssetEntity> _selected = [];

  /// Location per asset id, read once (null = none).
  final Map<String, Future<PhotoSpot?>> _spots = {};

  List<AssetPathEntity> _albums = [];
  AssetPathEntity? _album;
  List<AssetEntity> _assets = [];
  PermissionState? _permission;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _returning = false;
  int _page = 0;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadMoreNearEnd);
    _load();
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_loadMoreNearEnd)
      ..dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _assets = [];
    });
    try {
      final permission = await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: RequestType.image,
            // Keeps the location inside photos (ACCESS_MEDIA_LOCATION).
            mediaLocation: true,
          ),
        ),
      );
      if (!mounted || request != _request) return;
      setState(() => _permission = permission);
      if (!permission.hasAccess) {
        setState(() => _loading = false);
        return;
      }
      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        filterOption: FilterOptionGroup(
          orders: const [
            OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
      if (!mounted || request != _request) return;
      _albums = albums;
      _album = albums.where((a) => a.isAll).firstOrNull ?? albums.firstOrNull;
      await _loadPage(reset: true);
    } catch (e) {
      logDebug('Post photo picker error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadPage({required bool reset}) async {
    final album = _album;
    if (album == null) {
      setState(() {
        _loading = false;
        _hasMore = false;
      });
      return;
    }
    if (_loadingMore) return;
    final request = _request;
    final page = reset ? 0 : _page;
    if (!reset) setState(() => _loadingMore = true);
    try {
      final assets = await album.getAssetListPaged(page: page, size: _pageSize);
      if (!mounted || request != _request || album != _album) return;
      setState(() {
        _assets = reset ? assets : [..._assets, ...assets];
        _page = page + 1;
        _hasMore = assets.length == _pageSize;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      logDebug('Post photo page error: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _loadMoreNearEnd() {
    if (_scroll.position.extentAfter < 600 &&
        !_loading &&
        !_loadingMore &&
        _hasMore) {
      _loadPage(reset: false);
    }
  }

  Future<void> _chooseAlbum() async {
    if (_albums.length < 2) return;
    final picked = await showEcoSheet<AssetPathEntity>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final album in _albums)
              ListTile(
                title: Text(album.name),
                selected: album == _album,
                onTap: () => Navigator.pop(context, album),
              ),
          ],
        ),
      ),
    );
    if (picked == null || picked == _album || !mounted) return;
    setState(() {
      _album = picked;
      _request++;
    });
    await _loadPage(reset: true);
  }

  Future<PhotoSpot?> _spotFor(AssetEntity asset) {
    return _spots[asset.id] ??= () async {
      try {
        // Nullable on purpose: works whether this photo_manager version
        // returns LatLng or LatLng?.
        final LatLng? ll = await asset.latlngAsync();
        final lat = (ll?.latitude as num?)?.toDouble() ?? 0;
        final lng = (ll?.longitude as num?)?.toDouble() ?? 0;
        if (lat == 0 && lng == 0) return null;
        return PhotoSpot(
          lat: lat,
          lng: lng,
          fromCamera: false,
          takenAt: asset.createDateTime,
        );
      } catch (e) {
        logDebug('Photo location (gallery) error: $e');
        return null;
      }
    }();
  }

  void _toggle(AssetEntity asset) {
    setState(() {
      if (_selected.contains(asset)) {
        _selected.remove(asset);
      } else if (_selected.length < widget.maxPhotos) {
        _selected.add(asset);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You can add ${widget.maxPhotos} more '
              '${widget.maxPhotos == 1 ? 'photo' : 'photos'}.',
            ),
          ),
        );
      }
    });
  }

  Future<void> _done() async {
    if (_selected.isEmpty || _returning) return;
    setState(() => _returning = true);
    final result = <PickedPostPhoto>[];
    for (final asset in _selected) {
      // The original file keeps its location; the upload removes it.
      final file = await asset.originFile;
      if (file == null) continue;
      var spot = await _spotFor(asset);
      spot ??= await readPhotoSpot(XFile(file.path));
      result.add(PickedPostPhoto(XFile(file.path), spot));
    }
    if (!mounted) return;
    if (result.isEmpty) {
      setState(() => _returning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load these photos.')),
      );
      return;
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final n = _selected.length;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        centerTitle: true,
        title: InkWell(
          onTap: _chooseAlbum,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _album?.isAll ?? true ? 'Recents' : _album!.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_albums.length > 1) const Icon(Icons.expand_more),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: eco.mintLight,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.location_on,
                  size: 18,
                  color: AppColors.primaryGreen,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Photos with a pin have a location. EcoWell adds it to '
                    'your post.',
                    style: TextStyle(fontSize: 12.5, color: eco.textPrimary),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _grid(eco)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: eco.cardBorder)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$n of ${widget.maxPhotos} selected',
                  style: TextStyle(fontSize: 13, color: eco.textSecondary),
                ),
              ),
              FilledButton(
                onPressed: n == 0 || _returning ? null : _done,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                ),
                child: _returning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        n == 0
                            ? 'Add photos'
                            : 'Add $n ${n == 1 ? 'photo' : 'photos'}',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _grid(EcoColors eco) {
    final permission = _permission;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (permission != null && !permission.hasAccess) {
      return _Message(
        text: 'Allow EcoWell to see your photos to add them to a post.',
        action: 'Open settings',
        onAction: () async {
          await PhotoManager.openSetting();
          if (mounted) await _load();
        },
      );
    }
    if (_assets.isEmpty) {
      return const _Message(text: 'No photos yet.');
    }
    final limited = permission?.isLimited ?? false;
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        if (limited)
          SliverToBoxAdapter(
            child: TextButton(
              onPressed: () async {
                await PhotoManager.presentLimited(type: RequestType.image);
                if (mounted) await _load();
              },
              child: const Text('Choose more photos EcoWell can see'),
            ),
          ),
        SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) {
              final asset = _assets[i];
              final order = _selected.indexOf(asset);
              return _Tile(
                asset: asset,
                order: order < 0 ? null : order + 1,
                spot: _spotFor(asset),
                onTap: () => _toggle(asset),
              );
            },
            childCount: _assets.length,
          ),
        ),
        if (_loadingMore)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.asset,
    required this.order,
    required this.spot,
    required this.onTap,
  });

  final AssetEntity asset;

  /// 1-based selection number, null when not selected.
  final int? order;
  final Future<PhotoSpot?> spot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = order != null;
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? 'Photo, selected $order' : 'Photo',
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _Thumb(asset: asset),
            if (selected)
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.mintGreen, width: 3),
                ),
              ),
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? AppColors.primaryGreen : Colors.black26,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: selected
                    ? Text(
                        '$order',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
              ),
            ),
            Positioned(
              left: 6,
              bottom: 6,
              child: FutureBuilder<PhotoSpot?>(
                future: spot,
                builder: (context, snap) => snap.data == null
                    ? const SizedBox.shrink()
                    : Container(
                        width: 20,
                        height: 20,
                        decoration: const BoxDecoration(
                          color: Color(0xCC0D2E1F),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.location_on,
                          size: 13,
                          color: Colors.white,
                          semanticLabel: 'Has a location',
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb({required this.asset});
  final AssetEntity asset;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late final Future<Uint8List?> _bytes = widget.asset.thumbnailDataWithSize(
    const ThumbnailSize.square(240),
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snap) {
        final b = snap.data;
        if (b == null) return ColoredBox(color: context.eco.surfaceMuted);
        return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.eco.textSecondary),
            ),
            if (action != null) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}
