import 'package:flutter/material.dart';
import '../services/app_strings.dart';

/// Display mode for [CollapsibleNavStrip].
enum NavStripMode { hidden, compact, expanded }

/// Collapsible, vertically resizable question navigation strip matching the
/// HTML Q-Bank's `.nav-grid` + `.nav-resizer` experience.
///
/// Supports 3 modes controlled via the bottom drag handle or quick toggle buttons:
/// - [NavStripMode.hidden]: slim ~24px collapsed pill (`Questions 12 / 106 ▾`)
/// - [NavStripMode.compact]: single horizontal scrollable row (~44px tall)
/// - [NavStripMode.expanded]: resizable grid (86px–210px) showing 24–40+ questions at once
class CollapsibleNavStrip extends StatefulWidget {
  final int itemCount;
  final int currentIndex;
  final String Function(int idx) statusForIndex;
  final bool Function(int idx) isStarredForIndex;
  final bool Function(int idx) isFlaggedForIndex;
  final ValueChanged<int> onSelect;
  final NavStripMode initialMode;

  const CollapsibleNavStrip({
    super.key,
    required this.itemCount,
    required this.currentIndex,
    required this.statusForIndex,
    required this.isStarredForIndex,
    required this.isFlaggedForIndex,
    required this.onSelect,
    this.initialMode = NavStripMode.compact,
  });

  @override
  State<CollapsibleNavStrip> createState() => _CollapsibleNavStripState();
}

class _CollapsibleNavStripState extends State<CollapsibleNavStrip> {
  static const double _compactHeight = 50.0;
  static const double _minExpandedHeight = 86.0;
  static const double _maxExpandedHeight = 210.0;
  static const double _defaultExpandedHeight = 136.0;
  static const double _compactItemExtent = 48.0;

  late NavStripMode _mode;
  double _expandedHeight = _defaultExpandedHeight;
  double _dragAccumHeight = _compactHeight;

