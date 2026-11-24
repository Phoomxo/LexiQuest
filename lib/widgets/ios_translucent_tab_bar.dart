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
      child: NavigationBarTheme(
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
          height: largeText ? 84 : 66,
          labelBehavior: largeText
              ? NavigationDestinationLabelBehavior.onlyShowSelected
              : NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: currentIndex,
          onDestinationSelected: onTap,
          destinations: destinations,
        ),
      ),
    );
  }
}
