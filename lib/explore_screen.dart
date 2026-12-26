import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'discover_screen.dart';
import 'flox_typography.dart';
import 'search_screen.dart';
import 'tv_focus.dart';

/// Unified Explore container combining Search (default tab 0) and Discover
/// (tab 1) inside an IndexedStack so state is preserved across tab switches.
class FloxExploreScreen extends StatefulWidget {
  final int initialTab;
  final String? initialDiscoverGenreId;
  final VoidCallback? onBackToHome;

  const FloxExploreScreen({
    super.key,
    this.initialTab = 0,
    this.initialDiscoverGenreId,
    this.onBackToHome,
  });

  @override
  State<FloxExploreScreen> createState() => _FloxExploreScreenState();
}

class _FloxExploreScreenState extends State<FloxExploreScreen> {
  late int _activeTab;
  final FocusNode _searchTabNode = FocusNode(debugLabel: 'explore_tab_search');
  final FocusNode _discoverTabNode =
      FocusNode(debugLabel: 'explore_tab_discover');
  final FocusScopeNode _contentScopeNode =
      FocusScopeNode(debugLabel: 'explore_content_scope');

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _activeTab == 1 ? _discoverTabNode : _searchTabNode;
      safeRequestFocus(target, isMounted: () => mounted);
    });
  }

  @override
  void didUpdateWidget(covariant FloxExploreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDiscoverGenreId != null &&
        widget.initialDiscoverGenreId != oldWidget.initialDiscoverGenreId) {
      setState(() => _activeTab = 1);
    }
  }

  @override
  void dispose() {
    _searchTabNode.dispose();
    _discoverTabNode.dispose();
    _contentScopeNode.dispose();
    super.dispose();
  }

  void _selectTab(int idx) {
    if (_activeTab == idx) return;
    setState(() => _activeTab = idx);
  }

  void _enterActiveTabContent() {
    if (safeRequestFocus(_contentScopeNode, isMounted: () => mounted)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          final ctx = _contentScopeNode.context;
          if (ctx != null && ctx.mounted) {
            _contentScopeNode.focusInDirection(TraversalDirection.down);
          }
        } catch (_) {}
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.viewPaddingOf(context).top;
    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(136, topPad + 10, 28, 10),
              decoration: BoxDecoration(
                color: const Color(0xFF0C1220),
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(0),
                    child: _ExploreTabPill(
                      focusNode: _searchTabNode,
                      icon: Icons.search_rounded,
                      label: 'Search',
                      selected: _activeTab == 0,
                      onTap: () => _selectTab(0),
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                          _selectTab(1);
                          safeRequestFocus(
                            _discoverTabNode,
                            isMounted: () => mounted,
                          );
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          _enterActiveTabContent();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: _ExploreTabPill(
                      focusNode: _discoverTabNode,
                      icon: Icons.explore_outlined,
                      label: 'Discover',
                      selected: _activeTab == 1,
                      onTap: () => _selectTab(1),
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                          _selectTab(0);
                          safeRequestFocus(
                            _searchTabNode,
                            isMounted: () => mounted,
                          );
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          _enterActiveTabContent();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(2),
                child: FocusScope(
                  node: _contentScopeNode,
                  child: IndexedStack(
                    index: _activeTab,
                    children: [
                      const FloxSearchScreen(),
                      FloxDiscoverScreen(
                        key: ValueKey(
                          'discover_${widget.initialDiscoverGenreId ?? 'default'}',
                        ),
                        initialGenreId: widget.initialDiscoverGenreId,
                        onBackToHome: widget.onBackToHome,
                      ),
                    ],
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

class _ExploreTabPill extends StatelessWidget {
  final FocusNode focusNode;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;

  const _ExploreTabPill({
    required this.focusNode,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.onKeyEvent,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      scaleOnFocus: 1.03,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      onKeyEvent: onKeyEvent,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: focused
              ? kFloxTvFocusFill
              : selected
                  ? const Color(0xFF0E2A38)
                  : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused
                ? kFloxTvAccent
                : selected
                    ? kFloxTvAccent.withValues(alpha: 0.45)
                    : Colors.white.withValues(alpha: 0.12),
            width: focused ? 2.5 : 1.0,
          ),
          boxShadow: focused ? const [kFloxTvFocusGlow] : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: focused
                  ? kFloxTvInvertedText
                  : selected
                      ? kFloxTvAccent
                      : Colors.white70,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: focused
                    ? kFloxTvInvertedText
                    : selected
                        ? Colors.white
                        : Colors.white70,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
