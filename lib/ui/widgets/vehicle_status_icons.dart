import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

const Color kVehicleStatusDisabled = Color(0x47FFFFFF);
const Color kVehicleStatusOk = Color(0xFF34D399);
const Color kVehicleStatusAlert = Color(0xFFEF4444);

/// 车机状态图标：安全带、内外循环、A/C、SYNC、吹风、手刹。默认灰色禁用态。
class VehicleStatusIcon extends StatelessWidget {
  const VehicleStatusIcon({
    super.key,
    required this.kind,
    required this.color,
    this.size = 20,
  });

  final VehicleStatusIconKind kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return switch (kind) {
      VehicleStatusIconKind.seatbelt => Image.asset(
          // Material Symbols 目前没有安全带图标，沿用用户提供的安全带图。
          'assets/icons/vehicle_seatbelt.png',
          height: size,
          fit: BoxFit.contain,
          color: color,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
        ),
      VehicleStatusIconKind.recirc => _symbolIcon(Symbols.car_fan_recirculate_2),
      VehicleStatusIconKind.ac => _symbolIcon(Symbols.ac_unit),
      VehicleStatusIconKind.sync => _symbolIcon(Symbols.sync),
      VehicleStatusIconKind.airInfo => _symbolIcon(Symbols.car_defrost_mid_right),
      VehicleStatusIconKind.handbrake => _symbolIcon(Symbols.back_hand),
    };
  }

  Widget _symbolIcon(IconData icon) {
    return Icon(
      icon,
      size: size,
      color: color,
      fill: 0,
      weight: 400,
      grade: 0,
      opticalSize: 24,
    );
  }
}

enum VehicleStatusIconKind { seatbelt, recirc, ac, sync, airInfo, handbrake }

Color seatbeltIconColor(bool? buckled) {
  if (buckled == true) return kVehicleStatusOk;
  if (buckled == false) return kVehicleStatusAlert;
  return kVehicleStatusDisabled;
}

Color recircIconColor(bool? recircOn) {
  return recircOn == true ? kVehicleStatusOk : kVehicleStatusDisabled;
}

Color acIconColor(bool? acOn) {
  return acOn == true ? kVehicleStatusOk : kVehicleStatusDisabled;
}

Color syncIconColor(bool? syncOn) {
  return syncOn == true ? kVehicleStatusOk : kVehicleStatusDisabled;
}

Color airInfoIconColor(bool? airInfoOn) {
  return airInfoOn == true ? kVehicleStatusOk : kVehicleStatusDisabled;
}

Color handbrakeIconColor(bool? engaged) {
  return engaged == true ? kVehicleStatusOk : kVehicleStatusDisabled;
}

String formatAcTempLabel(String? left, String? right) {
  String one(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty || value == '--' || value == '-.--') return '--';
    if (value == 'High' || value == 'Low') return value;
    final number = double.tryParse(value);
    if (number == null) return value;
    return number == number.roundToDouble()
        ? '${number.round()}°'
        : '${number.toStringAsFixed(1)}°';
  }

  final leftLabel = one(left);
  final rightLabel = one(right);
  if (leftLabel == '--' && rightLabel == '--') return '--°';
  if (rightLabel == '--' || leftLabel == rightLabel) {
    return leftLabel == '--' ? rightLabel : leftLabel;
  }
  if (leftLabel == '--') return rightLabel;
  return '$leftLabel/$rightLabel';
}
