import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../state/app_controller.dart';
import '../widgets/glass.dart';
import 'chart_screen.dart';
import 'copy_screen.dart';
import 'history_screen.dart';
import 'positions_screen.dart';
import 'profile_screen.dart';

/// Signed-in terminal: the five live workspaces in an [IndexedStack] (so scroll
/// position and chart zoom survive tab switches) and a frosted bottom
/// navigation bar. There is no top bar; account selection and settings live in
/// the Profile tab so the chart can use the full height.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = kTabChart;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppController>().setActiveTab(_tab);
    });
  }

  void _selectTab(int index) {
    if (index == _tab) {
      // Tapping the active tab scrolls to top? Keep it simple: subtle haptic.
      HapticFeedback.selectionClick();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _tab = index);
    context.read<AppController>().setActiveTab(index);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: AppColors.bg,
      resizeToAvoidBottomInset: true,
      body: AmbientBackdrop(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: const [
                    ChartScreen(),
                    PositionsScreen(),
                    HistoryScreen(),
                    CopyScreen(),
                    ProfileScreen(),
                  ],
                ),
              ),
              _BottomNav(
                current: _tab,
                onSelected: _selectTab,
                positionsCount: app.positions.length + app.pending.length,
                copyEnabled: app.copyStatus?.enabled ?? false,
                bottomInset: bottomInset,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavDestination {
  const _NavDestination({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.accent,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final Color accent;
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.current,
    required this.onSelected,
    required this.positionsCount,
    required this.copyEnabled,
    required this.bottomInset,
  });

  final int current;
  final ValueChanged<int> onSelected;
  final int positionsCount;
  final bool copyEnabled;
  final double bottomInset;

  static const _destinations = <_NavDestination>[
    _NavDestination(
      label: 'Chart',
      icon: Icons.candlestick_chart_outlined,
      activeIcon: Icons.candlestick_chart_rounded,
      accent: AppColors.brand,
    ),
    _NavDestination(
      label: 'Positions',
      icon: Icons.layers_outlined,
      activeIcon: Icons.layers_rounded,
      accent: AppColors.teal,
    ),
    _NavDestination(
      label: 'History',
      icon: Icons.history_rounded,
      activeIcon: Icons.history_rounded,
      accent: AppColors.warn,
    ),
    _NavDestination(
      label: 'Copy',
      icon: Icons.content_copy_outlined,
      activeIcon: Icons.content_copy_rounded,
      accent: AppColors.brandSoft,
    ),
    _NavDestination(
      label: 'Profile',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      accent: AppColors.orange,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xF20B111E), Color(0xFF070B13)],
        ),
        border: Border(top: BorderSide(color: AppColors.lineStrong)),
        boxShadow: [
          BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, -8)),
        ],
      ),
      padding: EdgeInsets.fromLTRB(10, 6, 10, bottomInset > 0 ? bottomInset : 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < _destinations.length; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: i == _destinations.length - 1 ? 0 : 6),
                child: _NavItem(
                  destination: _destinations[i],
                  selected: current == i,
                  onTap: () => onSelected(i),
                  badge: i == kTabPositions && positionsCount > 0 ? '$positionsCount' : null,
                  dot: i == kTabCopy && copyEnabled,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    this.badge,
    this.dot = false,
  });

  final _NavDestination destination;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final accent = destination.accent;
    return Semantics(
      label: destination.label,
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [accent.withValues(alpha: 0.22), accent.withValues(alpha: 0.07)],
                    )
                  : null,
              border: Border.all(
                color: selected ? accent.withValues(alpha: 0.55) : Colors.transparent,
                width: selected ? 1.3 : 1,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.16),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      selected ? destination.activeIcon : destination.icon,
                      size: 21,
                      color: selected ? accent : AppColors.inkMute,
                    ),
                    if (badge != null)
                      Positioned(
                        right: -14,
                        top: -6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                          constraints: const BoxConstraints(minWidth: 16),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.surface2,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.lineStrong),
                          ),
                          child: Text(
                            badge!,
                            style: AppText.mono.copyWith(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                              height: 1.15,
                            ),
                          ),
                        ),
                      ),
                    if (dot)
                      Positioned(
                        right: -5,
                        top: -2,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: AppColors.up,
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFF0B111E), width: 1.5),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: 0.1,
                    color: selected ? AppColors.inkStrong : AppColors.inkMute,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
