import 'package:flutter/material.dart';

import '../config/m3_theme.dart';

/// Compact Porcelain navigation with a pill marking the active workspace.
class IosTranslucentTabBar extends StatelessWidget {
  const IosTranslucentTabBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.destinations,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<NavigationDestination> destinations;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: M3Theme.border)),
      ),
      child: largeText
          ? _largeTextBar()
          : NavigationBarTheme(
              data: NavigationBarThemeData(
                backgroundColor: M3Theme.surface,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                indicatorColor: const Color(0xFFDEE3FF),
                labelTextStyle: WidgetStateProperty.resolveWith(
                  (states) => TextStyle(
                    fontSize: 12,
                    fontWeight: states.contains(WidgetState.selected)
                        ? FontWeight.w800
                        : FontWeight.w500,
                    color: states.contains(WidgetState.selected)
                        ? M3Theme.primary
                        : M3Theme.muted,
                  ),
                ),
                iconTheme: WidgetStateProperty.resolveWith(
                  (states) => IconThemeData(
                    size: 21,
                    color: states.contains(WidgetState.selected)
                        ? M3Theme.primary
                        : M3Theme.muted,
                  ),
                ),
              ),
              child: NavigationBar(
                height: 66,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                selectedIndex: currentIndex,
                onDestinationSelected: onTap,
                destinations: destinations,
              ),
            ),
    );
  }

  Widget _largeTextBar() => ColoredBox(
    color: M3Theme.surface,
    child: SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final itemWidth = bounds.maxWidth / 3;
          return Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final (index, destination) in destinations.indexed)
                SizedBox(
                  width: itemWidth,
                  child: Semantics(
                    selected: index == currentIndex,
                    child: TextButton(
                      onPressed: () => onTap(index),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        foregroundColor: index == currentIndex
                            ? M3Theme.primary
                            : M3Theme.muted,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 52,
                            height: 24,
                            decoration: BoxDecoration(
                              color: index == currentIndex
                                  ? const Color(0xFFDEE3FF)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ExcludeSemantics(
                              child: IconTheme.merge(
                                data: IconThemeData(
                                  size: 20,
                                  color: index == currentIndex
                                      ? M3Theme.primary
                                      : M3Theme.muted,
                                ),
                                child: index == currentIndex
                                    ? destination.selectedIcon ??
                                          destination.icon
                                    : destination.icon,
                              ),
                            ),
                          ),
                          Text(
                            destination.label,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: index == currentIndex
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
