import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';

import '../core/app_config.dart';

/// Keeps the existing Scaffold and its scroll state alive on window resize.
class AppFrame extends StatelessWidget {
  static const breakpoint = 1024.0;
  static const contentWidth = 960.0;
  static const _navigationWidth = 176.0;
  static const pageInset = LeeeoSpace.lg + LeeeoSpace.xs;

  final int? index;
  final bool secondary;
  final String? utilityRoute;
  final double maxContentWidth;
  final Widget child;

  const AppFrame({
    super.key,
    this.index,
    this.secondary = false,
    this.utilityRoute,
    this.maxContentWidth = contentWidth,
    required this.child,
  });

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= breakpoint;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            FocusTraversalGroup(
              child: _SideNavigation(
                index: index,
                secondary: secondary,
                utilityRoute: utilityRoute,
              ),
            ),
          Expanded(
            key: const ValueKey('app-page'),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: wide ? maxContentWidth : double.infinity,
                ),
                child: FocusTraversalGroup(child: child),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SideNavigation extends StatelessWidget {
  final int? index;
  final bool secondary;
  final String? utilityRoute;

  const _SideNavigation({
    required this.index,
    required this.secondary,
    required this.utilityRoute,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget entry(LeeeoDestination destination, String route, {int? main}) {
      final selected = main != null ? main == index : route == utilityRoute;
      return Semantics(
        selected: selected,
        child: ListTile(
          key: ValueKey('side$route'),
          minTileHeight: LeeeoSpace.touch,
          contentPadding: const EdgeInsets.symmetric(horizontal: LeeeoSpace.lg),
          horizontalTitleGap: LeeeoSpace.md,
          minLeadingWidth: LeeeoSpace.xl,
          selected: selected,
          selectedTileColor: colors.primaryContainer,
          selectedColor: colors.onPrimaryContainer,
          focusColor: colors.primary.withAlpha(64),
          leading: destination.buildIcon(selected),
          title: _NavigationLabel(label: destination.label, selected: selected),
          onTap: () {
            if (main == null) {
              if (selected) return;
              if (utilityRoute == null) {
                Navigator.pushNamed(context, route);
              } else {
                Navigator.pushReplacementNamed(context, route);
              }
            } else if (secondary) {
              Navigator.pushNamedAndRemoveUntil(context, route, (_) => false);
            } else if (!selected) {
              Navigator.pushReplacementNamed(context, route);
            }
          },
        ),
      );
    }

    return SizedBox(
      key: const ValueKey('app-side-navigation'),
      width: AppFrame._navigationWidth,
      child: Material(
        color: colors.surface,
        child: SafeArea(
          right: false,
          child: SingleChildScrollView(
            // Do not attach to the page's primary scroll controller.
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(LeeeoSpace.lg),
                  child: Row(
                    children: [
                      SizedBox(
                        width: LeeeoSpace.xl,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Image.asset(
                            'assets/brand/home-mark.png',
                            width: LeeeoSpace.xl,
                            height: LeeeoSpace.xl,
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: LeeeoSpace.md),
                      Flexible(
                        child: Text('상부상조', style: theme.textTheme.titleMedium),
                      ),
                    ],
                  ),
                ),
                for (final (i, destination)
                    in AppNavigation.destinations.indexed)
                  entry(destination, AppNavigation.routes[i], main: i),
                const Divider(indent: LeeeoSpace.lg, endIndent: LeeeoSpace.lg),
                if (AppConfig.isLocal)
                  entry(
                    const LeeeoDestination(
                      icon: Icons.backup_outlined,
                      label: '기록 보관',
                    ),
                    '/backup',
                  ),
                entry(
                  const LeeeoDestination(
                    icon: Icons.settings_outlined,
                    label: '설정',
                  ),
                  '/settings',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationLabel extends StatelessWidget {
  const _NavigationLabel({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: selected ? FontWeight.w700 : null,
      decoration: selected ? TextDecoration.underline : null,
    );
    if (!label.contains(' ')) return Text(label, style: style);
    return LayoutBuilder(
      builder: (context, bounds) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final wraps = painter.width > bounds.maxWidth;
        painter.dispose();
        return Text(
          wraps ? label.replaceAll(' ', '\n') : label,
          style: style,
          semanticsLabel: label,
        );
      },
    );
  }
}

class PageBody extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const PageBody({super.key, required this.child, this.maxWidth = 960});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class AppNavigation extends StatelessWidget {
  final int index;

  const AppNavigation({super.key, required this.index});

  static const routes = [
    '/home',
    '/transactions',
    '/relationships',
    '/analytics',
  ];

  @override
  Widget build(BuildContext context) => AppFrame.isWide(context)
      ? const SizedBox.shrink()
      : LeeeoNavigationBar(
          selectedIndex: index,
          hapticsEnabled:
              context.watch<LeeeoTabHapticsController?>()?.enabled ?? false,
          onDestinationSelected: (selected) {
            if (selected != index) {
              Navigator.pushReplacementNamed(context, routes[selected]);
            }
          },
          destinations: destinations,
        );

  static const destinations = [
    LeeeoDestination(
      key: ValueKey('nav-home'),
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      label: '홈',
    ),
    LeeeoDestination(
      key: ValueKey('nav-records'),
      icon: Icons.history_outlined,
      selectedIcon: Icons.history_rounded,
      label: '기록',
    ),
    LeeeoDestination(
      key: ValueKey('nav-people'),
      icon: Icons.people_outline,
      selectedIcon: Icons.people,
      label: '사람',
    ),
    LeeeoDestination(
      key: ValueKey('nav-review'),
      icon: Icons.insights_outlined,
      selectedIcon: Icons.insights,
      label: '돌아보기',
    ),
  ];
}

class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.all(LeeeoSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: LeeeoSpace.touch,
              color: LeeeoColors.of(context).primary,
            ),
            const SizedBox(height: LeeeoSpace.lg),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: LeeeoSpace.sm),
            Text(
              message,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            if (onAction != null && actionLabel != null) ...[
              const SizedBox(height: LeeeoSpace.lg + LeeeoSpace.xs),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    ),
  );
}

class AppErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const AppErrorState({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) => AppEmptyState(
    icon: Icons.cloud_off_outlined,
    title: '기록을 불러오지 못했어요',
    message: message,
    actionLabel: '다시 불러오기',
    onAction: onRetry,
  );
}
