import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';
import 'package:daiz_launcher/ui/widgets/music_spectrum_bar.dart';
import 'package:daiz_launcher/ui/widgets/vinyl_turntable_cover.dart';

class ThemePaletteSelection {
  const ThemePaletteSelection({
    required this.accent,
    required this.surfaceBase,
    required this.surfaceCard,
  });

  final Color accent;
  final Color surfaceBase;
  final Color surfaceCard;
}

Future<ThemePaletteSelection?> showThemeColorPickerDialog({
  required BuildContext context,
  required Color initialAccent,
  required Color initialSurfaceBase,
  required Color initialSurfaceCard,
  required Color surfaceColor,
  required double cornerRadius,
}) {
  return showLauncherDialog<ThemePaletteSelection>(
    context: context,
    builder: (_) => ThemeColorPickerDialog(
      initialAccent: initialAccent,
      initialSurfaceBase: initialSurfaceBase,
      initialSurfaceCard: initialSurfaceCard,
      surfaceColor: surfaceColor,
      cornerRadius: cornerRadius,
    ),
  );
}

String colorToHex(Color color) {
  final value = color.toARGB32() & 0xFFFFFF;
  return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

Color? parseHexColor(String input) {
  var hex = input.trim().replaceAll('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final value = int.tryParse(hex, radix: 16);
  if (value == null) return null;
  return Color(value);
}

enum _ThemeColorRole { accent, surfaceBase, surfaceCard }

class ThemeColorPickerDialog extends StatefulWidget {
  const ThemeColorPickerDialog({
    super.key,
    required this.initialAccent,
    required this.initialSurfaceBase,
    required this.initialSurfaceCard,
    required this.surfaceColor,
    required this.cornerRadius,
  });

  final Color initialAccent;
  final Color initialSurfaceBase;
  final Color initialSurfaceCard;
  final Color surfaceColor;
  final double cornerRadius;

  @override
  State<ThemeColorPickerDialog> createState() => _ThemeColorPickerDialogState();
}

class _ThemeColorPickerDialogState extends State<ThemeColorPickerDialog> {
  late Color _accent;
  late Color _surfaceBase;
  late Color _surfaceCard;
  late HSVColor _hsv;
  late final TextEditingController _hexCtrl;
  _ThemeColorRole _role = _ThemeColorRole.accent;
  bool _surfacesCustomized = false;

  @override
  void initState() {
    super.initState();
    _accent = widget.initialAccent.withValues(alpha: 1);
    _surfaceBase = widget.initialSurfaceBase.withValues(alpha: 1);
    _surfaceCard = widget.initialSurfaceCard.withValues(alpha: 1);
    _hsv = HSVColor.fromColor(_accent);
    final generated = LauncherTheme.fromAccent(_accent);
    _surfacesCustomized = colorToHex(_surfaceBase) != colorToHex(generated.surfaceBase) ||
        colorToHex(_surfaceCard) != colorToHex(generated.surfaceCard);
    _hexCtrl = TextEditingController(text: colorToHex(_currentColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  Color get _currentColor {
    switch (_role) {
      case _ThemeColorRole.accent:
        return _accent;
      case _ThemeColorRole.surfaceBase:
        return _surfaceBase;
      case _ThemeColorRole.surfaceCard:
        return _surfaceCard;
    }
  }

  Color _normalizeRoleColor(_ThemeColorRole role, Color color) {
    final opaque = color.withValues(alpha: 1);
    final hsv = HSVColor.fromColor(opaque);
    switch (role) {
      case _ThemeColorRole.accent:
        return hsv.value < 0.52 ? hsv.withValue(0.58).toColor() : opaque;
      case _ThemeColorRole.surfaceBase:
        return hsv
            .withSaturation(hsv.saturation.clamp(0.0, 0.78))
            .withValue(hsv.value.clamp(0.05, 0.24))
            .toColor();
      case _ThemeColorRole.surfaceCard:
        return hsv
            .withSaturation(hsv.saturation.clamp(0.0, 0.72))
            .withValue(hsv.value.clamp(0.08, 0.34))
            .toColor();
    }
  }

  void _syncHex() {
    final hex = colorToHex(_currentColor);
    if (_hexCtrl.text.toUpperCase() != hex) {
      _hexCtrl.value = TextEditingValue(
        text: hex,
        selection: TextSelection.collapsed(offset: hex.length),
      );
    }
  }

  void _selectRole(_ThemeColorRole role) {
    setState(() {
      _role = role;
      _hsv = HSVColor.fromColor(_currentColor);
    });
    _syncHex();
  }

  void _applyRoleColor(Color color, {bool syncHex = true}) {
    final normalized = _normalizeRoleColor(_role, color);
    setState(() {
      switch (_role) {
        case _ThemeColorRole.accent:
          _accent = normalized;
          if (!_surfacesCustomized) {
            final generated = LauncherTheme.fromAccent(_accent);
            _surfaceBase = generated.surfaceBase;
            _surfaceCard = generated.surfaceCard;
          }
        case _ThemeColorRole.surfaceBase:
          _surfaceBase = normalized;
          _surfacesCustomized = true;
        case _ThemeColorRole.surfaceCard:
          _surfaceCard = normalized;
          _surfacesCustomized = true;
      }
      _hsv = HSVColor.fromColor(_currentColor);
    });
    if (syncHex) _syncHex();
  }

  void _setHsv(HSVColor next) {
    _applyRoleColor(next.withAlpha(1).toColor());
  }

  void _applyHex(String raw) {
    final parsed = parseHexColor(raw);
    if (parsed == null) return;
    _applyRoleColor(parsed, syncHex: false);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxWidth = (media.size.width - 32).clamp(320.0, 760.0);
    final availableHeight = media.size.height - media.padding.vertical - 24;
    final dialogHeight = availableHeight.clamp(280.0, 480.0);
    final preview = LauncherTheme(
      accent: _accent,
      accentDeep: LauncherTheme.fromAccent(_accent).accentDeep,
      surfaceBase: _surfaceBase,
      surfaceCard: _surfaceCard,
    );

    return Dialog(
      backgroundColor: widget.surfaceColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      child: SizedBox(
        width: maxWidth,
        height: dialogHeight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '色盘自定义主题',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '先选要改的颜色，再拖动色相条和色盘。背景与卡片会保持深色，保证文字清晰。',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _RoleChip(
                    key: const ValueKey('theme-role-accent'),
                    label: '强调色',
                    color: preview.accent,
                    selected: _role == _ThemeColorRole.accent,
                    onTap: () => _selectRole(_ThemeColorRole.accent),
                  ),
                  _RoleChip(
                    key: const ValueKey('theme-role-surface-base'),
                    label: '背景色',
                    color: preview.surfaceBase,
                    selected: _role == _ThemeColorRole.surfaceBase,
                    onTap: () => _selectRole(_ThemeColorRole.surfaceBase),
                  ),
                  _RoleChip(
                    key: const ValueKey('theme-role-surface-card'),
                    label: '卡片色',
                    color: preview.surfaceCard,
                    selected: _role == _ThemeColorRole.surfaceCard,
                    onTap: () => _selectRole(_ThemeColorRole.surfaceCard),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '色相',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
              ),
              const SizedBox(height: 6),
              _HueSlider(
                hue: _hsv.hue,
                onChanged: (hue) => _setHsv(_hsv.withHue(hue)),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _SatValPanel(
                        hsv: _hsv,
                        onChanged: _setHsv,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 196,
                      child: SingleChildScrollView(
                        child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: _currentColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('theme-color-hex'),
                                  controller: _hexCtrl,
                                  style: const TextStyle(color: Colors.white, fontSize: 13, letterSpacing: 0.4),
                                  textCapitalization: TextCapitalization.characters,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: '颜色值',
                                    labelStyle: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
                                    hintText: '#38BDF8',
                                    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
                                    filled: true,
                                    fillColor: Colors.white.withValues(alpha: 0.08),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                  onChanged: _applyHex,
                                  onSubmitted: (value) {
                                    final parsed = parseHexColor(value);
                                    if (parsed != null) {
                                      _applyRoleColor(parsed);
                                    } else {
                                      _syncHex();
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _PreviewSwatch(label: '强调色', color: preview.accent),
                          const SizedBox(height: 6),
                          _PreviewSwatch(label: '背景', color: preview.surfaceBase),
                          const SizedBox(height: 6),
                          _PreviewSwatch(label: '卡片', color: preview.surfaceCard),
                        ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(
                      ThemePaletteSelection(
                        accent: _accent,
                        surfaceBase: _surfaceBase,
                        surfaceCard: _surfaceCard,
                      ),
                    ),
                    child: const Text('应用配色'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.28) : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? Colors.white.withValues(alpha: 0.7) : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
            ),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
          ],
        ),
      ),
    );
  }
}

class _PreviewSwatch extends StatelessWidget {
  const _PreviewSwatch({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 18,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
        ),
      ],
    );
  }
}

class _SatValPanel extends StatelessWidget {
  const _SatValPanel({super.key, required this.hsv, required this.onChanged});

  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  void _update(Offset local, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final saturation = (local.dx / size.width).clamp(0.0, 1.0);
    final value = (1 - local.dy / size.height).clamp(0.0, 1.0);
    onChanged(hsv.withSaturation(saturation).withValue(value));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          key: const ValueKey('theme-color-sv-panel'),
          onPanDown: (details) => _update(details.localPosition, size),
          onPanUpdate: (details) => _update(details.localPosition, size),
          child: CustomPaint(
            size: size,
            painter: _SatValPainter(hsv: hsv),
          ),
        );
      },
    );
  }
}

class _SatValPainter extends CustomPainter {
  const _SatValPainter({required this.hsv});

  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(12));
    canvas.save();
    canvas.clipRRect(rrect);

    canvas.drawRect(
      rect,
      Paint()..color = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor(),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Colors.white, Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Colors.black],
        ).createShader(rect),
    );
    canvas.restore();

    final thumb = Offset(hsv.saturation * size.width, (1 - hsv.value) * size.height);
    canvas.drawCircle(
      thumb,
      9,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
    canvas.drawCircle(thumb, 6.5, Paint()..color = hsv.toColor());
  }

  @override
  bool shouldRepaint(covariant _SatValPainter oldDelegate) => oldDelegate.hsv != hsv;
}

