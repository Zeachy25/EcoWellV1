import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/region.dart';
import '../../../core/logger.dart';
import '../../../core/theme/status_bar.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/glass.dart';
import '../../home/domain/home_glass_data.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../data/visit_habits_provider.dart';
import '../data/weather_providers.dart';
import '../domain/weather_advice.dart';
import '../domain/weather_models.dart';

/// Weather outlook (Liquid Glass): the suggested place's photo behind the
/// current weather, then the hourly outlook, the 7-day range and nearby
/// green spaces, all on frosted panels. Opened from the weather pill on
/// Home. Follows the app theme (Light, System or Dark), like Home.
class WeatherForecastScreen extends ConsumerWidget {
  const WeatherForecastScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forecast = ref.watch(weatherForecastProvider);
    final habits = ref.watch(visitHabitsProvider).value;
    final spaces = ref.watch(greenSpacesProvider);
    final position = ref.watch(weatherPositionProvider);
    final list = spaces.value;
    final photo = list == null
        ? null
        : pickNearestPlace(list, position.value)?.photoUrl;
    final topInset = MediaQuery.paddingOf(context).top;

    Future<void> refresh() async {
      ref.invalidate(weatherForecastProvider);
      await ref.read(weatherForecastProvider.future);
    }

    final g = context.glass;

