import 'dart:async';

import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

/// 主页右下角横条形车辆信息卡片：左侧展示实时车速与当前挡位，右侧展示车门状态与基础车辆指标。
/// 所有展示项均受桌面设置中对应开关控制。
class HomeVehicleCard extends StatefulWidget {
  const HomeVehicleCard({
    super.key,
    required this.settings,
    required this.isVisible,
  });

  final LauncherSettingsController settings;
  final bool isVisible;

  @override
  State<HomeVehicleCard> createState() => _HomeVehicleCardState();
}

class _HomeVehicleCardState extends State<HomeVehicleCard> with WidgetsBindingObserver {
  final VehicleBridge _vehicleBridge = VehicleBridge();
  StreamSubscription<VehicleSnapshot>? _vehicleSub;
  VehicleSnapshot _snapshot = VehicleSnapshot.empty();

  Timer? _deferredRefreshTimer;
  String _lastSyncedConfigSig = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.settings.addListener(_onSettingsChanged);
    _initVehicle();
  }

  void _onSettingsChanged() {
    _syncVehicleConfigIfNeeded();
  }

  Future<void> _syncVehicleConfigIfNeeded() async {
    final gps = widget.settings.gpsSpeedFallbackEnabled;
    final actions = widget.settings.customCanActions;
    final sig = '$gps|${actions.join(",")}';
    if (sig == _lastSyncedConfigSig) return;
    _lastSyncedConfigSig = sig;
    await _vehicleBridge.setGpsFallbackEnabled(gps);
    await _vehicleBridge.setCustomActions(actions);
  }

  Future<void> _initVehicle() async {
    await _syncVehicleConfigIfNeeded();
    if (widget.isVisible) {
      await _refreshSnapshot();
    }
    _vehicleSub = _vehicleBridge.snapshotStream.listen(
      (snap) {
        if (!mounted) return;
        if (!widget.isVisible) {
          _snapshot = snap;
          return;
        }
        setState(() => _snapshot = snap);
      },
      onError: (_) {},
    );
  }

  Future<void> _refreshSnapshot() async {
    final latest = await _vehicleBridge.getSnapshot();
    if (!mounted) return;
    if (!widget.isVisible) {
      _snapshot = latest;
      return;
    }
    setState(() => _snapshot = latest);
  }

  void _scheduleDeferredRefresh() {
    _deferredRefreshTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isVisible) return;
      _deferredRefreshTimer?.cancel();
      _deferredRefreshTimer = Timer(const Duration(milliseconds: 240), () {
        if (mounted && widget.isVisible) {
          _refreshSnapshot();
        }
      });
    });
  }

  @override
  void didUpdateWidget(covariant HomeVehicleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) {
      if (widget.isVisible) {
        _scheduleDeferredRefresh();
      } else {
        _deferredRefreshTimer?.cancel();
        _deferredRefreshTimer = null;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isVisible) {
      _refreshSnapshot();
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    _deferredRefreshTimer?.cancel();
    _vehicleSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final accent = settings.theme.accent;
    final radius = BorderRadius.circular(settings.cornerRadius);
    final innerRadius = (settings.cornerRadius - 6).clamp(6.0, 18.0);

    final showSpeed = settings.vehicleShowSpeed;
    final showGear = settings.vehicleShowGear;
    final showDoors = settings.vehicleShowDoors;
    final showVoltage = settings.vehicleShowVoltage;
    final showRpm = settings.vehicleShowRpm;
    final showTemp = settings.vehicleShowTemp;
    final showFuel = settings.vehicleShowFuelConsumption;
    final showMileage = settings.vehicleShowMileage;

    final speedText = _snapshot.speedKmh != null
        ? _snapshot.speedKmh!.round().toString()
        : '--';
    final sourceLabel = switch (_snapshot.speedSource) {
      'can' => 'CAN',
      'gps' => 'GPS',
      _ => '待机',
    };
    final gearLabel = _snapshot.effectiveGearLabel;
    final isReverse = _snapshot.isReverse || gearLabel == 'R';

    final openDoors = _snapshot.openDoorsList;
    final hasOpenDoor = openDoors.isNotEmpty;
    final doorStatusText = hasOpenDoor
        ? '未关：${openDoors.join(' · ')}'
        : _snapshot.hasDoorData
            ? '车门已全关'
            : (_snapshot.canConnected ? 'CAN 已连接' : '等待 CAN 信号');

    final doorColor = hasOpenDoor
        ? const Color(0xFFF59E0B)
        : (_snapshot.hasDoorData || _snapshot.canConnected
            ? const Color(0xFF34D399)
            : Colors.white.withValues(alpha: 0.65));

    final metricPills = <Widget>[
      if (showVoltage)
        _MetricPill(
          key: const ValueKey('home-vehicle-metric-voltage'),
          label: _snapshot.batteryVoltage != null
              ? '${_snapshot.batteryVoltage!.toStringAsFixed(1)}V'
              : '--V',
          radius: innerRadius,
        ),
      if (showRpm)
        _MetricPill(
          key: const ValueKey('home-vehicle-metric-rpm'),
          label: _snapshot.rpm != null ? '${_snapshot.rpm}rpm' : '--rpm',
          radius: innerRadius,
        ),
      if (showTemp)
        _MetricPill(
          key: const ValueKey('home-vehicle-metric-outdoor_temp'),
          label: _snapshot.outdoorTempC != null
              ? '${_snapshot.outdoorTempC!.toStringAsFixed(0)}°C'
              : '--°C',
          radius: innerRadius,
        ),
      if (showFuel)
        _MetricPill(
          key: const ValueKey('home-vehicle-metric-fuel_consumption'),
          label: _snapshot.fuelConsumption != null
              ? '${_snapshot.fuelConsumption!.toStringAsFixed(1)}L/100'
              : '--L/100',
          radius: innerRadius,
        ),
      if (showMileage)
        _MetricPill(
          key: const ValueKey('home-vehicle-metric-mileage'),
          label: _snapshot.mileageKm != null
              ? '${_snapshot.mileageKm!.round()}km'
              : '--km',
          radius: innerRadius,
        ),
    ];

    final hasLeft = showSpeed || showGear;
    final hasRight = showDoors || metricPills.isNotEmpty;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 468),
      child: Material(
        key: const ValueKey('home-vehicle-card'),
        color: settings.theme.surfaceCard.withValues(alpha: 0.72),
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: (!hasLeft && !hasRight)
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.visibility_off_outlined,
                      size: 15,
                      color: Colors.white.withValues(alpha: 0.65),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '已在设置中隐藏全部车辆显示项',
                      key: const ValueKey('home-vehicle-empty-hint'),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasLeft)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showSpeed)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  speedText,
                                  key: const ValueKey('home-vehicle-speed'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    height: 1.0,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    'km/h',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.68),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (showSpeed && showGear) const SizedBox(height: 4),
                          if (showSpeed || showGear)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showSpeed)
                                  Container(
                                    key: const ValueKey('home-vehicle-speed-source'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _snapshot.speedSource == 'none'
                                          ? Colors.white.withValues(alpha: 0.1)
                                          : accent.withValues(alpha: 0.24),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      sourceLabel,
                                      style: TextStyle(
                                        color: _snapshot.speedSource == 'none'
                                            ? Colors.white60
                                            : accent,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                if (showSpeed && showGear) const SizedBox(width: 6),
                                if (showGear)
                                  Container(
                                    key: const ValueKey('home-vehicle-gear'),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: showSpeed ? 7 : 10,
                                      vertical: showSpeed ? 1.5 : 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isReverse
                                          ? const Color(0xFFEF4444).withValues(alpha: 0.28)
                                          : Colors.white.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(
                                        showSpeed ? 6 : 8,
                                      ),
                                      border: Border.all(
                                        color: isReverse
                                            ? const Color(0xFFEF4444)
                                            : Colors.white.withValues(alpha: 0.18),
                                      ),
                                    ),
                                    child: Text(
                                      '挡位 $gearLabel',
                                      style: TextStyle(
                                        color: isReverse
                                            ? const Color(0xFFFCA5A5)
                                            : Colors.white,
                                        fontSize: showSpeed ? 10.5 : 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    if (hasLeft && hasRight)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        width: 1,
                        height: 40,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    if (hasRight)
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showDoors)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    hasOpenDoor
                                        ? Icons.warning_amber_rounded
                                        : Icons.directions_car_filled_rounded,
                                    size: 14,
                                    color: doorColor,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      doorStatusText,
                                      key: const ValueKey('home-vehicle-door-status'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: hasOpenDoor
                                            ? const Color(0xFFFCD34D)
                                            : Colors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            if (showDoors && metricPills.isNotEmpty)
                              const SizedBox(height: 6),
                            if (metricPills.isNotEmpty)
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: metricPills,
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    super.key,
    required this.label,
    required this.radius,
  });

  final String label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(radius.clamp(6.0, 10.0)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.86),
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