class _HueSlider extends StatelessWidget {
  const _HueSlider({super.key, required this.hue, required this.onChanged});

  final double hue;
  final ValueChanged<double> onChanged;

  void _update(Offset local, double width) {
    if (width <= 0) return;
    onChanged(((local.dx / width) * 360).clamp(0.0, 360.0));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          key: const ValueKey('theme-color-hue-slider'),
          onPanDown: (details) => _update(details.localPosition, width),
          onPanUpdate: (details) => _update(details.localPosition, width),
          child: CustomPaint(
            size: Size(width, 28),
            painter: _HueSliderPainter(hue: hue),
          ),
        );
      },
    );
  }
}

class _HueSliderPainter extends CustomPainter {
  const _HueSliderPainter({required this.hue});

  final double hue;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    final colors = List<Color>.generate(
      7,
      (i) => HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
    );
    canvas.drawRRect(
      rrect,
      Paint()..shader = LinearGradient(colors: colors).createShader(rect),
    );

    final x = (hue / 360) * size.width;
    final thumb = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(x, size.height / 2), width: 10, height: size.height + 4),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      thumb,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(covariant _HueSliderPainter oldDelegate) => oldDelegate.hue != hue;
}

class TurntableColorSelection {
  const TurntableColorSelection({
    required this.discColor,
    required this.baseColor,
  });