    // Back, title and refresh. On the photo it is white; without the photo
    // (loading, error) it uses dark icons in the light theme.
    Widget bar({bool onPhoto = true}) {
      final onLight = !onPhoto && !g.isDark;
      return Padding(
        padding: EdgeInsets.fromLTRB(16, topInset + 10, 16, 0),
        child: Row(
          children: [
            GlassIconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).maybePop(),
              onLight: onLight,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Weather outlook',
                style: TextStyle(
                  color: onLight ? g.text : Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  shadows: onLight || g.isDark ? null : _photoTextShadow,
                ),
              ),
            ),
            GlassIconButton(
              tooltip: 'Refresh forecast',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(weatherForecastProvider),
              onLight: onLight,
            ),
          ],
        ),
      );
    }

    return StatusBarStyle(
      // Light status icons over the darkened photo (or the dark theme).
      darkBackground: g.isDark || forecast.hasValue,
      child: Scaffold(
        backgroundColor: g.background,
        body: forecast.when(
          loading: () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bar(onPhoto: false),
              const Expanded(child: WeatherSkeleton()),
            ],
          ),
          error: (error, _) {
            logDebug('Weather forecast error: $error');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                bar(onPhoto: false),
                Expanded(
                  child: _ForecastError(
                    onRetry: () => ref.invalidate(weatherForecastProvider),
                  ),
                ),
              ],
            );
          },
          data: (data) => RefreshIndicator(
            color: g.accent,
            onRefresh: refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Stack(
                children: [
                  _Backdrop(photoUrl: photo),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      bar(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 30, 22, 0),
                        child: _Now(
                          data: data.current,
                          bestTime: bestTimeLine(
                            data.hourly,
                            DateTime.now(),
                            habits,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                        child: _HourlyOutlook(hours: data.hourly),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: _SevenDay(days: data.daily),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 26, 16, 0),
                        child: _NearbyPlaces(
                          spaces: spaces,
                          position: position,
                          tip: shortWeatherTip(data.current),
                          onOpen: (space) =>
                              context.push('/navigate', extra: space),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          18,
                          16,
                          24 + MediaQuery.viewPaddingOf(context).bottom,
                        ),
                        child: Text(
                          'Weather forecast by Open-Meteo',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: g.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Photo at the top, fading into the page.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.photoUrl});

  final String? photoUrl;

  static Widget _fallback() =>
      Image.asset('assets/images/f2.png', fit: BoxFit.cover);

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final url = photoUrl?.trim() ?? '';
    return ExcludeSemantics(
      child: SizedBox(
        height: 620,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            url.isEmpty
                ? _fallback()
                : CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => _fallback(),
                    errorWidget: (_, _, _) => _fallback(),
                  ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: g.isDark
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.55, 1],
                        colors: [
                          const Color(0x40071410),
                          const Color(0x99071410),
                          g.background,
                        ],
                      )
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.4, 0.62, 1],
                        colors: [
                          const Color(0x730A1E14),
                          const Color(0x330A1E14),
                          g.background.withValues(alpha: 0),
                          g.background,
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sun yellow, clouds grey-green, rain blue (deeper shades on light).
Color _iconColor(BuildContext context, int code) {
  final dark = context.glass.isDark;
  if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82) || code >= 95) {
    return dark ? const Color(0xFF9CC9FF) : const Color(0xFF3D7EF0);
  }
  if (code <= 1) return dark ? const Color(0xFFF2C94C) : const Color(0xFFE9A23A);
  return dark ? const Color(0xFFDDEFE5) : const Color(0xFF6B8378);
}

/// Soft shadow that keeps white text readable on a bright photo.
const _photoTextShadow = [Shadow(color: Color(0x59000000), blurRadius: 10)];

/// "MATI CITY · NOW", the big temperature, the chips and the tip. The
/// top part is on the photo, so it stays white in both themes.
class _Now extends StatelessWidget {
  const _Now({required this.data, required this.bestTime});

  final WeatherData data;
  final String? bestTime;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final shadows = g.isDark ? null : _photoTextShadow;
    final town = data.placeLabel.split(',').first.trim();
    return Semantics(
      container: true,
      label:
          'Now in $town: ${data.tempC.round()} degrees, ${data.description}, '
          'feels like ${data.feelsLikeC.round()}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Text(
              '${town.toUpperCase()} · NOW',
              style: TextStyle(
                color: g.photoAccent,
                fontSize: 13,
                letterSpacing: 2,
                fontWeight: g.isDark ? FontWeight.w700 : FontWeight.w800,
                shadows: shadows,
              ),
            ),
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${data.tempC.round()}°',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 96,
                    fontWeight: FontWeight.w200,
                    height: 0.95,
                    shadows: shadows,
                  ),
                ),
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // On the photo: the bright icon colours in both themes.
                      Icon(
                        data.icon,
                        size: 34,
                        color: data.code <= 1
                            ? const Color(0xFFF2C94C)
                            : Colors.white,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        data.description,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          shadows: shadows,
                        ),
                      ),
                      Text(
                        'Feels like ${data.feelsLikeC.round()}°',
                        style: TextStyle(
                          color: const Color(0xE6FFFFFF),
                          fontSize: 13,
                          shadows: shadows,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GlassChip(
                icon: Icons.water_drop_outlined,
                label: 'Humidity ${data.humidity}%',
              ),
              GlassChip(
                icon: Icons.air,
                label: 'Wind ${data.windKmh.round()} km/h',
              ),
              GlassChip(
                icon: Icons.wb_sunny_outlined,
                label: uvLabel(data.uvIndex),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: g.isDark
                  ? g.accent.withValues(alpha: 0.16)
                  : const Color(0xD1FFFFFF),
              borderRadius: BorderRadius.circular(16),
              border: g.isDark
                  ? Border.all(color: g.accent.withValues(alpha: 0.35))
                  : Border(left: BorderSide(color: g.accent, width: 4)),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  if (bestTime != null)
                    TextSpan(
                      text: '$bestTime. ',
                      style: TextStyle(
                        color: g.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  TextSpan(text: data.tip),
                ],
              ),
              style: TextStyle(color: g.text, fontSize: 13.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelLabel extends StatelessWidget {
  const _PanelLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: context.glass.accent,
      fontSize: 12,
      letterSpacing: 1.5,
      fontWeight: FontWeight.w800,
    ),
  );
}

/// The next hours in a frosted strip; the current hour is highlighted.
class _HourlyOutlook extends StatelessWidget {
  const _HourlyOutlook({required this.hours});

  final List<WeatherHour> hours;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return GlassPanel(
      blur: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PanelLabel('HOURLY OUTLOOK'),
          const SizedBox(height: 12),
          if (hours.isEmpty)
            Text(
              'Hourly forecast is unavailable.',
              style: TextStyle(color: g.textSecondary),
            )
          else
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: hours.length,
                separatorBuilder: (_, _) => const SizedBox(width: 4),
                itemBuilder: (context, i) {
                  final h = hours[i];
                  final now = i == 0;
                  return Semantics(
                    label:
                        '${now ? 'Now' : formatHour(h.time)}: '
                        '${h.temperatureC.round()} degrees, ${h.description}',
                    excludeSemantics: true,
                    child: Container(
                      width: 52,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: now ? g.accentSoft : null,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            now ? 'Now' : formatHour(h.time),
                            style: TextStyle(
                              color: g.textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            h.icon,
                            size: 22,
                            color: _iconColor(context, h.code),
                          ),
                          const Spacer(),
                          Text(
                            '${h.temperatureC.round()}°',
                            style: TextStyle(
                              color: g.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Seven days: low, a green-to-yellow range bar, high.
class _SevenDay extends StatelessWidget {
  const _SevenDay({required this.days});

  final List<WeatherDay> days;

  static String _dayLabel(DateTime date, int index) {
    if (index == 0) return 'Today';
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return weekdays[date.weekday - 1];
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final lo = days.isEmpty ? 0.0 : days.map((d) => d.lowC).reduce(math.min);
    final hi = days.isEmpty ? 1.0 : days.map((d) => d.highC).reduce(math.max);
    final span = math.max(1.0, hi - lo);
    final barColors = g.isDark
        ? const [Color(0xFF8DE2C8), Color(0xFFF2C94C)]
        : const [Color(0xFF38B289), Color(0xFFE9A23A)];

    return GlassPanel(
      blur: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PanelLabel('7-DAY TRAJECTORY'),
          if (days.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Daily forecast is unavailable.',
                style: TextStyle(color: g.textSecondary),
              ),
            ),
          for (var i = 0; i < days.length; i++)
            Semantics(
              label:
                  '${_dayLabel(days[i].date, i)}: ${days[i].description}, '
                  'low ${days[i].lowC.round()}, high ${days[i].highC.round()}'
                  '${days[i].precipitationProbability > 0 ? ', ${days[i].precipitationProbability}% chance of rain' : ''}',
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(top: BorderSide(color: g.divider)),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 52,
                      child: Text(
                        _dayLabel(days[i].date, i),
                        style: TextStyle(
                          color: g.text,
                          fontSize: 14,
                          fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      days[i].icon,
                      size: 22,
                      color: _iconColor(context, days[i].code),
                    ),
                    SizedBox(
                      width: 40,
                      child: Text(
                        '${days[i].lowC.round()}°',
                        textAlign: TextAlign.right,
                        style: TextStyle(color: g.textTertiary, fontSize: 13.5),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final w = c.maxWidth;
                            final left = (days[i].lowC - lo) / span * w;
                            final width = math.max(
                              8.0,
                              (days[i].highC - days[i].lowC) / span * w,
                            );
                            return SizedBox(
                              height: 6,
                              child: Stack(
                                children: [
                                  Container(
                                    decoration: BoxDecoration(
                                      color: g.isDark
                                          ? const Color(0x1FFFFFFF)
                                          : g.divider,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                  Positioned(
                                    left: left.clamp(
                                      0.0,
                                      math.max(0.0, w - width),
                                    ),
                                    width: width,
                                    top: 0,
                                    bottom: 0,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(3),
                                        gradient: LinearGradient(
                                          colors: barColors,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '${days[i].highC.round()}°',
                        style: TextStyle(
                          color: g.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Good for this weather": nearby green spaces, nearest first.
class _NearbyPlaces extends StatelessWidget {
  const _NearbyPlaces({
    required this.spaces,
    required this.position,
    required this.tip,
    required this.onOpen,
  });

  final AsyncValue<List<GreenSpace>> spaces;
  final AsyncValue<Position?> position;
  final String tip;
  final ValueChanged<GreenSpace> onOpen;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    Widget message(String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(text, style: TextStyle(color: g.textSecondary)),
    );

    final Widget body = spaces.when(
      loading: () => Padding(
        padding: const EdgeInsets.all(20),
        child: Center(child: AppProgressIndicator.inline(color: g.accent)),
      ),
      error: (error, _) {
        logDebug('Nearby weather places error: $error');
        return message('Nearby green spaces are unavailable right now.');
      },
      data: (items) {
        if (items.isEmpty) {
          return message('No green spaces are available to suggest yet.');
        }
        final current = position.hasValue ? position.value : null;
        final lat = current?.latitude ?? kRegionLat;
        final lng = current?.longitude ?? kRegionLng;
        double dist(GreenSpace s) =>
            Geolocator.distanceBetween(lat, lng, s.lat, s.lng);
        final sorted = [...items]..sort((a, b) => dist(a).compareTo(dist(b)));
        return Column(
          children: [
            for (final s in sorted.take(4))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _PlaceRow(
                  space: s,
                  distance: current == null ? null : _formatDistance(dist(s)),
                  onTap: () => onOpen(s),
                ),
              ),
          ],
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Good for this weather',
          style: TextStyle(
            color: g.text,
            fontSize: 18,
            fontWeight: g.isDark ? FontWeight.w600 : FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(tip, style: TextStyle(color: g.textSecondary, fontSize: 12.5)),
        body,
      ],
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.space,
    required this.distance,
    required this.onTap,
  });

  final GreenSpace space;
  final String? distance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final photo = space.photoUrl?.trim() ?? '';
    final placeholder = Container(
      color: g.accentSoft,
      alignment: Alignment.center,
      child: Icon(Icons.park_outlined, color: g.accent),
    );
    final meta = [?distance, space.categoryLabel].join(' · ');
    return GlassPanel(
      radius: 20,
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      semanticLabel: '${space.name}. $meta. Get directions',
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 56,
              height: 56,
              child: photo.isEmpty
                  ? placeholder
                  : CachedNetworkImage(
                      imageUrl: photo,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => placeholder,
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  space.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: g.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: g.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: g.textTertiary),
        ],
      ),
    );
  }
}

class _ForecastError extends StatelessWidget {
  const _ForecastError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined, color: g.textSecondary, size: 42),
            const SizedBox(height: 12),
            Text(
              'Could not load the weather forecast.',
              textAlign: TextAlign.center,
              style: TextStyle(color: g.text),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(88, 44),
                backgroundColor: g.accent,
                foregroundColor: g.onAccent,
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDistance(double meters) => meters >= 1000
    ? '${(meters / 1000).toStringAsFixed(1)} km'
    : '${meters.round()} m';
