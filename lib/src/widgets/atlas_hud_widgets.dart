import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../controller/atlas_controller.dart';
import '../geo/scripture_ref.dart';
import '../l10n/atlas_strings.dart';
import '../models/atlas_models.dart';
import '../theme/atlas_theme.dart';
import 'atlas_ui_config.dart';

/// Dynamic metric + imperial scale bar calibrated to the current latitude & zoom.
class AtlasScaleBar extends StatelessWidget {
  const AtlasScaleBar({
    super.key,
    required this.controller,
    required this.theme,
  });

  final AtlasController controller;
  final AtlasThemeData theme;

  static const _niceKm = [
    1.0,
    2.0,
    5.0,
    10.0,
    20.0,
    25.0,
    50.0,
    100.0,
    200.0,
    250.0,
    500.0,
    1000.0,
  ];

  @override
  Widget build(BuildContext context) {
    final mPerPx = controller.metersPerScreenPixel();
    if (mPerPx == null || mPerPx <= 0) return const SizedBox.shrink();

    const targetPx = 96.0;
    final rawKm = (mPerPx * targetPx) / 1000.0;
    double chosenKm = _niceKm.first;
    for (final k in _niceKm) {
      if (k <= rawKm * 1.35) chosenKm = k;
    }
    final barWidth = ((chosenKm * 1000.0) / mPerPx).clamp(44.0, 140.0);
    final miles = chosenKm * 0.621371;
    final kmLabel = chosenKm >= 10
        ? '${chosenKm.round()} km'
        : '${chosenKm.toStringAsFixed(0)} km';
    final miLabel =
        miles >= 10 ? '${miles.round()} mi' : '${miles.toStringAsFixed(1)} mi';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: _hudDecoration(theme),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$kmLabel · $miLabel',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: theme.hudForegroundColor,
            ),
          ),
          const SizedBox(height: 3),
          Container(
            width: barWidth,
            height: 4,
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: theme.hudForegroundColor, width: 1.5),
                right: BorderSide(color: theme.hudForegroundColor, width: 1.5),
                bottom: BorderSide(color: theme.hudForegroundColor, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Floating zoom `+/-` and North reset buttons.
class AtlasZoomControls extends StatelessWidget {
  const AtlasZoomControls({
    super.key,
    required this.controller,
    required this.theme,
    required this.showNorthReset,
  });

  final AtlasController controller;
  final AtlasThemeData theme;
  final bool showNorthReset;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final isRotated = controller.isRotated;
    return Container(
      decoration: _hudDecoration(theme),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showNorthReset) ...[
            IconButton(
              tooltip: s.resetNorth,
              visualDensity: VisualDensity.compact,
              onPressed: isRotated ? controller.resetNorth : null,
              icon: Transform.rotate(
                angle: controller.rotation,
                child: Icon(
                  Icons.explore_outlined,
                  size: 20,
                  color: isRotated
                      ? theme.accentColor
                      : theme.hudForegroundColor.withValues(alpha: 0.45),
                ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: theme.hudBorderColor),
          ],
          IconButton(
            tooltip: s.zoomIn,
            visualDensity: VisualDensity.compact,
            onPressed: controller.zoomIn,
            icon: Icon(Icons.add, size: 20, color: theme.hudForegroundColor),
          ),
          Divider(height: 1, thickness: 1, color: theme.hudBorderColor),
          IconButton(
            tooltip: s.zoomOut,
            visualDensity: VisualDensity.compact,
            onPressed: controller.zoomOut,
            icon: Icon(Icons.remove, size: 20, color: theme.hudForegroundColor),
          ),
        ],
      ),
    );
  }
}

/// Floating search bar with accent-insensitive localized autocomplete.
class AtlasSearchOverlay extends StatefulWidget {
  const AtlasSearchOverlay({
    super.key,
    required this.controller,
    required this.theme,
  });

  final AtlasController controller;
  final AtlasThemeData theme;

  @override
  State<AtlasSearchOverlay> createState() => _AtlasSearchOverlayState();
}

class _AtlasSearchOverlayState extends State<AtlasSearchOverlay> {
  final _textController = TextEditingController();
  final _focusNode = FocusNode();
  bool _showSuggestions = false;