  final Color discColor;
  final Color baseColor;
}

Future<TurntableColorSelection?> showTurntableColorPickerDialog({
  required BuildContext context,
  required Color initialDiscColor,
  required Color initialBaseColor,
  required Color accent,
  required Color surfaceColor,
  required double cornerRadius,
}) {
  return showLauncherDialog<TurntableColorSelection>(
    context: context,
    builder: (_) => TurntableColorPickerDialog(
      initialDiscColor: initialDiscColor,
      initialBaseColor: initialBaseColor,
      accent: accent,
      surfaceColor: surfaceColor,
      cornerRadius: cornerRadius,
    ),
  );
}

enum _TurntableColorRole { disc, base }

class TurntableColorPickerDialog extends StatefulWidget {
  const TurntableColorPickerDialog({
    super.key,
    required this.initialDiscColor,
    required this.initialBaseColor,
    required this.accent,
    required this.surfaceColor,
    required this.cornerRadius,
  });

  final Color initialDiscColor;
  final Color initialBaseColor;
  final Color accent;
  final Color surfaceColor;
  final double cornerRadius;

  @override
  State<TurntableColorPickerDialog> createState() => _TurntableColorPickerDialogState();
}

class _TurntableColorPickerDialogState extends State<TurntableColorPickerDialog> {
  late Color _discColor;
  late Color _baseColor;
  late HSVColor _hsv;
  late final TextEditingController _hexCtrl;
  _TurntableColorRole _role = _TurntableColorRole.disc;
  bool _baseCustomized = false;

