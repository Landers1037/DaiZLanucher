import 'dart:async';

import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/vehicle_status_icons.dart';

/// 圆角横条形车辆信息卡片：可用于主页右下角或分屏桌面左侧时钟下方。
/// 所有展示项均受外部传入或主页设置的独立开关控制。
class HomeVehicleCard extends StatefulWidget {
  const HomeVehicleCard({
    super.key,
    required this.settings,
    required this.isVisible,
    this.keyPrefix = 'home-vehicle',
    this.isItemVisible,
    this.fillWidth = false,
    this.surfaceAlpha = 0.72,
  });

  final LauncherSettingsController settings;
  final bool isVisible;
  final String keyPrefix;
  final bool Function(VehicleCardItem item)? isItemVisible;
  final bool fillWidth;
  final double surfaceAlpha;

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
    final radius = BorderRadius.circular(settings.cornerRadius);
    final innerRadius = (settings.cornerRadius - 6).clamp(6.0, 18.0);
    final checkVisible = widget.isItemVisible ?? settings.isVehicleCardItemVisible;
    final prefix = widget.keyPrefix;

    final showSpeed = checkVisible(VehicleCardItem.speed);
    final showHandbrake = checkVisible(VehicleCardItem.handbrake);
    final showDoors = checkVisible(VehicleCardItem.doors);
    final showSeatbelt = checkVisible(VehicleCardItem.driverSeatbelt);
    final showAc = checkVisible(VehicleCardItem.acInfo);
    final showRpm = checkVisible(VehicleCardItem.rpm);
    final showFuel = checkVisible(VehicleCardItem.fuelConsumption);
    final showMileage = checkVisible(VehicleCardItem.mileage);

    final speedText = _snapshot.speedKmh != null
        ? _snapshot.speedKmh!.round().toString()
        : '--';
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

    final statusIcons = <Widget>[
      if (showSeatbelt)
        VehicleStatusIcon(
          key: ValueKey('$prefix-seatbelt'),
          kind: VehicleStatusIconKind.seatbelt,
          color: seatbeltIconColor(_snapshot.driverSeatbeltBuckled),
        ),
      if (showAc) ...[
        VehicleStatusIcon(
          key: ValueKey('$prefix-ac-recirc'),
          kind: VehicleStatusIconKind.recirc,
          color: recircIconColor(_snapshot.acRecircOn),
        ),
        VehicleStatusIcon(
          key: ValueKey('$prefix-ac'),
          kind: VehicleStatusIconKind.ac,
          color: acIconColor(_snapshot.acOn),
        ),
        VehicleStatusIcon(
          key: ValueKey('$prefix-ac-sync'),
          kind: VehicleStatusIconKind.sync,
          color: syncIconColor(_snapshot.acSyncOn),
        ),
        VehicleStatusIcon(
          key: ValueKey('$prefix-ac-air'),
          kind: VehicleStatusIconKind.airInfo,
          color: airInfoIconColor(_snapshot.acAirInfoOn),
        ),
      ],
    ];

    final metricPills = <Widget>[
      if (showAc)
        _MetricPill(
          key: ValueKey('$prefix-metric-ac_temp'),
          label: formatAcTempLabel(
            _snapshot.acLeftTempLabel,
            _snapshot.acRightTempLabel,
          ),
          radius: innerRadius,
        ),
      if (showAc)
        _MetricPill(
          key: ValueKey('$prefix-metric-ac_fan'),
          label: _snapshot.acFanLevel != null ? '${_snapshot.acFanLevel}档' : '--档',
          radius: innerRadius,
        ),
      if (showRpm)
        _MetricPill(
          key: ValueKey('$prefix-metric-rpm'),
          label: _snapshot.rpm != null ? '${_snapshot.rpm}rpm' : '--rpm',
          radius: innerRadius,
        ),
    ];

    final fuelLabel = _snapshot.fuelConsumption != null
        ? '${_snapshot.fuelConsumption!.toStringAsFixed(1)}L/100'
        : (_snapshot.fuelLevelPercent != null
            ? '油量${_snapshot.fuelLevelPercent}%'
            : '--L/100');
    final mileageLabel = _snapshot.mileageKm != null
        ? '${_snapshot.mileageKm!.round()}km'
        : '--km';

    final hasRight = showDoors || statusIcons.isNotEmpty || metricPills.isNotEmpty;
    final hasLeft = showSpeed || showHandbrake || showFuel || showMileage;

    final rightColumn = Column(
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
                  key: ValueKey('$prefix-door-status'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: hasOpenDoor ? const Color(0xFFFCD34D) : Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        if (showDoors && (statusIcons.isNotEmpty || metricPills.isNotEmpty))
          const SizedBox(height: 6),
        if (statusIcons.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: statusIcons,
          ),
        if (statusIcons.isNotEmpty && metricPills.isNotEmpty) const SizedBox(height: 6),
        if (metricPills.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: metricPills,
          ),
      ],
    );

    final cardContent = Material(
      key: ValueKey('$prefix-card'),
      color: settings.theme.surfaceCard.withValues(alpha: widget.surfaceAlpha),
      borderRadius: radius,
      child: Container(
        width: widget.fillWidth ? double.infinity : null,
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: (!hasLeft && !hasRight)
            ? Row(
                mainAxisSize: widget.fillWidth ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  Icon(
                    Icons.visibility_off_outlined,
                    size: 15,
                    color: Colors.white.withValues(alpha: 0.65),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '已在设置中隐藏全部车辆显示项',
                      key: ValueKey('$prefix-empty-hint'),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  mainAxisSize: widget.fillWidth ? MainAxisSize.max : MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
                                  key: ValueKey('$prefix-speed'),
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
                          if (showSpeed && showHandbrake) const SizedBox(height: 6),
                          if (showHandbrake)
                            VehicleStatusIcon(
                              key: ValueKey('$prefix-handbrake'),
                              kind: VehicleStatusIconKind.handbrake,
                              color: handbrakeIconColor(_snapshot.handbrakeEngaged),
                            ),
                          if ((showSpeed || showHandbrake) && (showFuel || showMileage))
                            const SizedBox(height: 6),
                          if (showFuel)
                            _MetricPill(
                              key: ValueKey('$prefix-metric-fuel_consumption'),
                              label: fuelLabel,
                              radius: innerRadius,
                            ),
                          if (showFuel && showMileage) const SizedBox(height: 4),
                          if (showMileage)
                            _MetricPill(
                              key: ValueKey('$prefix-metric-mileage'),
                              label: mileageLabel,
                              radius: innerRadius,
                            ),
                        ],
                      ),
                    if (hasLeft && hasRight)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        width: 1,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    if (hasRight)
                      widget.fillWidth
                          ? Expanded(child: rightColumn)
                          : Flexible(child: rightColumn),
                  ],
                ),
              ),
      ),
    );

    if (widget.fillWidth) return cardContent;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 468),
      child: cardContent,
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
