// ui/widgets/common_widgets.dart
// Reusable, theme-driven building blocks shared across screens:
// section headers, artwork cards, track rows, and empty states.
// All styling pulls from AppColors / AppText / AppRadius — no magic values.

import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../theme/motion.dart';
import '../ui_helpers.dart';

/// Section heading (20/28 semibold) with an optional one-line subtitle and a
/// trailing action ("See all" text or a custom widget).
class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Optional trailing widget (e.g. a [GlassPillButton]). Takes precedence
  /// over [actionLabel] when provided.
  final Widget? action;

  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.screenMargin, 0,
          AppSpacing.screenMargin, AppSpacing.gutter),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w600)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: cs.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
          if (action != null)
            action!
          else if (actionLabel != null)
            TextButton(
              onPressed: () {
                AppHaptics.selection();
                onAction?.call();
              },
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// Small, lightweight pill action — translucent glass fill + hairline border,
/// an optional leading icon, and a press-scale. Clearly reads as tappable
/// (unlike plain text) while staying visually quiet. ~34dp tall.
class GlassPillButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final VoidCallback onTap;

  const GlassPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      visualDensity: VisualDensity.compact,
      shape: const StadiumBorder(),
    );
    if (icon != null) {
      return FilledButton.tonalIcon(
        onPressed: () {
          AppHaptics.light();
          onTap();
        },
        style: style,
        icon: Icon(icon, size: 16),
        label: Text(label),
      );
    }
    return FilledButton.tonal(
      onPressed: () {
        AppHaptics.light();
        onTap();
      },
      style: style,
      child: Text(label),
    );
  }
}

/// Rounded artwork on a #15151B well (so it never disappears into the
/// obsidian canvas). Falls back to a music-note placeholder.
class ArtImage extends StatelessWidget {
  final String url;
  final double size;
  final double radius;
  final BoxFit fit;

  const ArtImage({
    super.key,
    required this.url,
    this.size = 56,
    this.radius = AppRadius.thumb,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    final br = BorderRadius.circular(radius);
    // `size: double.infinity` means "fill the available width as a square"
    // (used inside grids, e.g. the Library playlists grid). A fixed height of
    // infinity would be an unbounded-constraint error inside a Column, so in
    // that case we size with AspectRatio(1) and a fixed fallback icon size.
    final bool fill = !size.isFinite;
    final double iconSize = fill ? 44 : size * 0.38;

    // Decode the artwork at (roughly) the resolution it's actually drawn at,
    // not the source resolution. ThumbUtil already picks the right URL tier;
    // this caps the *decoded bitmap* too, cutting decode time + image-cache
    // memory (the Library grid's measured scroll jank). For grid tiles
    // (size == infinity) we derive the on-screen width from a 2-column layout.
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final double logicalW =
        fill ? (MediaQuery.sizeOf(context).width - 56) / 2 : size;
    final int cacheW = (logicalW * dpr).round().clamp(1, 4096);

    final cs = Theme.of(context).colorScheme;
    final isWideSource =
        url.contains('ytimg.com') || url.contains('img.youtube.com');

    Widget buildImage() {
      if (url.isEmpty) {
        return Center(
          child: Icon(Icons.music_note_rounded,
              color: cs.onSurfaceVariant, size: iconSize),
        );
      }
      if (isWideSource && fit == BoxFit.cover) {
        // Non-square source (e.g. 16:9 YouTube frame): show the whole image
        // over a matching blurred backdrop instead of cropping off content.
        return Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: cacheW,
                memCacheHeight: cacheW,
                placeholder: (_, __) =>
                    Container(color: cs.surfaceContainerHigh),
                errorWidget: (_, __, ___) =>
                    Container(color: cs.surfaceContainerHigh),
              ),
            ),
            ColoredBox(color: Colors.black.withValues(alpha: 0.25)),
            CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              memCacheWidth: cacheW,
              memCacheHeight: cacheW,
              placeholder: (_, __) =>
                  Container(color: cs.surfaceContainerHigh),
              errorWidget: (_, __, ___) => Center(
                child: Icon(Icons.music_note_rounded,
                    color: cs.onSurfaceVariant, size: iconSize),
              ),
            ),
          ],
        );
      }
      return CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        memCacheWidth: cacheW,
        memCacheHeight: cacheW,
        placeholder: (_, __) => Container(color: cs.surfaceContainerHigh),
        errorWidget: (_, __, ___) => Center(
          child: Icon(Icons.music_note_rounded,
              color: cs.onSurfaceVariant, size: iconSize),
        ),
      );
    }

    final container = Container(
      width: fill ? double.infinity : size,
      height: fill ? double.infinity : size,
      decoration: BoxDecoration(
        borderRadius: br,
        color: cs.surfaceContainerHigh,
      ),
      clipBehavior: Clip.antiAlias,
      child: buildImage(),
    );

    final square = AspectRatio(aspectRatio: 1, child: container);
    return fill ? square : SizedBox(width: size, height: size, child: square);
  }
}