  @override
  void dispose() {
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.controller.strings;
    final rawText = _textController.text.trim();
    final parsedRef = widget.controller.parseReference(rawText);
    final refMatches = parsedRef != null
        ? widget.controller.placesForRef(parsedRef)
        : const <AtlasPlace>[];
    final activeRef = widget.controller.activeReference;
    final activePerson = widget.controller.activePersonFilter;

    final query = normalizeForSearch(rawText);
    final matches = query.isEmpty || parsedRef != null
        ? const <AtlasPlace>[]
        : widget.controller.allPlaces
            .where((p) {
              final locName =
                  normalizeForSearch(widget.controller.placeName(p));
              final orig = normalizeForSearch(p.name);
              final mod = normalizeForSearch(p.modernName ?? '');
              return locName.contains(query) ||
                  orig.contains(query) ||
                  mod.contains(query) ||
                  p.altNames.any((a) => normalizeForSearch(a).contains(query));
            })
            .take(7)
            .toList(growable: false);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 310),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: _hudDecoration(widget.theme),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(
                  Icons.search,
                  size: 18,
                  color: widget.theme.hudForegroundColor.withValues(alpha: 0.7),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _textController,
                    focusNode: _focusNode,
                    style: TextStyle(
                      fontSize: 13,
                      color: widget.theme.hudForegroundColor,
                    ),
                    decoration: InputDecoration(
                      hintText: s.searchHint,
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: widget.theme.hudForegroundColor
                            .withValues(alpha: 0.5),
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onChanged: (value) {
                      widget.controller.setSearchQuery(value);
                      setState(
                          () => _showSuggestions = value.trim().isNotEmpty);
                    },
                  ),
                ),
                if (query.isNotEmpty)
                  IconButton(
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _textController.clear();
                      widget.controller.setSearchQuery('');
                      setState(() => _showSuggestions = false);
                    },
                    icon: Icon(
                      Icons.close,
                      color: widget.theme.hudForegroundColor,
                    ),
                  ),
              ],
            ),
          ),
          if (activeRef != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: _hudDecoration(widget.theme),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.menu_book,
                      size: 14,
                      color: widget.theme.accentColor,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${widget.controller.formatReference(activeRef)} (${widget.controller.activeReferencePlaceIds.length})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: widget.theme.hudForegroundColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: widget.controller.clearReferenceFilter,
                      child: Icon(
                        Icons.close,
                        size: 15,
                        color: widget.theme.hudForegroundColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (activePerson != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: _hudDecoration(widget.theme),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.person,
                      size: 14,
                      color: widget.theme.accentColor,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${widget.controller.personName(activePerson)} (${widget.controller.activePersonPlaceIds.length})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: widget.theme.hudForegroundColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: widget.controller.clearPersonFilter,
                      child: Icon(
                        Icons.close,
                        size: 15,
                        color: widget.theme.hudForegroundColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_showSuggestions &&
              parsedRef != null &&
              refMatches.isNotEmpty) ...[
            const SizedBox(height: 4),
            Container(
              decoration: _hudDecoration(widget.theme),
              child: ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: Icon(
                  Icons.menu_book,
                  size: 18,
                  color: widget.theme.accentColor,
                ),
                title: Text(
                  widget.controller.formatReference(parsedRef),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: widget.theme.hudForegroundColor,
                  ),
                ),
                subtitle: Text(
                  '${refMatches.length} ${s.places.toLowerCase()}',
                  style: TextStyle(
                    fontSize: 11,
                    color:
                        widget.theme.hudForegroundColor.withValues(alpha: 0.7),
                  ),
                ),
                onTap: () {
                  _focusNode.unfocus();
                  setState(() => _showSuggestions = false);
                  widget.controller.focusOnRef(parsedRef);
                },
              ),
            ),
          ],
          if (_showSuggestions && matches.isNotEmpty) ...[
            const SizedBox(height: 4),
            Container(
              decoration: _hudDecoration(widget.theme),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: matches.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  color: widget.theme.hudBorderColor.withValues(alpha: 0.6),
                ),
                itemBuilder: (context, i) {
                  final p = matches[i];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: AtlasPlaceTypeIcon(
                      place: p,
                      theme: widget.theme,
                      size: 16,
                    ),
                    title: Text(
                      widget.controller.placeName(p),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: widget.theme.hudForegroundColor,
                      ),
                    ),
                    subtitle: Text(
                      [
                        s.placeSubtypeLabel(p),
                        if (p.modernName != null) p.modernName!,
                        '${p.verseCount} ${s.refsSuffix}',
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 11,
                        color: widget.theme.hudForegroundColor
                            .withValues(alpha: 0.65),
                      ),
                    ),
                    onTap: () {
                      _focusNode.unfocus();
                      setState(() => _showSuggestions = false);
                      widget.controller.selectPlace(p, fly: true);
                    },
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Rich historical timeline bar inspired by History Globe:
/// - Prominent year readout + Era title + nearest dated historical event/battle
/// - Segmented colored era bands with golden event & crimson battle density ticks
/// - Century ruler underneath + interactive tap/drag scrubbing
/// - Controls: Show All, Previous Era, Play/Pause animation, Next Era, Era Menu, Collapse
class AtlasTimelineBar extends StatefulWidget {
  const AtlasTimelineBar({
    super.key,
    required this.controller,
    required this.theme,
    this.onEraSelected,
  });

  final AtlasController controller;
  final AtlasThemeData theme;
  final ValueChanged<AtlasEra?>? onEraSelected;

  @override
  State<AtlasTimelineBar> createState() => _AtlasTimelineBarState();
}

class _AtlasTimelineBarState extends State<AtlasTimelineBar> {
  bool _collapsed = false;
  bool _playing = false;
  Timer? _playTimer;

  static const _eraBandColors = <Color>[
    Color(0xFFD6C4A4), // Patriarchs
    Color(0xFFCDB490), // Egypt
    Color(0xFFC9A67E), // Exodus
    Color(0xFFBF9E78), // Conquest
    Color(0xFFB39B84), // Judges
    Color(0xFF9EAAB8), // United Monarchy
    Color(0xFF9AB0A6), // Divided Kingdom
    Color(0xFFA7B398), // Fall of Israel
    Color(0xFFC2B28A), // Exile
    Color(0xFFBDA98A), // Persia / Return
    Color(0xFF9FB5B8), // Hellenistic
    Color(0xFFADB2C4), // Maccabees
    Color(0xFFC29B92), // Roman / Gospels
    Color(0xFFB69DA6), // Apostles
  ];

  @override
  void dispose() {
    _playTimer?.cancel();
    super.dispose();
  }

  void _togglePlay() {
    if (_playing) {
      _stopPlay();
      return;
    }
    setState(() => _playing = true);
    if (widget.controller.activeEra == null &&
        widget.controller.eras.isNotEmpty) {
      widget.controller.setActiveEra(widget.controller.eras.first);
      widget.onEraSelected?.call(widget.controller.activeEra);
    }
    _playTimer?.cancel();
    _playTimer = Timer.periodic(const Duration(milliseconds: 2200), (_) {
      if (!mounted) {
        _stopPlay();
        return;
      }
      final eras = widget.controller.eras;
      final cur = widget.controller.activeEra;
      if (eras.isEmpty || cur == null || cur.id == eras.last.id) {
        _stopPlay();
        return;
      }
      widget.controller.stepEra(1);
      widget.onEraSelected?.call(widget.controller.activeEra);
    });
  }

  void _stopPlay() {
    _playTimer?.cancel();
    _playTimer = null;
    if (_playing && mounted) {
      setState(() => _playing = false);
    }
  }

  void _scrubAt(double localX, double width) {
    if (width <= 0) return;
    _stopPlay();
    final t = (localX / width).clamp(0.0, 1.0);
    widget.controller.setTimelinePosition(t);
    widget.onEraSelected?.call(widget.controller.activeEra);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = widget.theme;
    final eras = controller.eras;
    if (eras.isEmpty) return const SizedBox.shrink();

    final s = controller.strings;
    final activeEra = controller.activeEra;
    final activeYear = controller.activeYear;
    final pos = controller.timelinePosition;
    final isShowAll = activeEra == null;

    final nearestEv = activeYear != null
        ? controller.nearestTimelineEvent(activeYear, maxDiff: 35)
        : null;

    return LayoutBuilder(builder: (context, constraints) {
      return Container(
        // constraints: const BoxConstraints(maxWidth: 820),
        constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: _hudDecoration(theme),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                // Prominent Year + Era + Nearest Event readout
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        isShowAll
                            ? s.allEras
                            : s.formatYear(activeYear ?? activeEra.yearStart),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: theme.hudForegroundColor,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isShowAll
                                  ? s.formatYearRange(
                                      eras.first.yearStart,
                                      eras.last.yearEnd,
                                    )
                                  : '${controller.eraName(activeEra)} · ${s.formatYearRange(activeEra.yearStart, activeEra.yearEnd)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.8,
                                fontWeight: FontWeight.w700,
                                color: theme.hudForegroundColor
                                    .withValues(alpha: 0.85),
                              ),
                            ),
                            if (nearestEv != null && !isShowAll)
                              Text(
                                '${s.formatYear(nearestEv.year)} — ${controller.timelineEventTitle(nearestEv)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.8,
                                  color:
                                      theme.accentColor.withValues(alpha: 0.9),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Show all toggle
                _ToggleChip(
                  label: s.showEverything,
                  icon: Icons.public,
                  selected: isShowAll,
                  theme: theme,
                  onTap: () {
                    _stopPlay();
                    controller.showAllEras();
                    widget.onEraSelected?.call(null);
                  },
                ),
                const SizedBox(width: 4),
                // Previous / Play-Pause / Next era controls
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () {
                    _stopPlay();
                    controller.stepEra(-1);
                    widget.onEraSelected?.call(controller.activeEra);
                  },
                  icon: Icon(
                    Icons.chevron_left,
                    color: theme.hudForegroundColor,
                  ),
                ),
                Material(
                  color: theme.accentColor,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _togglePlay,
                    child: Tooltip(
                      message: _playing ? s.pauseTimeline : s.playTimeline,
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Icon(
                          _playing ? Icons.pause : Icons.play_arrow,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () {
                    _stopPlay();
                    controller.stepEra(1);
                    widget.onEraSelected?.call(controller.activeEra);
                  },
                  icon: Icon(
                    Icons.chevron_right,
                    color: theme.hudForegroundColor,
                  ),
                ),
                // Quick era menu selector
                PopupMenuButton<String>(
                  tooltip: s.allEras,
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.list_alt,
                    size: 18,
                    color: theme.hudForegroundColor,
                  ),
                  onSelected: (id) {
                    _stopPlay();
                    if (id == '__all__') {
                      controller.showAllEras();
                      widget.onEraSelected?.call(null);
                    } else {
                      final era = eras.where((e) => e.id == id).firstOrNull;
                      controller.setActiveEra(era);
                      widget.onEraSelected?.call(era);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                        value: '__all__', child: Text(s.showEverything)),
                    const PopupMenuDivider(),
                    ...eras.map(
                      (era) => PopupMenuItem(
                        value: era.id,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              controller.eraName(era),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              s.formatYearRange(era.yearStart, era.yearEnd),
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(context).colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: () => setState(() => _collapsed = !_collapsed),
                  icon: Icon(
                    _collapsed
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: theme.hudForegroundColor.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
            if (!_collapsed) ...[
              const SizedBox(height: 6),
              LayoutBuilder(
                builder: (context, constraints) {
                  final trackWidth = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _scrubAt(d.localPosition.dx, trackWidth),
                    onHorizontalDragUpdate: (d) =>
                        _scrubAt(d.localPosition.dx, trackWidth),
                    child: SizedBox(
                      height: 44,
                      width: trackWidth,
                      child: CustomPaint(
                        painter: _AtlasTimelineTrackPainter(
                          eras: eras,
                          events: controller.timelineEvents,
                          bandColors: _eraBandColors,
                          activeEraId: activeEra?.id,
                          position: pos,
                          theme: theme,
                          strings: s,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      );
    });
  }
}

class _AtlasTimelineTrackPainter extends CustomPainter {
  const _AtlasTimelineTrackPainter({
    required this.eras,
    required this.events,
    required this.bandColors,
    required this.activeEraId,
    required this.position,
    required this.theme,
    required this.strings,
  });

  final List<AtlasEra> eras;
  final List<AtlasTimelineEvent> events;
  final List<Color> bandColors;
  final String? activeEraId;
  final double? position;
  final AtlasThemeData theme;
  final AtlasStrings strings;

  /// Maps a historical year onto the 14-segment normalized [0..1] timeline track.
  double? _yearToTrackX(int year, double width) {
    final n = eras.length;
    if (n == 0) return null;
    for (var i = 0; i < n; i++) {
      final e = eras[i];
      if (year >= e.yearStart && year <= e.yearEnd) {
        final span = math.max(1, e.yearEnd - e.yearStart);
        final local = ((year - e.yearStart) / span).clamp(0.0, 1.0);
        return ((i + local) / n) * width;
      }
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    const padX = 8.0;
    final usableW = math.max(1.0, w - padX * 2);
    const tickTop = 1.0;
    const tickBottom = 11.0;
    const barTop = 14.0;
    const barH = 12.0;

    // 1. Golden vertical event density ticks & crimson battle ticks
    final eventPaint = Paint()
      ..color = const Color(0xFFB58A28).withValues(alpha: 0.72)
      ..strokeWidth = 1.3;
    final battlePaint = Paint()
      ..color = const Color(0xFF9C3222).withValues(alpha: 0.85)
      ..strokeWidth = 1.6;
    for (final ev in events) {
      final rx = _yearToTrackX(ev.year, usableW);
      if (rx == null) continue;
      final x = padX + rx;
      canvas.drawLine(
        Offset(x, ev.isBattle ? tickTop : tickTop + 2),
        Offset(x, tickBottom),
        ev.isBattle ? battlePaint : eventPaint,
      );
    }

    // 2. Segmented colored era bands
    final n = eras.length;
    final segW = usableW / n;
    final trackRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(padX, barTop, usableW, barH),
      const Radius.circular(6),
    );
    canvas.save();
    canvas.clipRRect(trackRRect);
    for (var i = 0; i < n; i++) {
      final isSel = eras[i].id == activeEraId;
      final baseCol = bandColors[i % bandColors.length];
      final rect = Rect.fromLTWH(padX + i * segW, barTop, segW + 0.5, barH);
      canvas.drawRect(
        rect,
        Paint()
          ..color = isSel ? theme.accentColor.withValues(alpha: 0.55) : baseCol,
      );
      if (i > 0) {
        canvas.drawLine(
          Offset(padX + i * segW, barTop),
          Offset(padX + i * segW, barTop + barH),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.45)
            ..strokeWidth = 0.8,
        );
      }
    }
    canvas.restore();
    canvas.drawRRect(
      trackRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = theme.hudBorderColor,
    );

    // 3. Century / milestone ruler labels below the bar
    const milestones = [-2000, -1400, -1000, -586, -330, 1, 100];
    final labelStyle = TextStyle(
      fontSize: 9.8,
      fontWeight: FontWeight.w500,
      color: theme.hudForegroundColor.withValues(alpha: 0.65),
    );
    double lastRight = -100;
    for (final yr in milestones) {
      final rx = _yearToTrackX(yr, usableW);
      if (rx == null) continue;
      final x = padX + rx;
      final tp = TextPainter(
        text: TextSpan(text: strings.formatYear(yr), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final left = (x - tp.width / 2).clamp(0.0, w - tp.width);
      if (left < lastRight + 8) continue;
      lastRight = left + tp.width;
      tp.paint(canvas, Offset(left, barTop + barH + 4));
    }

    // 4. Active position circular handle
    if (position != null) {
      final cx = padX + position!.clamp(0.0, 1.0) * usableW;
      const cy = barTop + barH / 2;
      canvas.drawCircle(
        Offset(cx, cy),
        8.0,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        Offset(cx, cy),
        6.0,
        Paint()..color = theme.accentColor,
      );
      canvas.drawCircle(
        Offset(cx, cy),
        8.0,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = theme.accentColor.withValues(alpha: 0.7),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AtlasTimelineTrackPainter old) =>
      old.activeEraId != activeEraId ||
      old.position != position ||
      old.events.length != events.length ||
      old.eras.length != eras.length;
}

/// Bottom control bar with layer toggles, era-aware roads, 13 journeys, and ruler.
class AtlasBottomBar extends StatelessWidget {
  const AtlasBottomBar({
    super.key,
    required this.controller,
    required this.theme,
    required this.uiConfig,
    this.onJourneySelected,
  });

  final AtlasController controller;
  final AtlasThemeData theme;
  final AtlasUiConfig uiConfig;
  final ValueChanged<AtlasJourney?>? onJourneySelected;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final roadsWaiting =
        controller.showRoads && !controller.roadsAvailableForActiveEra;
    final roadsLabel = controller.isLoadingRoads
        ? s.roadsLoading
        : roadsWaiting
            ? s.roadsFrom63Bc
            : s.roads;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: _hudDecoration(theme),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (uiConfig.showLayerToggles) ...[
              _ToggleChip(
                label: s.places,
                icon: Icons.place_outlined,
                selected: controller.showPlaces,
                theme: theme,
                onTap: () => controller.setShowPlaces(!controller.showPlaces),
              ),
              const SizedBox(width: 6),
              _ToggleChip(
                label: s.rivers,
                icon: Icons.water_outlined,
                selected: controller.showRivers,
                theme: theme,
                onTap: () => controller.setShowRivers(!controller.showRivers),
              ),
              const SizedBox(width: 6),
              _ToggleChip(
                label: roadsLabel,
                icon: Icons.alt_route,
                selected: controller.showRoads,
                muted: roadsWaiting,
                theme: theme,
                onTap: () => controller.setShowRoads(!controller.showRoads),
              ),
              const SizedBox(width: 8),
            ],
            if (uiConfig.showJourneySelector &&
                controller.journeys.isNotEmpty) ...[
              _JourneyMenuButton(
                controller: controller,
                theme: theme,
                onSelected: onJourneySelected,
              ),
              const SizedBox(width: 6),
            ],
            if (uiConfig.showMeasureTool)
              _ToggleChip(
                label: controller.measureMode
                    ? '${controller.measureDistanceKm.toStringAsFixed(1)} km'
                    : s.measure,
                icon: Icons.straighten,
                selected: controller.measureMode,
                theme: theme,
                onTap: () => controller.setMeasureMode(!controller.measureMode),
              ),
            if (controller.measureMode &&
                controller.measurePoints.isNotEmpty) ...[
              const SizedBox(width: 4),
              IconButton(
                tooltip: s.undoPoint,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: controller.undoMeasurePoint,
                icon: Icon(Icons.undo, color: theme.hudForegroundColor),
              ),
              IconButton(
                tooltip: s.clearMeasurement,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: controller.clearMeasurePoints,
                icon: Icon(
                  Icons.delete_outline,
                  color: theme.hudForegroundColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.theme,
    required this.onTap,
    this.muted = false,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool muted;
  final AtlasThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = muted
        ? theme.hudForegroundColor.withValues(alpha: 0.52)
        : (selected ? theme.accentColor : theme.hudForegroundColor);

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: selected && !muted
              ? theme.accentColor.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color:
                selected && !muted ? theme.accentColor : theme.hudBorderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontStyle: muted ? FontStyle.italic : FontStyle.normal,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JourneyMenuButton extends StatelessWidget {
  const _JourneyMenuButton({
    required this.controller,
    required this.theme,
    this.onSelected,
  });

  final AtlasController controller;
  final AtlasThemeData theme;
  final ValueChanged<AtlasJourney?>? onSelected;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final active = controller.activeJourney;
    final eraById = {for (final e in controller.eras) e.id: e};

    return PopupMenuButton<String>(
      tooltip: s.selectJourneyTooltip,
      onSelected: (id) {
        final journey = id == '__none__'
            ? null
            : controller.journeys.where((j) => j.id == id).firstOrNull;
        controller.setActiveJourney(journey);
        onSelected?.call(journey);
      },
      itemBuilder: (context) => [
        PopupMenuItem(value: '__none__', child: Text(s.hideJourney)),
        const PopupMenuDivider(),
        ...controller.journeys.map((j) {
          final era = eraById[j.eraId];
          return PopupMenuItem(
            value: j.id,
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: j.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      controller.journeyName(j),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (era != null)
                      Text(
                        controller.eraName(era),
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active != null
              ? theme.accentColor.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active != null ? theme.accentColor : theme.hudBorderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.route,
              size: 15,
              color:
                  active != null ? theme.accentColor : theme.hudForegroundColor,
            ),
            const SizedBox(width: 4),
            Text(
              active == null ? s.journeys : controller.journeyName(active),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active != null
                    ? theme.accentColor
                    : theme.hudForegroundColor,
              ),
            ),
            Icon(
              Icons.arrow_drop_down,
              size: 16,
              color:
                  active != null ? theme.accentColor : theme.hudForegroundColor,
            ),
          ],
        ),
      ),
    );
  }
}

/// Default place detail card shown when a place is selected, organized into
/// compact tabs: Overview (+ Who ruled here), Timeline (Events & Battles),
/// People, Ancient Sources (Josephus, Tacitus, ...), and Scripture Verses.
class AtlasPlaceDetailCard extends StatefulWidget {
  const AtlasPlaceDetailCard({
    super.key,
    required this.controller,
    required this.place,
    required this.detail,
    required this.isLoading,
    required this.theme,
    required this.onClose,
    this.onVerseReferenceTap,
    this.onOpenLink,
  });

  final AtlasController controller;
  final AtlasPlace place;
  final AtlasPlaceDetail? detail;
  final bool isLoading;
  final AtlasThemeData theme;
  final VoidCallback onClose;
  final ValueChanged<String>? onVerseReferenceTap;
  final ValueChanged<Uri>? onOpenLink;

  @override
  State<AtlasPlaceDetailCard> createState() => _AtlasPlaceDetailCardState();
}

enum _PlaceTab { overview, timeline, people, ancient, verses }

class _AtlasPlaceDetailCardState extends State<AtlasPlaceDetailCard> {
  _PlaceTab _activeTab = _PlaceTab.overview;

  @override
  void didUpdateWidget(covariant AtlasPlaceDetailCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.place.id != widget.place.id) {
      _activeTab = _PlaceTab.overview;
    }
  }

  Widget _buildTabPill(_PlaceTab tab, String label, AtlasThemeData theme) {
    final active = _activeTab == tab;
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: () => setState(() => _activeTab = tab),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: active
              ? theme.accentColor.withValues(alpha: 0.16)
              : theme.hudForegroundColor.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: active
                ? theme.accentColor.withValues(alpha: 0.55)
                : theme.hudBorderColor.withValues(alpha: 0.5),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.2,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? theme.accentColor : theme.hudForegroundColor,
          ),
        ),
      ),
    );
  }

  Widget _buildTimelineTab(
    AtlasPlaceDetail detail,
    AtlasStrings s,
    AtlasThemeData theme,
  ) {
    // Merge events & battles sorted chronologically by year
    final items = <({
      int? year,
      bool isBattle,
      AtlasPlaceEvent? ev,
      AtlasBattle? battle
    })>[
      for (final ev in detail.events)
        (year: ev.year, isBattle: false, ev: ev, battle: null),
      for (final b in detail.battles)
        (year: b.year, isBattle: true, ev: null, battle: b),
    ]..sort((a, b) {
        if (a.year == null && b.year == null) return 0;
        if (a.year == null) return 1;
        if (b.year == null) return -1;
        return a.year!.compareTo(b.year!);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items.map((it) {
        if (it.isBattle && it.battle != null) {
          final b = it.battle!;
          return Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF8C3D22).withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFF8C3D22).withValues(alpha: 0.28),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.shield_outlined,
                        size: 13, color: Color(0xFF8C3D22)),
                    const SizedBox(width: 4),
                    Text(
                      b.year != null
                          ? '${s.battleTag} · ${s.formatYear(b.year!)}'
                          : s.battleTag,
                      style: const TextStyle(
                        fontSize: 10.8,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF8C3D22),
                      ),
                    ),
                    const Spacer(),
                    if (b.ref != null && b.ref!.isNotEmpty)
                      InkWell(
                        onTap: widget.onVerseReferenceTap == null
                            ? null
                            : () => widget.onVerseReferenceTap!(
                                  AtlasScriptureRef.tryParse(b.ref!)
                                          ?.formatted ??
                                      b.ref!,
                                ),
                        child: Text(
                          widget.controller.formatReferenceString(b.ref!),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: theme.accentColor,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  b.title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: theme.hudForegroundColor,
                  ),
                ),
                if (b.sides != null && b.sides!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    b.sides!,
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.hudForegroundColor.withValues(alpha: 0.8),
                    ),
                  ),
                ],
                if (b.outcome != null && b.outcome!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    b.outcome!,
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: theme.hudForegroundColor.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ],
            ),
          );
        }
        final ev = it.ev!;
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 5, right: 8),
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: theme.accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ev.year != null)
                      Text(
                        s.formatYear(ev.year!),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: theme.accentColor,
                        ),
                      ),
                    Text(
                      ev.title,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.hudForegroundColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(growable: false),
    );
  }

  Widget _buildAncientSourcesTab(
    AtlasPlaceDetail detail,
    AtlasThemeData theme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: detail.ancientSources.map((src) {
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: theme.hudForegroundColor.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(8),
            border:
                Border.all(color: theme.hudBorderColor.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        src.author,
                        if (src.work.isNotEmpty) src.work,
                        if (src.passage != null && src.passage!.isNotEmpty)
                          src.passage!,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: theme.accentColor,
                      ),
                    ),
                  ),
                  if (widget.onOpenLink != null && src.url != null)
                    InkWell(
                      onTap: () => widget.onOpenLink!(src.url!),
                      child: Icon(
                        Icons.open_in_new,
                        size: 14,
                        color: theme.accentColor,
                      ),
                    ),
                ],
              ),
              if (src.summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  src.summary,
                  style: TextStyle(
                    fontSize: 11.8,
                    height: 1.38,
                    color: theme.hudForegroundColor,
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList(growable: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final place = widget.place;
    final detail = widget.detail;
    final theme = widget.theme;
    final s = controller.strings;
    final refs = place.verses.take(24).toList(growable: false);
    final localizedName = controller.placeName(place);
    final photos = (detail != null && detail.photos.isNotEmpty)
        ? detail.photos
        : place.photos;
    final bmUrl = place.bibleMapperImageFinderUrl;
    final nearby = controller.nearbyPlaces(place);
    final pleiadesUrl = detail?.pleiadesUrl;
    final rulers = controller.rulersForPlace(place);

    final availableTabs = <(_PlaceTab, String)>[
      (_PlaceTab.overview, s.tabOverview),
      if (detail != null && detail.hasTimeline)
        (
          _PlaceTab.timeline,
          '${s.tabTimeline} (${detail.events.length + detail.battles.length})',
        ),
      if (detail != null && detail.hasPeople) (_PlaceTab.people, s.tabPeople),
      if (detail != null && detail.ancientSources.isNotEmpty)
        (
          _PlaceTab.ancient,
          '${s.tabAncient} (${detail.ancientSources.length})'
        ),
      if (refs.isNotEmpty)
        (_PlaceTab.verses, '${s.tabVerses} (${place.verseCount})'),
    ];
    if (!availableTabs.any((t) => t.$1 == _activeTab)) {
      _activeTab = _PlaceTab.overview;
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380, maxHeight: 440),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: _hudDecoration(theme),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AtlasPlaceTypeIcon(
                  place: place,
                  theme: theme,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizedName,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: theme.hudForegroundColor,
                        ),
                      ),
                      if (place.modernName != null)
                        Text(
                          '${s.modernPrefix}: ${place.modernName}',
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                theme.hudForegroundColor.withValues(alpha: 0.7),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  onPressed: widget.onClose,
                  icon: Icon(Icons.close, color: theme.hudForegroundColor),
                ),
              ],
            ),
            if (widget.isLoading)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (availableTabs.length > 1) ...[
              const SizedBox(height: 8),
              // SingleChildScrollView(
              // scrollDirection: Axis.horizontal,
              // child:
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < availableTabs.length; i++) ...[
                    // if (i > 0) const SizedBox(width: 5),
                    _buildTabPill(
                      availableTabs[i].$1,
                      availableTabs[i].$2,
                      theme,
                    ),
                  ],
                ],
              ),
              // ),
              const Divider(),
            ],
            const SizedBox(height: 9),
            Expanded(
              child: SingleChildScrollView(
                child: switch (_activeTab) {
                  _PlaceTab.overview => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _MetaPill(
                              label: s.placeSubtypeLabel(place),
                              theme: theme,
                            ),
                            _MetaPill(
                              label:
                                  '${s.confidenceLabel(place.confidence)} (${place.score})',
                              theme: theme,
                              tooltip: s.confidenceScoreTooltip,
                            ),
                            _MetaPill(
                              label: '${place.verseCount} ${s.versesSuffix}',
                              theme: theme,
                            ),
                          ],
                        ),
                        if (photos.isNotEmpty ||
                            (widget.onOpenLink != null &&
                                (bmUrl != null || pleiadesUrl != null))) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (photos.isNotEmpty)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: theme.accentColor,
                                    side: BorderSide(
                                      color: theme.accentColor
                                          .withValues(alpha: 0.5),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                  onPressed: () => showAtlasPlacePhotoDialog(
                                    context: context,
                                    placeName: localizedName,
                                    photos: photos,
                                    strings: s,
                                    theme: theme,
                                    bibleMapperUrl: bmUrl,
                                    onOpenLink: widget.onOpenLink,
                                  ),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    s.viewPhotosLabel(photos.length),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              if (widget.onOpenLink != null && bmUrl != null)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: theme.hudForegroundColor,
                                    side:
                                        BorderSide(color: theme.hudBorderColor),
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                  onPressed: () => widget.onOpenLink!(bmUrl),
                                  icon: const Icon(Icons.open_in_new, size: 14),
                                  label: Text(
                                    s.moreOnBibleMapper,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              if (widget.onOpenLink != null &&
                                  pleiadesUrl != null)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: theme.hudForegroundColor,
                                    side:
                                        BorderSide(color: theme.hudBorderColor),
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                  onPressed: () =>
                                      widget.onOpenLink!(pleiadesUrl),
                                  icon: const Icon(Icons.public, size: 14),
                                  label: const Text(
                                    'Pleiades',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (detail != null &&
                            detail.ancientNames.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            '${s.ancientNames}: ${detail.ancientNames.join(', ')}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontStyle: FontStyle.italic,
                              color: theme.hudForegroundColor
                                  .withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                        if (detail?.description != null &&
                            detail!.description!.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            detail.description!,
                            style: TextStyle(
                              fontSize: 12.2,
                              height: 1.38,
                              color: theme.hudForegroundColor,
                            ),
                          ),
                        ],
                        if (rulers.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            s.whoRuledHere,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: theme.hudForegroundColor
                                  .withValues(alpha: 0.75),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 6,
                            runSpacing: 5,
                            children: rulers
                                .map(
                                  (r) => ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    avatar: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: r.color,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    label: Text(
                                      '${r.empireLabel} (${s.formatYear(r.era.yearStart)})',
                                      style: TextStyle(
                                        fontSize: 10.8,
                                        color: theme.hudForegroundColor,
                                      ),
                                    ),
                                    onPressed: () =>
                                        controller.setActiveEra(r.era),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ],
                        if (detail != null &&
                            detail.booksWritten.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            s.booksWrittenHere,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: theme.hudForegroundColor
                                  .withValues(alpha: 0.75),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: detail.booksWritten
                                .map((b) => _MetaPill(label: b, theme: theme))
                                .toList(growable: false),
                          ),
                        ],
                        if (nearby.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            '${s.alsoAtLocation} (${nearby.length})',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: theme.hudForegroundColor
                                  .withValues(alpha: 0.75),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: nearby
                                .map(
                                  (other) => ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    label: Text(
                                      controller.placeName(other),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: theme.hudForegroundColor,
                                      ),
                                    ),
                                    onPressed: () =>
                                        controller.selectPlace(other),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ],
                      ],
                    ),
                  _PlaceTab.timeline => _buildTimelineTab(detail!, s, theme),
                  _PlaceTab.people => _PlacePeopleWrap(
                      detail: detail!,
                      controller: controller,
                      theme: theme,
                      strings: s,
                      onPlaceNavigate: (targetPlace) {
                        controller.selectPlace(targetPlace);
                        controller.flyTo(
                          targetPlace.location,
                          zoomScale: math.max(
                            controller.scale,
                            controller.minScale * 4.0,
                          ),
                        );
                      },
                    ),
                  _PlaceTab.ancient => _buildAncientSourcesTab(detail!, theme),
                  _PlaceTab.verses => Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: refs
                          .map(
                            (ref) => ActionChip(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              label: Text(
                                controller.formatReferenceString(ref),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: theme.hudForegroundColor,
                                ),
                              ),
                              onPressed: widget.onVerseReferenceTap == null
                                  ? null
                                  : () => widget.onVerseReferenceTap!(
                                        AtlasScriptureRef.tryParse(ref)
                                                ?.formatted ??
                                            ref,
                                      ),
                            ),
                          )
                          .toList(growable: false),
                    ),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.label, required this.theme, this.tooltip});

  final String label;
  final AtlasThemeData theme;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final Widget widget = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: theme.hudBorderColor.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: theme.hudForegroundColor,
        ),
      ),
    );
    if (tooltip != null) {
      return Tooltip(
        message: tooltip,
        child: widget,
      );
    }
    return widget;
  }
}