  @override
  void initState() {
    super.initState();
    _discColor = widget.initialDiscColor.withValues(alpha: 1);
    _baseColor = widget.initialBaseColor.withValues(alpha: 1);
    _hsv = HSVColor.fromColor(_discColor);
    final derived = deriveTurntableBaseColor(_discColor);
    _baseCustomized = colorToHex(_baseColor) != colorToHex(derived);
    _hexCtrl = TextEditingController(text: colorToHex(_currentColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  Color get _currentColor => _role == _TurntableColorRole.disc ? _discColor : _baseColor;

  void _syncHex() {
    final hex = colorToHex(_currentColor);
    if (_hexCtrl.text.toUpperCase() != hex) {
      _hexCtrl.value = TextEditingValue(
        text: hex,
        selection: TextSelection.collapsed(offset: hex.length),
      );
    }
  }

  void _selectRole(_TurntableColorRole role) {
    setState(() {
      _role = role;
      _hsv = HSVColor.fromColor(_currentColor);
    });
    _syncHex();
  }

  void _applyRoleColor(Color color, {bool syncHex = true}) {
    final opaque = color.withValues(alpha: 1);
    setState(() {
      if (_role == _TurntableColorRole.disc) {
        _discColor = opaque;
        if (!_baseCustomized) {
          _baseColor = deriveTurntableBaseColor(_discColor);
        }
      } else {
        _baseColor = opaque;
        _baseCustomized = true;
      }
      _hsv = HSVColor.fromColor(_currentColor);
    });
    if (syncHex) _syncHex();
  }

  void _setHsv(HSVColor next) {
    _applyRoleColor(next.withAlpha(1).toColor());
  }

  void _applyHex(String raw) {
    final parsed = parseHexColor(raw);
    if (parsed == null) return;
    _applyRoleColor(parsed, syncHex: false);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxWidth = (media.size.width - 32).clamp(320.0, 760.0);
    final availableHeight = media.size.height - media.padding.vertical - 24;
    final dialogHeight = availableHeight.clamp(280.0, 480.0);

    return Dialog(
      backgroundColor: widget.surfaceColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      child: SizedBox(
        width: maxWidth,
        height: dialogHeight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '色盘自定义唱片颜色',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '可分别调整唱片盘面与唱机底座颜色，调整盘面时会自动生成协调底座。',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _RoleChip(
                    key: const ValueKey('turntable-role-disc'),
                    label: '唱片盘面',
                    color: _discColor,
                    selected: _role == _TurntableColorRole.disc,
                    onTap: () => _selectRole(_TurntableColorRole.disc),
                  ),
                  _RoleChip(
                    key: const ValueKey('turntable-role-base'),
                    label: '唱机底座',
                    color: _baseColor,
                    selected: _role == _TurntableColorRole.base,
                    onTap: () => _selectRole(_TurntableColorRole.base),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '色相',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
              ),
              const SizedBox(height: 6),
              _HueSlider(
                key: const ValueKey('turntable-color-hue-slider'),
                hue: _hsv.hue,
                onChanged: (hue) => _setHsv(_hsv.withHue(hue)),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _SatValPanel(
                        key: const ValueKey('turntable-color-sv-panel'),
                        hsv: _hsv,
                        onChanged: _setHsv,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 196,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: _currentColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.28),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    key: const ValueKey('turntable-color-hex'),
                                    controller: _hexCtrl,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      letterSpacing: 0.4,
                                    ),
                                    textCapitalization: TextCapitalization.characters,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      labelText: '颜色值',
                                      labelStyle: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.6),
                                        fontSize: 12,
                                      ),
                                      hintText: '#F1F4F8',
                                      hintStyle: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.35),
                                      ),
                                      filled: true,
                                      fillColor: Colors.white.withValues(alpha: 0.08),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                    onChanged: _applyHex,
                                    onSubmitted: (value) {
                                      final parsed = parseHexColor(value);
                                      if (parsed != null) {
                                        _applyRoleColor(parsed);
                                      } else {
                                        _syncHex();
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Center(
                              child: SizedBox(
                                width: 96,
                                height: 96,
                                child: VinylTurntableCover(
                                  accent: widget.accent,
                                  isPlaying: false,
                                  isVisible: false,
                                  cornerRadius: 12,
                                  discColor: _discColor,
                                  baseColor: _baseColor,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            _PreviewSwatch(label: '唱片盘面', color: _discColor),
                            const SizedBox(height: 4),
                            _PreviewSwatch(label: '唱机底座', color: _baseColor),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(
                      TurntableColorSelection(
                        discColor: _discColor,
                        baseColor: _baseColor,
                      ),
                    ),
                    child: const Text('应用配色'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SpectrumColorSelection {
  const SpectrumColorSelection({
    required this.mode,
    required this.primaryColor,
    required this.secondaryColor,
  });

  final SpectrumColorMode mode;
  final Color primaryColor;
  final Color secondaryColor;
}

Future<SpectrumColorSelection?> showSpectrumColorPickerDialog({
  required BuildContext context,
  required SpectrumColorMode initialMode,
  required Color initialPrimaryColor,
  required Color initialSecondaryColor,
  required Color surfaceColor,
  required double cornerRadius,
}) {
  return showLauncherDialog<SpectrumColorSelection>(
    context: context,
    builder: (_) => SpectrumColorPickerDialog(
      initialMode: initialMode,
      initialPrimaryColor: initialPrimaryColor,
      initialSecondaryColor: initialSecondaryColor,
      surfaceColor: surfaceColor,
      cornerRadius: cornerRadius,
    ),
  );
}

enum _SpectrumColorRole { primary, secondary }

class SpectrumColorPickerDialog extends StatefulWidget {
  const SpectrumColorPickerDialog({
    super.key,
    required this.initialMode,
    required this.initialPrimaryColor,
    required this.initialSecondaryColor,
    required this.surfaceColor,
    required this.cornerRadius,
  });

  final SpectrumColorMode initialMode;
  final Color initialPrimaryColor;
  final Color initialSecondaryColor;
  final Color surfaceColor;
  final double cornerRadius;

  @override
  State<SpectrumColorPickerDialog> createState() => _SpectrumColorPickerDialogState();
}

class _SpectrumColorPickerDialogState extends State<SpectrumColorPickerDialog> {
  late SpectrumColorMode _mode;
  late Color _primaryColor;
  late Color _secondaryColor;
  late HSVColor _hsv;
  late final TextEditingController _hexCtrl;
  _SpectrumColorRole _role = _SpectrumColorRole.primary;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _primaryColor = widget.initialPrimaryColor.withValues(alpha: 1);
    _secondaryColor = widget.initialSecondaryColor.withValues(alpha: 1);
    _hsv = HSVColor.fromColor(_currentColor);
    _hexCtrl = TextEditingController(text: colorToHex(_currentColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  Color get _currentColor =>
      _role == _SpectrumColorRole.primary ? _primaryColor : _secondaryColor;

  void _syncHex() {
    final hex = colorToHex(_currentColor);
    if (_hexCtrl.text.toUpperCase() != hex) {
      _hexCtrl.value = TextEditingValue(
        text: hex,
        selection: TextSelection.collapsed(offset: hex.length),
      );
    }
  }

  void _selectMode(SpectrumColorMode mode) {
    setState(() {
      _mode = mode;
      if (_mode == SpectrumColorMode.solid) {
        _role = _SpectrumColorRole.primary;
        _hsv = HSVColor.fromColor(_primaryColor);
      }
    });
    _syncHex();
  }

  void _selectRole(_SpectrumColorRole role) {
    setState(() {
      _role = role;
      _hsv = HSVColor.fromColor(_currentColor);
    });
    _syncHex();
  }

  void _applyRoleColor(Color color, {bool syncHex = true}) {
    final opaque = color.withValues(alpha: 1);
    setState(() {
      if (_role == _SpectrumColorRole.primary) {
        _primaryColor = opaque;
        if (_mode == SpectrumColorMode.solid) {
          _secondaryColor = opaque;
        }
      } else {
        _secondaryColor = opaque;
      }
      _hsv = HSVColor.fromColor(_currentColor);
    });
    if (syncHex) _syncHex();
  }

  void _setHsv(HSVColor next) {
    _applyRoleColor(next.withAlpha(1).toColor());
  }

  void _applyHex(String raw) {
    final parsed = parseHexColor(raw);
    if (parsed == null) return;
    _applyRoleColor(parsed, syncHex: false);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxWidth = (media.size.width - 32).clamp(320.0, 760.0);
    final availableHeight = media.size.height - media.padding.vertical - 24;
    final dialogHeight = availableHeight.clamp(280.0, 480.0);

    return Dialog(
      backgroundColor: widget.surfaceColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      child: SizedBox(
        width: maxWidth,
        height: dialogHeight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '色盘自定义频谱颜色',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '可切换纯色或渐变色。渐变模式下可分别调整底部起始色与顶部结束色。',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _RoleChip(
                    key: const ValueKey('spectrum-mode-solid'),
                    label: '纯色',
                    color: _primaryColor,
                    selected: _mode == SpectrumColorMode.solid,
                    onTap: () => _selectMode(SpectrumColorMode.solid),
                  ),
                  _RoleChip(
                    key: const ValueKey('spectrum-mode-gradient'),
                    label: '渐变色',
                    color: _secondaryColor,
                    selected: _mode == SpectrumColorMode.gradient,
                    onTap: () => _selectMode(SpectrumColorMode.gradient),
                  ),
                  if (_mode == SpectrumColorMode.gradient) ...[
                    _RoleChip(
                      key: const ValueKey('spectrum-role-primary'),
                      label: '起始色',
                      color: _primaryColor,
                      selected: _role == _SpectrumColorRole.primary,
                      onTap: () => _selectRole(_SpectrumColorRole.primary),
                    ),
                    _RoleChip(
                      key: const ValueKey('spectrum-role-secondary'),
                      label: '结束色',
                      color: _secondaryColor,
                      selected: _role == _SpectrumColorRole.secondary,
                      onTap: () => _selectRole(_SpectrumColorRole.secondary),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '色相',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
              ),
              const SizedBox(height: 6),
              _HueSlider(
                key: const ValueKey('spectrum-color-hue-slider'),
                hue: _hsv.hue,
                onChanged: (hue) => _setHsv(_hsv.withHue(hue)),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _SatValPanel(
                        key: const ValueKey('spectrum-color-sv-panel'),
                        hsv: _hsv,
                        onChanged: _setHsv,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 196,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: _currentColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.28),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    key: const ValueKey('spectrum-color-hex'),
                                    controller: _hexCtrl,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      letterSpacing: 0.4,
                                    ),
                                    textCapitalization: TextCapitalization.characters,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      labelText: '颜色值',
                                      labelStyle: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.6),
                                        fontSize: 12,
                                      ),
                                      hintText: '#38BDF8',
                                      hintStyle: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.35),
                                      ),
                                      filled: true,
                                      fillColor: Colors.white.withValues(alpha: 0.08),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                    onChanged: _applyHex,
                                    onSubmitted: (value) {
                                      final parsed = parseHexColor(value);
                                      if (parsed != null) {
                                        _applyRoleColor(parsed);
                                      } else {
                                        _syncHex();
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              height: 56,
                              padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.28),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: MusicSpectrumBar(
                                isPlaying: true,
                                isVisible: true,
                                colorMode: _mode,
                                primaryColor: _primaryColor,
                                secondaryColor: _mode == SpectrumColorMode.solid
                                    ? _primaryColor
                                    : _secondaryColor,
                                performanceTier: PerformanceTier.medium,
                                height: 42,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _PreviewSwatch(label: '起始色 / 纯色', color: _primaryColor),
                            const SizedBox(height: 4),
                            _PreviewSwatch(
                              label: '结束色',
                              color: _mode == SpectrumColorMode.solid
                                  ? _primaryColor
                                  : _secondaryColor,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(
                      SpectrumColorSelection(
                        mode: _mode,
                        primaryColor: _primaryColor,
                        secondaryColor: _mode == SpectrumColorMode.solid
                            ? _primaryColor
                            : _secondaryColor,
                      ),
                    ),
                    child: const Text('应用配色'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