/// Square card with title + subtitle below — used in horizontal carousels.
class ArtCard extends StatelessWidget {
  final String imageUrl;
  final String title;
  final String? subtitle;
  final double size;
  final String? overline; // e.g. "PLAYLIST"
  final VoidCallback onTap;

  /// Optional long-press action — used for quick actions (e.g. play / shuffle
  /// a mix without opening it).
  final VoidCallback? onLongPress;

  const ArtCard({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.overline,
    this.size = 150,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SizedBox(
      width: size,
      child: Pressable(
        pressedScale: 0.96,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  ArtImage(url: imageUrl, size: size, radius: AppRadius.sm),
                  if (overline != null) ...[
                    // A soft top scrim so the white eyebrow reads on any art.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: 56,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(AppRadius.sm)),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.45),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      top: 12,
                      child: Text(
                        overline!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                prettyTitle(title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    prettyTitle(subtitle!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      );
  }
}

/// Standard track row used in lists, queue, search results.
class TrackTile extends StatelessWidget {
  final String imageUrl;
  final String title;
  final String subtitle;
  final String? trailingText;
  final Widget? trailing;
  final bool active;
  final VoidCallback onTap;

  /// Optional long-press handler — used to open the track-actions sheet
  /// (Play next / Add to queue / Add to playlist).
  final VoidCallback? onLongPress;

  const TrackTile({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingText,
    this.trailing,
    this.active = false,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screenMargin, vertical: 8),
        child: Row(
          children: [
            ArtImage(url: imageUrl, size: 52, radius: AppRadius.thumb),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    prettyTitle(title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: active ? cs.primary : cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    prettyTitle(subtitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing!,
            if (trailing == null && trailingText != null)
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(
                  trailingText!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Centered, elegant empty state for screens with no content yet.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.stackLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: Icon(icon, size: 30, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.gutter + 4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.stackSm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.stackMd),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// `flexibleSpace` for album/playlist detail pages: a centred cover block that
/// parallaxes up and fades out as the bar collapses, then the page title fades
/// into the toolbar. A plain [FlexibleSpaceBar] only starts fading in the last
/// toolbar-height of the collapse, so the cover was hard-cropped flat against
/// the toolbar edge for most of the scroll.
class DetailHeaderSpace extends StatelessWidget {
  /// Laid out at the bar's full expanded height (top padding included).
  final Widget background;
  final String title;

  /// Width the toolbar's action buttons occupy, so the title stops short.
  final double actionsWidth;

  const DetailHeaderSpace({
    super.key,
    required this.background,
    required this.title,
    this.actionsWidth = 0,
  });

  @override
  Widget build(BuildContext context) {
    final s =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    if (s == null) return background;
    final range = s.maxExtent - s.minExtent;
    // 1 = fully expanded, 0 = collapsed to the toolbar.
    final t = range <= 0
        ? 0.0
        : ((s.currentExtent - s.minExtent) / range).clamp(0.0, 1.0);
    final top = MediaQuery.paddingOf(context).top;

    return ClipRect(
      child: Stack(
        children: [
          Positioned(
            top: -(s.maxExtent - s.currentExtent) * 0.5,
            left: 0,
            right: 0,
            height: s.maxExtent,
            child: Opacity(
              opacity:
                  const Interval(0.4, 1.0, curve: Curves.easeIn).transform(t),
              child: background,
            ),
          ),
          // Softens the edge where the shrinking bar clips the cover.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 48,
            child: IgnorePointer(
              child: Opacity(
                opacity: 1 - t,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Theme.of(context).colorScheme.surface.withValues(alpha: 0),
                        Theme.of(context).colorScheme.surface,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: top,
            left: kAppBarLeadingWidth + 8,
            right: actionsWidth + AppSpacing.screenMargin,
            height: kToolbarHeight,
            child: Opacity(
              opacity: ((0.2 - t) / 0.2).clamp(0.0, 1.0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