  final ScrollController _compactScrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollCompactToCurrent(animate: false));
  }

  @override
  void didUpdateWidget(covariant CollapsibleNavStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex ||
        oldWidget.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollCompactToCurrent(animate: true));
    }
  }

  @override
  void dispose() {
    _compactScrollCtrl.dispose();
    super.dispose();
  }

  void _scrollCompactToCurrent({required bool animate}) {
    if (!mounted || _mode != NavStripMode.compact || !_compactScrollCtrl.hasClients) return;
    if (widget.itemCount <= 0) return;
    final maxScroll = _compactScrollCtrl.position.maxScrollExtent;
    final viewport = _compactScrollCtrl.position.viewportDimension;
    final target = (widget.currentIndex * _compactItemExtent - viewport / 2 + _compactItemExtent / 2)
        .clamp(0.0, maxScroll);
    if (animate) {
      _compactScrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _compactScrollCtrl.jumpTo(target);
    }
  }

  void _setMode(NavStripMode next) {
    setState(() {
      _mode = next;
      if (next == NavStripMode.expanded) {
        _expandedHeight = _expandedHeight.clamp(_minExpandedHeight, _maxExpandedHeight);
      }
    });
    if (next == NavStripMode.compact) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollCompactToCurrent(animate: false));
    }
  }

  void _cycleExpandFromHidden() => _setMode(NavStripMode.compact);

  void _onDragStart(DragStartDetails details) {
    switch (_mode) {
      case NavStripMode.hidden:
        _dragAccumHeight = 0.0;
        break;
      case NavStripMode.compact:
        _dragAccumHeight = _compactHeight;
        break;
      case NavStripMode.expanded:
        _dragAccumHeight = _expandedHeight;
        break;
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragAccumHeight = (_dragAccumHeight + details.delta.dy).clamp(0.0, _maxExpandedHeight);
      if (_dragAccumHeight < 22.0) {
        _mode = NavStripMode.hidden;
      } else if (_dragAccumHeight < 70.0) {
        _mode = NavStripMode.compact;
      } else {
        _mode = NavStripMode.expanded;
        _expandedHeight = _dragAccumHeight.clamp(_minExpandedHeight, _maxExpandedHeight);
      }
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final vy = details.primaryVelocity ?? 0.0;
    if (vy < -450) {
      if (_mode == NavStripMode.expanded) {
        _setMode(NavStripMode.compact);
      } else {
        _setMode(NavStripMode.hidden);
      }
      return;
    }
    if (vy > 450) {
      if (_mode == NavStripMode.hidden) {
        _setMode(NavStripMode.compact);
      } else if (_mode == NavStripMode.compact) {
        _setMode(NavStripMode.expanded);
      }
      return;
    }
    if (_mode == NavStripMode.compact) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollCompactToCurrent(animate: false));
    }
  }

  Widget _buildQuestionPill(BuildContext context, int idx) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCurrent = idx == widget.currentIndex;
    final status = widget.statusForIndex(idx);
    final isStarred = widget.isStarredForIndex(idx);
    final isFlagged = widget.isFlaggedForIndex(idx);

    Color fillColor;
    Color borderColor;
    Color textColor;

    if (status == 'correct') {
      fillColor = isDark
          ? const Color(0xFF16A34A).withValues(alpha: 0.24)
          : const Color(0xFFDCFCE7);
      borderColor = const Color(0xFF16A34A);
      textColor = isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D);
    } else if (status == 'wrong') {
      fillColor = isDark
          ? const Color(0xFFDC2626).withValues(alpha: 0.24)
          : const Color(0xFFFEE2E2);
      borderColor = const Color(0xFFDC2626);
      textColor = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);
    } else if (status == 'aid') {
      fillColor = isDark
          ? const Color(0xFFD97706).withValues(alpha: 0.24)
          : const Color(0xFFFEF3C7);
      borderColor = const Color(0xFFD97706);
      textColor = isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
    } else {
      fillColor = isDark
          ? cs.surfaceContainerHighest.withValues(alpha: 0.55)
          : cs.surfaceContainerHighest.withValues(alpha: 0.7);
      borderColor = cs.outlineVariant;
      textColor = cs.onSurface;
    }

    final showRedFlag = isFlagged;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => widget.onSelect(idx),
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isCurrent ? cs.primary : borderColor,
                  width: isCurrent ? 2.2 : 1.0,
                ),
                boxShadow: isCurrent
                    ? [
                        BoxShadow(
                          color: cs.primary.withValues(alpha: 0.28),
                          blurRadius: 4,
                          spreadRadius: 0.4,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                '${idx + 1}',
                maxLines: 1,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isCurrent ? FontWeight.w900 : FontWeight.w700,
                  color: isCurrent && status == 'unanswered' && !isFlagged
                      ? cs.primary
                      : textColor,
                ),
              ),
            ),
            if (isStarred)
              const Positioned(
                top: -4,
                right: -3,
                child: IgnorePointer(
                  child: Text(
                    '★',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.0,
                      color: Color(0xFFF59E0B),
                      shadows: [
                        Shadow(color: Colors.black54, blurRadius: 2),
                      ],
                    ),
                  ),
                ),
              ),
            if (showRedFlag)
              const Positioned(
                top: -4,
                left: -3,
                child: IgnorePointer(
                  child: Icon(
                    Icons.flag_rounded,
                    size: 13,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHiddenBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final displayNum = widget.itemCount <= 0
        ? 0
        : (widget.currentIndex + 1).clamp(1, widget.itemCount);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _cycleExpandFromHidden,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(
            bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.8)),
          ),
          child: Text(
            '${S.t('Questions', 'الأسئلة')} $displayNum / ${widget.itemCount} ▾',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: cs.onSurfaceVariant,
              height: 1.15,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResizerHandle(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final displayNum = widget.itemCount <= 0
        ? 0
        : (widget.currentIndex + 1).clamp(1, widget.itemCount);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(
            bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.65)),
          ),
        ),
        child: Row(
          children: [
            Text(
              '$displayNum / ${widget.itemCount}',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            // Center vertical drag grip pill (matches HTML `.nav-resizer-grip`)
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: cs.onSurfaceVariant.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const Spacer(),
            // Quick mode toggle buttons
            InkWell(
              onTap: () => _setMode(
                _mode == NavStripMode.expanded
                    ? NavStripMode.compact
                    : NavStripMode.expanded,
              ),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                child: Icon(
                  _mode == NavStripMode.expanded
                      ? Icons.unfold_less_rounded
                      : Icons.grid_view_rounded,
                  size: 15,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 2),
            InkWell(
              onTap: () => _setMode(NavStripMode.hidden),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                child: Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == NavStripMode.hidden) {
      return _buildHiddenBar(context);
    }

    final cs = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_mode == NavStripMode.compact)
          Container(
            height: _compactHeight,
            color: cs.surface,
            child: widget.itemCount <= 0
                ? Center(
                    child: Text(
                      S.t('No questions', 'لا توجد أسئلة'),
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    controller: _compactScrollCtrl,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    itemCount: widget.itemCount,
                    itemExtent: _compactItemExtent,
                    itemBuilder: (ctx, idx) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: _buildQuestionPill(ctx, idx),
                    ),
                  ),
          )
        else
          Container(
            height: _expandedHeight,
            color: cs.surface,
            child: widget.itemCount <= 0
                ? Center(
                    child: Text(
                      S.t('No questions', 'لا توجد أسئلة'),
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 42,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      childAspectRatio: 1.18,
                    ),
                    itemCount: widget.itemCount,
                    itemBuilder: (ctx, idx) => _buildQuestionPill(ctx, idx),
                  ),
          ),
        _buildResizerHandle(context),
      ],
    );
  }
}