/// Compact certainty legend (`Secure · Probable · Proposed`).
class AtlasConfidenceLegend extends StatelessWidget {
  const AtlasConfidenceLegend({
    super.key,
    required this.strings,
    required this.theme,
  });

  final AtlasStrings strings;
  final AtlasThemeData theme;

  @override
  Widget build(BuildContext context) {
    Widget item(String label, Widget dot) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            dot,
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                color: theme.hudForegroundColor.withValues(alpha: 0.8),
              ),
            ),
          ],
        );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: _hudDecoration(theme),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(
            strings.secure,
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: theme.placeDotColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 10),
          item(
            strings.probable,
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: theme.labelHaloColor,
                border: Border.all(color: theme.placeDotColor, width: 1.4),
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 10),
          item(
            strings.proposed,
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: theme.placeDotColor.withValues(alpha: 0.35),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive stop-by-stop strip shown when a biblical journey is active.
class AtlasJourneyStrip extends StatelessWidget {
  AtlasJourneyStrip({
    super.key,
    required this.journey,
    required this.controller,
    required this.theme,
  });

  final AtlasJourney journey;
  final AtlasController controller;
  final AtlasThemeData theme;
  final ScrollController scroller = ScrollController();

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 480),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: _hudDecoration(theme),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  color: journey.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  controller.journeyName(journey),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: theme.hudForegroundColor,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () => controller.setActiveJourney(null),
                icon: Icon(Icons.close, color: theme.hudForegroundColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 55,
            width: double.infinity,
            child: Scrollbar(
              thumbVisibility: true,
              child: ListView.separated(
                controller: scroller,
                scrollDirection: Axis.horizontal,
                itemCount: journey.stops.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (context, i) {
                  final stop = journey.stops[i];
                  return Tooltip(
                    message: controller.journeyStopNote(journey, i, stop),
                    child: ActionChip(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      avatar: CircleAvatar(
                        backgroundColor: journey.color,
                        radius: 9,
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(
                              fontSize: 10, color: Colors.white),
                        ),
                      ),
                      label: Text(
                        controller.journeyStopName(journey, i, stop),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.hudForegroundColor,
                        ),
                      ),
                      onPressed: () => controller.flyTo(
                        stop.location,
                        zoomScale: math.max(
                            controller.scale, controller.minScale * 3.5),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

BoxDecoration _hudDecoration(AtlasThemeData theme) {
  return BoxDecoration(
    color: theme.hudSurfaceColor,
    borderRadius: BorderRadius.circular(10),
    border: Border.all(color: theme.hudBorderColor),
    boxShadow: const [
      BoxShadow(
        color: Color(0x1F000000),
        blurRadius: 10,
        offset: Offset(0, 3),
      ),
    ],
  );
}

/// Miniature visual icon badge representing a biblical place's granular subtype.
class AtlasPlaceTypeIcon extends StatelessWidget {
  const AtlasPlaceTypeIcon({
    super.key,
    required this.place,
    required this.theme,
    this.size = 18,
  });

  final AtlasPlace place;
  final AtlasThemeData theme;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _resolveIconAndColor();
    return Container(
      width: size + 12,
      height: size + 12,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Icon(icon, size: size, color: color),
    );
  }

  (IconData, Color) _resolveIconAndColor() {
    final sub = place.subtype?.toLowerCase();
    if (place.isMajorCity) {
      return (Icons.location_city, theme.accentColor);
    }
    return switch (sub) {
      'settlement' => (Icons.holiday_village_outlined, theme.placeDotColor),
      'campsite' => (Icons.festival_outlined, const Color(0xFF9C6635)),
      'fortification' => (Icons.fort_outlined, const Color(0xFF7A4B3A)),
      'gate' => (Icons.door_sliding_outlined, const Color(0xFF7A4B3A)),
      'altar' || 'structure' || 'hall' || 'room' => (
          Icons.account_balance_outlined,
          const Color(0xFF8C5B38),
        ),
      'mountain' ||
      'mountain range' ||
      'mountain ridge' ||
      'hill' ||
      'cliff' ||
      'rock' =>
        (
          Icons.landscape_outlined,
          const Color(0xFF6B5A47),
        ),
      'valley' || 'mountain pass' || 'natural area' => (
          Icons.terrain_outlined,
          const Color(0xFF7D6B4E),
        ),
      'spring' || 'well' || 'pool' || 'ford' => (
          Icons.water_drop_outlined,
          theme.riverColor,
        ),
      'river' || 'wadi' || 'canal' || 'body of water' => (
          Icons.waves,
          theme.riverColor,
        ),
      'tree' || 'forest' || 'garden' || 'field' => (
          Icons.park_outlined,
          const Color(0xFF567349),
        ),
      'island' => (Icons.public_outlined, theme.riverColor),
      'region' || 'people group' => (
          Icons.map_outlined,
          theme.regionLabelColor,
        ),
      _ => (Icons.place_outlined, theme.placeDotColor),
    };
  }
}

/// Opens a centered gallery dialog displaying all linked Wikimedia Commons
/// photographs of a biblical site (with next/previous navigation, zoom via
/// [InteractiveViewer], graceful offline fallback, and optional BibleMapper link).
Future<void> showAtlasPlacePhotoDialog({
  required BuildContext context,
  required String placeName,
  required List<AtlasPlacePhoto> photos,
  required AtlasStrings strings,
  required AtlasThemeData theme,
  Uri? bibleMapperUrl,
  ValueChanged<Uri>? onOpenLink,
}) {
  if (photos.isEmpty) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _AtlasPlacePhotoGalleryDialog(
      placeName: placeName,
      photos: photos,
      strings: strings,
      theme: theme,
      bibleMapperUrl: bibleMapperUrl,
      onOpenLink: onOpenLink,
    ),
  );
}

class _AtlasPlacePhotoGalleryDialog extends StatefulWidget {
  const _AtlasPlacePhotoGalleryDialog({
    required this.placeName,
    required this.photos,
    required this.strings,
    required this.theme,
    this.bibleMapperUrl,
    this.onOpenLink,
  });

  final String placeName;
  final List<AtlasPlacePhoto> photos;
  final AtlasStrings strings;
  final AtlasThemeData theme;
  final Uri? bibleMapperUrl;
  final ValueChanged<Uri>? onOpenLink;

  @override
  State<_AtlasPlacePhotoGalleryDialog> createState() =>
      _AtlasPlacePhotoGalleryDialogState();
}

class _AtlasPlacePhotoGalleryDialogState
    extends State<_AtlasPlacePhotoGalleryDialog> {
  int _index = 0;
  final Set<String> _failedThumbUrls = <String>{};

  /// Returns a Wikimedia Commons thumbnail URL for [url] when applicable.
  ///
  /// Uses a standard MediaWiki thumbnail step (`960px`):
  /// https://www.mediawiki.org/wiki/Common_thumbnail_sizes
  static String _getWikimediaThumbUrl(String url, {int width = 960}) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host != 'upload.wikimedia.org') {
      return url;
    }

    const commonsPrefix = '/wikipedia/commons/';
    final path = uri.path;
    if (!path.startsWith(commonsPrefix)) return url;

    final rest = path.substring(commonsPrefix.length);
    if (rest.isEmpty ||
        rest.startsWith('thumb/') ||
        rest.startsWith('archive/') ||
        rest.endsWith('/')) {
      return url;
    }

    final fileName = rest.split('/').last;
    if (fileName.isEmpty) return url;

    final lower = fileName.toLowerCase();
    final String thumbName;
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp')) {
      thumbName = '${width}px-$fileName';
    } else if (lower.endsWith('.svg')) {
      thumbName = '${width}px-$fileName.png';
    } else if (lower.endsWith('.tif') || lower.endsWith('.tiff')) {
      thumbName = 'lossy-page1-${width}px-$fileName.jpg';
    } else {
      return url;
    }

    return 'https://${uri.host}/wikipedia/commons/thumb/$rest/$thumbName';
  }

  void _prev() {
    setState(() {
      _index = (_index - 1 + widget.photos.length) % widget.photos.length;
    });
  }

  void _next() {
    setState(() {
      _index = (_index + 1) % widget.photos.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photos[_index];
    final hasMulti = widget.photos.length > 1;
    final theme = widget.theme;
    final strings = widget.strings;
    final thumbUrl = _getWikimediaThumbUrl(photo.url);
    final useOriginal =
        _failedThumbUrls.contains(photo.url) || thumbUrl == photo.url;
    final imageUrl = useOriginal ? photo.url : thumbUrl;

    return Dialog(
      backgroundColor: theme.hudSurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.hudBorderColor),
      ),
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 600),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.photo_library_outlined,
                    size: 18,
                    color: theme.accentColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.placeName,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: theme.hudForegroundColor,
                      ),
                    ),
                  ),
                  if (hasMulti)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: theme.hudBorderColor.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_index + 1} / ${widget.photos.length}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.hudForegroundColor,
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: strings.close,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: theme.hudForegroundColor),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: theme.hudBorderColor),
            Flexible(
              child: Container(
                color: const Color(0xFF1C1917),
                constraints: const BoxConstraints(minHeight: 260),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    InteractiveViewer(
                      key: ValueKey(photo.url),
                      minScale: 1.0,
                      maxScale: 4.0,
                      child: Image.network(
                        imageUrl,
                        cacheWidth: 1280,
                        fit: BoxFit.contain,
                        loadingBuilder: (context, child, progress) {
                          if (progress == null) return child;
                          return Center(
                            child: CircularProgressIndicator(
                              value: progress.expectedTotalBytes != null
                                  ? progress.cumulativeBytesLoaded /
                                      progress.expectedTotalBytes!
                                  : null,
                              color: theme.accentColor,
                            ),
                          );
                        },
                        errorBuilder: (context, error, stackTrace) {
                          if (!useOriginal) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted &&
                                  !_failedThumbUrls.contains(photo.url)) {
                                setState(() {
                                  _failedThumbUrls.add(photo.url);
                                });
                              }
                            });
                            return Center(
                              child: CircularProgressIndicator(
                                color: theme.accentColor,
                              ),
                            );
                          }
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.wifi_off,
                                    size: 36,
                                    color: Colors.white.withValues(alpha: 0.65),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    strings.photoOfflineError,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.8),
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (hasMulti) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0x99000000),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _prev,
                            icon: const Icon(Icons.chevron_left),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0x99000000),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _next,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (photo.description.isNotEmpty) ...[
                    Text(
                      photo.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: theme.hudForegroundColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Row(
                    children: [
                      Builder(builder: (context) {
                        Widget child = Text(
                          [
                            '${strings.photoCreditPrefix}: ${photo.credit}',
                            if (photo.license.isNotEmpty) photo.license,
                            'Wikimedia Commons',
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.hudForegroundColor
                                .withValues(alpha: 0.65),
                          ),
                        );
                        if (widget.onOpenLink != null && photo.url.isNotEmpty) {
                          //
                          child = TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: theme.accentColor,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () =>
                                widget.onOpenLink!(Uri.parse(photo.url)),
                            icon: Tooltip(
                                message: strings.openInBrowser,
                                child: const Icon(Icons.open_in_new, size: 14)),
                            label: child,
                          );
                        }
                        return child;
                      }),
                      const Spacer(),
                      if (widget.onOpenLink != null &&
                          widget.bibleMapperUrl != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: theme.accentColor,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () =>
                              widget.onOpenLink!(widget.bibleMapperUrl!),
                          icon: Tooltip(
                              message: strings.openInBrowser,
                              child: const Icon(Icons.open_in_new, size: 14)),
                          label: Text(
                            strings.moreOnBibleMapper,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkedPersonEntry {
  _LinkedPersonEntry({
    required this.id,
    required this.label,
    this.person,
  });

  final String id;
  final String label;
  final AtlasPerson? person;
  bool born = false;
  bool died = false;
  bool visited = false;
}

class _PlacePeopleWrap extends StatelessWidget {
  const _PlacePeopleWrap({
    required this.detail,
    required this.controller,
    required this.theme,
    required this.strings,
    required this.onPlaceNavigate,
  });

  final AtlasPlaceDetail detail;
  final AtlasController controller;
  final AtlasThemeData theme;
  final AtlasStrings strings;
  final ValueChanged<AtlasPlace> onPlaceNavigate;

  List<_LinkedPersonEntry> _buildEntries() {
    final map = <String, _LinkedPersonEntry>{};

    void addAll(List<String> ids, List<String> names, String role) {
      final count = ids.isNotEmpty ? ids.length : names.length;
      for (var i = 0; i < count; i++) {
        final id = i < ids.length ? ids[i] : names[i];
        final person = controller.personById(id);
        final label = person != null
            ? controller.personName(person)
            : (i < names.length ? names[i] : id);
        final entry = map.putIfAbsent(
          id,
          () => _LinkedPersonEntry(id: id, label: label, person: person),
        );
        if (role == 'born') entry.born = true;
        if (role == 'died') entry.died = true;
        if (role == 'visited') entry.visited = true;
      }
    }

    addAll(detail.peopleBornIds, detail.peopleBorn, 'born');
    addAll(detail.peopleDiedIds, detail.peopleDied, 'died');
    addAll(detail.peopleVisitedIds, detail.peopleVisited, 'visited');
    return map.values.take(14).toList(growable: false);
  }

  String _tooltipText(_LinkedPersonEntry entry) {
    final p = entry.person;
    final lines = <String>[];
    final header = StringBuffer(entry.label);
    if (p != null && (p.birthYear != null || p.deathYear != null)) {
      final span = (p.birthYear != null && p.deathYear != null)
          ? strings.formatYearRange(p.birthYear!, p.deathYear!)
          : strings.formatYear((p.birthYear ?? p.deathYear)!);
      header.write(' ($span)');
    }
    lines.add(header.toString());

    final roles = <String>[
      if (entry.born) strings.bornHere,
      if (entry.died) strings.diedHere,
      if (entry.visited && !entry.born && !entry.died) strings.eventHere,
    ];
    if (roles.isNotEmpty) lines.add(roles.join(' · '));

    if (p != null) {
      if (p.birthPlaceId != null) {
        final bp = controller.placeById(p.birthPlaceId!);
        if (bp != null) {
          lines.add('${strings.bornIn}: ${controller.placeName(bp)}');
        }
      }
      if (p.deathPlaceId != null) {
        final dp = controller.placeById(p.deathPlaceId!);
        if (dp != null) {
          lines.add('${strings.diedIn}: ${controller.placeName(dp)}');
        }
      }
      final bio = controller.personSummary(p);
      if (bio != null && bio.isNotEmpty) {
        final shortBio = bio.length > 150 ? '${bio.substring(0, 147)}...' : bio;
        lines.add(shortBio);
      }
      lines.add(strings.clickForDetails);
    }
    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildEntries();
    return Wrap(
      spacing: 6,
      runSpacing: 5,
      children: entries.map((entry) {
        final hasRich = entry.person != null;
        return Tooltip(
          message: _tooltipText(entry),
          waitDuration: const Duration(milliseconds: 250),
          child: InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: hasRich
                ? () => _showPersonDialog(context, entry.person!)
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
              decoration: BoxDecoration(
                color: theme.hudForegroundColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: hasRich
                      ? theme.hudBorderColor.withValues(alpha: 0.8)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (entry.born)
                    const Padding(
                      padding: EdgeInsets.only(right: 3),
                      child: Icon(
                        Icons.child_care,
                        size: 12,
                        color: Color(0xFF2E6F40),
                      ),
                    ),
                  if (entry.died)
                    const Padding(
                      padding: EdgeInsets.only(right: 3),
                      child: Text(
                        '✝',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.0,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF8C3D22),
                        ),
                      ),
                    ),
                  if (!entry.born && !entry.died && entry.visited)
                    Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: Icon(
                        Icons.event_note,
                        size: 11.5,
                        color: theme.accentColor.withValues(alpha: 0.8),
                      ),
                    ),
                  Text(
                    entry.label,
                    style: TextStyle(
                      fontSize: 11.2,
                      fontWeight: hasRich ? FontWeight.w600 : FontWeight.w400,
                      color: theme.hudForegroundColor.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(growable: false),
    );
  }

  void _showPersonDialog(BuildContext context, AtlasPerson initialPerson) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => _AtlasPersonModal(
        initialPerson: initialPerson,
        controller: controller,
        theme: theme,
        strings: strings,
        onNavigatePlace: (targetPlace) {
          Navigator.of(dialogCtx).pop();
          onPlaceNavigate(targetPlace);
        },
      ),
    );
  }
}

class _AtlasPersonModal extends StatefulWidget {
  const _AtlasPersonModal({
    required this.initialPerson,
    required this.controller,
    required this.theme,
    required this.strings,
    required this.onNavigatePlace,
  });

  final AtlasPerson initialPerson;
  final AtlasController controller;
  final AtlasThemeData theme;
  final AtlasStrings strings;
  final ValueChanged<AtlasPlace> onNavigatePlace;

  @override
  State<_AtlasPersonModal> createState() => _AtlasPersonModalState();
}

class _AtlasPersonModalState extends State<_AtlasPersonModal> {
  late AtlasPerson _person;
  final List<AtlasPerson> _history = [];
  bool _showAllPartners = false;
  bool _showAllChildren = false;

  @override
  void initState() {
    super.initState();
    _person = widget.initialPerson;
  }

  void _openRelative(AtlasPerson next) {
    setState(() {
      _history.add(_person);
      _person = next;
      _showAllPartners = false;
      _showAllChildren = false;
    });
  }

  void _goBack() {
    if (_history.isEmpty) return;
    setState(() {
      _person = _history.removeLast();
      _showAllPartners = false;
      _showAllChildren = false;
    });
  }

  Widget _buildPlaceActionChip({
    required IconData icon,
    required Color iconColor,
    required String prefix,
    required AtlasPlace place,
  }) {
    final theme = widget.theme;
    return ActionChip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 15, color: iconColor),
      label: Text(
        '$prefix: ${widget.controller.placeName(place)}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: theme.hudForegroundColor,
        ),
      ),
      onPressed: () => widget.onNavigatePlace(place),
    );
  }

  String _relativeTooltip(AtlasPerson linked, String display) {
    final s = widget.strings;
    final lines = <String>[];
    final header = StringBuffer(display);
    if (linked.birthYear != null || linked.deathYear != null) {
      final span = (linked.birthYear != null && linked.deathYear != null)
          ? s.formatYearRange(linked.birthYear!, linked.deathYear!)
          : s.formatYear((linked.birthYear ?? linked.deathYear)!);
      header.write(' ($span)');
    }
    lines.add(header.toString());
    if (linked.birthPlaceId != null) {
      final bp = widget.controller.placeById(linked.birthPlaceId!);
      if (bp != null)
        lines.add('${s.bornIn}: ${widget.controller.placeName(bp)}');
    }
    if (linked.deathPlaceId != null) {
      final dp = widget.controller.placeById(linked.deathPlaceId!);
      if (dp != null)
        lines.add('${s.diedIn}: ${widget.controller.placeName(dp)}');
    }
    final bio = widget.controller.personSummary(linked);
    if (bio != null && bio.isNotEmpty) {
      lines.add(bio.length > 150 ? '${bio.substring(0, 147)}...' : bio);
    }
    lines.add(s.clickForDetails);
    return lines.join('\n');
  }

  Widget _buildRelativeChip(AtlasPersonRelative rel) {
    final theme = widget.theme;
    final linked =
        rel.id != null ? widget.controller.personById(rel.id!) : null;
    final display =
        linked != null ? widget.controller.personName(linked) : rel.name;
    if (linked == null) {
      return _MetaPill(label: display, theme: theme);
    }
    return Tooltip(
      message: _relativeTooltip(linked, display),
      waitDuration: const Duration(milliseconds: 220),
      child: ActionChip(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        label: Text(
          display,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: theme.accentColor,
          ),
        ),
        onPressed: () => _openRelative(linked),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final s = widget.strings;
    final p = _person;
    final displayName = widget.controller.personName(p);
    final bio = widget.controller.personSummary(p);
    final birthPlace = p.birthPlaceId != null
        ? widget.controller.placeById(p.birthPlaceId!)
        : null;
    final deathPlace = p.deathPlaceId != null
        ? widget.controller.placeById(p.deathPlaceId!)
        : null;
    final relatedPlaces = p.placeIds
        .where((id) => id != p.birthPlaceId && id != p.deathPlaceId)
        .map(widget.controller.placeById)
        .whereType<AtlasPlace>()
        .take(10)
        .toList(growable: false);

    String? lifespan;
    if (p.birthYear != null && p.deathYear != null) {
      lifespan = s.formatYearRange(p.birthYear!, p.deathYear!);
    } else if (p.birthYear != null) {
      lifespan = s.formatYear(p.birthYear!);
    } else if (p.deathYear != null) {
      lifespan = '✝ ${s.formatYear(p.deathYear!)}';
    }

    return Dialog(
      backgroundColor: theme.hudSurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.hudBorderColor),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_history.isNotEmpty)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: widget.controller.personName(_history.last),
                      onPressed: _goBack,
                      icon: Icon(
                        Icons.arrow_back,
                        size: 19,
                        color: theme.hudForegroundColor,
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.person,
                      size: 20,
                      color: theme.accentColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: theme.hudForegroundColor,
                          ),
                        ),
                        if (p.displayTitle != null &&
                            p.displayTitle != p.name &&
                            p.displayTitle != displayName)
                          Text(
                            p.displayTitle!,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.hudForegroundColor
                                  .withValues(alpha: 0.7),
                            ),
                          ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (lifespan != null)
                              _MetaPill(label: lifespan, theme: theme),
                            if (p.verseCount > 0)
                              _MetaPill(
                                label: '${p.verseCount} ${s.versesSuffix}',
                                theme: theme,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: theme.hudForegroundColor),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (p.alsoCalled.isNotEmpty) ...[
                        Text(
                          '${s.alsoCalled}: ${p.alsoCalled.join(', ')}',
                          style: TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: theme.hudForegroundColor
                                .withValues(alpha: 0.75),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (birthPlace != null ||
                          deathPlace != null ||
                          relatedPlaces.isNotEmpty) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (birthPlace != null)
                              _buildPlaceActionChip(
                                icon: Icons.child_care,
                                iconColor: const Color(0xFF2E6F40),
                                prefix: s.bornIn,
                                place: birthPlace,
                              ),
                            if (deathPlace != null)
                              _buildPlaceActionChip(
                                icon: Icons.location_on,
                                iconColor: const Color(0xFF8C3D22),
                                prefix: s.diedIn,
                                place: deathPlace,
                              ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: theme.accentColor,
                                side: BorderSide(
                                  color:
                                      theme.accentColor.withValues(alpha: 0.5),
                                ),
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: () {
                                Navigator.of(context).pop();
                                widget.controller.focusOnPerson(p);
                              },
                              icon: const Icon(Icons.map_outlined, size: 15),
                              label: Text(
                                s.viewPlacesOnMap,
                                style: const TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (bio != null && bio.isNotEmpty) ...[
                        Text(
                          bio,
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.45,
                            color: theme.hudForegroundColor,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (widget.controller
                          .journeysForPerson(p)
                          .isNotEmpty) ...[
                        Text(
                          s.journeysLinked.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10.8,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w700,
                            color: theme.hudForegroundColor
                                .withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(height: 5),
                        ...widget.controller.journeysForPerson(p).take(6).map(
                              (j) => InkWell(
                                borderRadius: BorderRadius.circular(7),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.controller.setActiveJourney(j);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 5, horizontal: 4),
                                  child: Row(
                                    children: [
                                      Icon(Icons.route,
                                          size: 15, color: j.color),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          widget.controller.journeyName(j),
                                          style: TextStyle(
                                            fontSize: 12.2,
                                            fontWeight: FontWeight.w600,
                                            color: theme.hudForegroundColor,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        s.stopsCount(j.stops.length),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme.hudForegroundColor
                                              .withValues(alpha: 0.62),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        const SizedBox(height: 10),
                      ],
                      if (p.hasFamily) ...[
                        Text(
                          s.lineage.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10.8,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w700,
                            color: theme.hudForegroundColor
                                .withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.hudForegroundColor
                                .withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  theme.hudBorderColor.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (p.lineage.isNotEmpty) ...[
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (var i = 0;
                                        i < p.lineage.length;
                                        i++) ...[
                                      if (i == 1 && p.lineageSkipped > 0) ...[
                                        Text(
                                          '→ ${s.moreGenerations(p.lineageSkipped)} →',
                                          style: TextStyle(
                                            fontSize: 10.8,
                                            fontStyle: FontStyle.italic,
                                            color: theme.hudForegroundColor
                                                .withValues(alpha: 0.6),
                                          ),
                                        ),
                                      ] else if (i > 0)
                                        Text(
                                          '→',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: theme.hudForegroundColor
                                                .withValues(alpha: 0.5),
                                          ),
                                        ),
                                      _buildRelativeChip(p.lineage[i]),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (p.father != null || p.mother != null) ...[
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (p.father != null) ...[
                                      Text(
                                        '${s.father}:',
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w700,
                                          color: theme.hudForegroundColor
                                              .withValues(alpha: 0.72),
                                        ),
                                      ),
                                      _buildRelativeChip(p.father!),
                                    ],
                                    if (p.mother != null) ...[
                                      Text(
                                        '${s.mother}:',
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w700,
                                          color: theme.hudForegroundColor
                                              .withValues(alpha: 0.72),
                                        ),
                                      ),
                                      _buildRelativeChip(p.mother!),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 6),
                              ],
                              if (p.partners.isNotEmpty) ...[
                                Text(
                                  '${s.spouse} (${p.partners.length})',
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w700,
                                    color: theme.hudForegroundColor
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    ...(_showAllPartners
                                            ? p.partners
                                            : p.partners.take(6))
                                        .map(_buildRelativeChip),
                                    if (p.partners.length > 6)
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        label: Text(
                                          _showAllPartners
                                              ? s.showLess
                                              : s.moreCount(
                                                  p.partners.length - 6),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: theme.accentColor,
                                          ),
                                        ),
                                        onPressed: () => setState(() =>
                                            _showAllPartners =
                                                !_showAllPartners),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (p.children.isNotEmpty) ...[
                                Text(
                                  '${s.children} (${p.children.length})',
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w700,
                                    color: theme.hudForegroundColor
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    ...(_showAllChildren
                                            ? p.children
                                            : p.children.take(8))
                                        .map(_buildRelativeChip),
                                    if (p.children.length > 8)
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        label: Text(
                                          _showAllChildren
                                              ? s.showLess
                                              : s.moreCount(
                                                  p.children.length - 8),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: theme.accentColor,
                                          ),
                                        ),
                                        onPressed: () => setState(() =>
                                            _showAllChildren =
                                                !_showAllChildren),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (p.livedPlaces.isNotEmpty ||
                          relatedPlaces.isNotEmpty) ...[
                        Text(
                          s.whereLivedAndActed.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10.8,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w700,
                            color: theme.hudForegroundColor
                                .withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(height: 5),
                        if (p.livedPlaces.isNotEmpty)
                          ...p.livedPlaces.take(16).map((lp) {
                            final pl = widget.controller.placeById(lp.placeId);
                            if (pl == null) return const SizedBox.shrink();
                            return InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => widget.onNavigatePlace(pl),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 5, horizontal: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        widget.controller.placeName(pl),
                                        style: TextStyle(
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w600,
                                          color: theme.hudForegroundColor,
                                        ),
                                      ),
                                    ),
                                    if (lp.ref != null && lp.ref!.isNotEmpty)
                                      Text(
                                        widget.controller
                                            .formatReferenceString(lp.ref!),
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          color: theme.hudForegroundColor
                                              .withValues(alpha: 0.62),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          })
                        else
                          Wrap(
                            spacing: 6,
                            runSpacing: 5,
                            children: relatedPlaces
                                .map(
                                  (pl) => ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    avatar: Icon(
                                      Icons.place_outlined,
                                      size: 14,
                                      color: theme.accentColor,
                                    ),
                                    label: Text(
                                      widget.controller.placeName(pl),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: theme.hudForegroundColor,
                                      ),
                                    ),
                                    onPressed: () => widget.onNavigatePlace(pl),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
