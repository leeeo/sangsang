import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';

/// Keeps the existing Scaffold and its scroll state alive on window resize.
class AppFrame extends StatelessWidget {
  static const breakpoint = 1024.0;
  static const contentWidth = 960.0;
  static const _navigationWidth = 176.0;

  final int? index;
  final bool secondary;
  final Widget child;

  const AppFrame({
    super.key,
    this.index,
    this.secondary = false,
    required this.child,
  });

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= breakpoint;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            FocusTraversalGroup(
              child: DecoratedBox(
                key: const ValueKey('app-side-navigation'),
                decoration: BoxDecoration(
                  border: Border(
                    right: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                child: NavigationRail(
                  backgroundColor: colors.surface,
                  extended: true,
                  scrollable: true,
                  minExtendedWidth: _navigationWidth,
                  selectedIndex: index,
                  leading: Padding(
                    padding: const EdgeInsets.all(LeeeoSpace.lg),
                    child: Text('상부상조', style: theme.textTheme.titleMedium),
                  ),
                  indicatorColor: colors.primaryContainer,
                  selectedLabelTextStyle: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.underline,
                    color: colors.onSurface,
                  ),
                  unselectedLabelTextStyle: theme.textTheme.labelLarge
                      ?.copyWith(color: colors.onSurfaceVariant),
                  onDestinationSelected: (selected) {
                    final route = AppNavigation.routes[selected];
                    if (secondary) {
                      Navigator.pushNamedAndRemoveUntil(
                        context,
                        route,
                        (_) => false,
                      );
                    } else if (selected != index) {
                      Navigator.pushReplacementNamed(context, route);
                    }
                  },
                  destinations: [
                    for (final destination in AppNavigation.destinations)
                      NavigationRailDestination(
                        icon: destination.buildIcon(false),
                        selectedIcon: destination.buildIcon(true),
                        label: Text(destination.label),
                        padding: const EdgeInsets.symmetric(
                          vertical: LeeeoSpace.sm,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Expanded(
            key: const ValueKey('app-page'),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: wide ? contentWidth : double.infinity,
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
