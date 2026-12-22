import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class CityPreset {
  const CityPreset(this.name, this.province, this.lat, this.lon);

  final String name;
  final String province;
  final double lat;
  final double lon;
}

class WeatherSnapshot {
  const WeatherSnapshot({
    required this.cityName,
    required this.temperatureC,
    required this.apparentTempC,
    required this.humidityPercent,
    required this.windSpeedKmh,
    required this.weatherCode,
    required this.updatedAt,
    this.isCached = false,
  });

  final String cityName;
  final double temperatureC;
  final double apparentTempC;
  final int humidityPercent;
  final double windSpeedKmh;
  final int weatherCode;
  final DateTime updatedAt;
  final bool isCached;

  double displayTemp(bool fahrenheit) =>
      fahrenheit ? (temperatureC * 9 / 5 + 32) : temperatureC;

  double displayApparentTemp(bool fahrenheit) =>
      fahrenheit ? (apparentTempC * 9 / 5 + 32) : apparentTempC;

  String get conditionText => describeWmoCode(weatherCode);

  IconData get conditionIcon => iconForWmoCode(weatherCode);

  Map<String, dynamic> toJson() => {
        'cityName': cityName,
        'temperatureC': temperatureC,
        'apparentTempC': apparentTempC,
        'humidityPercent': humidityPercent,
        'windSpeedKmh': windSpeedKmh,
        'weatherCode': weatherCode,
        'updatedAt': updatedAt.toIso8601String(),
      };

  static WeatherSnapshot? fromJson(Map<String, dynamic> map, {bool cached = false}) {
    try {
      return WeatherSnapshot(
        cityName: map['cityName'] as String? ?? '未知城市',
        temperatureC: (map['temperatureC'] as num).toDouble(),
        apparentTempC: (map['apparentTempC'] as num?)?.toDouble() ??
            (map['temperatureC'] as num).toDouble(),
        humidityPercent: (map['humidityPercent'] as num?)?.toInt() ?? 50,
        windSpeedKmh: (map['windSpeedKmh'] as num?)?.toDouble() ?? 0.0,
        weatherCode: (map['weatherCode'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? '') ?? DateTime.now(),
        isCached: cached,
      );
    } catch (_) {
      return null;
    }
  }

  static String describeWmoCode(int code) {
    if (code == 0) return '晴';
    if (code == 1 || code == 2) return '多云';
    if (code == 3) return '阴';
    if (code == 45 || code == 48) return '雾';
    if (code >= 51 && code <= 57) return '毛毛雨';
    if (code >= 61 && code <= 65) return code == 65 ? '大雨' : '小到中雨';
    if (code == 66 || code == 67) return '冻雨';
    if (code >= 71 && code <= 77) return '降雪';
    if (code >= 80 && code <= 82) return '阵雨';
    if (code == 85 || code == 86) return '阵雪';
    if (code >= 95) return '雷阵雨';
    return '多云';
  }

  static IconData iconForWmoCode(int code) {
    if (code == 0) return Icons.wb_sunny_rounded;
    if (code == 1 || code == 2) return Icons.wb_cloudy_rounded;
    if (code == 3) return Icons.cloud_rounded;
    if (code == 45 || code == 48) return Icons.foggy;
    if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) {
      return Icons.grain_rounded;
    }
    if ((code >= 71 && code <= 77) || code == 85 || code == 86) {
      return Icons.ac_unit_rounded;
    }
    if (code >= 95) return Icons.thunderstorm_rounded;
    return Icons.wb_cloudy_rounded;
  }
}

class WeatherService {
  WeatherService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _kCachedWeatherKey = 'cached_weather_json_v1';

  static const List<CityPreset> builtinCities = [
    CityPreset('北京', '直辖市', 39.9042, 116.4074),
    CityPreset('上海', '直辖市', 31.2304, 121.4737),
    CityPreset('广州', '广东', 23.1291, 113.2644),
    CityPreset('深圳', '广东', 22.5431, 114.0579),
    CityPreset('杭州', '浙江', 30.2741, 120.1551),
    CityPreset('成都', '四川', 30.5728, 104.0668),
    CityPreset('重庆', '直辖市', 29.5630, 106.5516),
    CityPreset('武汉', '湖北', 30.5928, 114.3055),
    CityPreset('南京', '江苏', 32.0603, 118.7969),
    CityPreset('西安', '陕西', 34.3416, 108.9398),
    CityPreset('天津', '直辖市', 39.0842, 117.2010),
    CityPreset('苏州', '江苏', 31.2989, 120.5853),
    CityPreset('郑州', '河南', 34.7466, 113.6253),
    CityPreset('长沙', '湖南', 28.2282, 112.9388),
    CityPreset('沈阳', '辽宁', 41.8057, 123.4315),
    CityPreset('青岛', '山东', 36.0671, 120.3826),
    CityPreset('济南', '山东', 36.6512, 117.1201),
    CityPreset('大连', '辽宁', 38.9140, 121.6147),
    CityPreset('宁波', '浙江', 29.8683, 121.5440),
    CityPreset('厦门', '福建', 24.4798, 118.0894),
    CityPreset('福州', '福建', 26.0745, 119.2965),
    CityPreset('合肥', '安徽', 31.8206, 117.2272),
    CityPreset('哈尔滨', '黑龙江', 45.8038, 126.5349),
    CityPreset('长春', '吉林', 43.8171, 125.3235),
    CityPreset('石家庄', '河北', 38.0428, 114.5149),
    CityPreset('太原', '山西', 37.8706, 112.5489),
    CityPreset('南昌', '江西', 28.6829, 115.8582),
    CityPreset('南宁', '广西', 22.8170, 108.3665),
    CityPreset('昆明', '云南', 24.8801, 102.8329),
    CityPreset('贵阳', '贵州', 26.6470, 106.6302),
    CityPreset('兰州', '甘肃', 36.0611, 103.8343),
    CityPreset('乌鲁木齐', '新疆', 43.8256, 87.6168),
    CityPreset('海口', '海南', 20.0440, 110.1999),
    CityPreset('三亚', '海南', 18.2528, 109.5120),
    CityPreset('佛山', '广东', 23.0215, 113.1214),
    CityPreset('东莞', '广东', 23.0205, 113.7518),
    CityPreset('无锡', '江苏', 31.4912, 120.3119),
    CityPreset('温州', '浙江', 27.9938, 120.6994),
  ];

  static List<CityPreset> filterLocalCities(String query) {
    final q = query.trim();
    if (q.isEmpty) return builtinCities;
    return builtinCities
        .where((c) => c.name.contains(q) || c.province.contains(q))
        .toList();
  }

  Future<List<CityPreset>> searchCities(String query) async {
    final local = filterLocalCities(query);
    if (local.isNotEmpty || query.trim().length < 2) {
      return local;
    }
    try {
      final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': query.trim(),
        'count': '8',
        'language': 'zh',
        'format': 'json',
      });
      final resp = await _client.get(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return local;
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final results = body['results'] as List<dynamic>? ?? const [];
      return results.map((item) {
        final m = item as Map<String, dynamic>;
        return CityPreset(
          m['name'] as String? ?? query,
          (m['admin1'] as String?) ?? (m['country'] as String?) ?? '',
          (m['latitude'] as num).toDouble(),
          (m['longitude'] as num).toDouble(),
        );
      }).toList();
    } catch (_) {
      return local;
    }
  }

  Future<WeatherSnapshot?> loadCachedWeather() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kCachedWeatherKey);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return WeatherSnapshot.fromJson(map, cached: true);
    } catch (_) {
      return null;
    }
  }

  Future<WeatherSnapshot?> fetchWeather({
    required String cityName,
    required double lat,
    required double lon,
  }) async {
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': lat.toStringAsFixed(4),
        'longitude': lon.toStringAsFixed(4),
        'current':
            'temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m',
        'timezone': 'auto',
      });
      final resp = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final current = body['current'] as Map<String, dynamic>?;
      if (current == null) return null;

      final snapshot = WeatherSnapshot(
        cityName: cityName,
        temperatureC: (current['temperature_2m'] as num).toDouble(),
        apparentTempC: (current['apparent_temperature'] as num?)?.toDouble() ??
            (current['temperature_2m'] as num).toDouble(),
        humidityPercent: (current['relative_humidity_2m'] as num?)?.toInt() ?? 50,
        windSpeedKmh: (current['wind_speed_10m'] as num?)?.toDouble() ?? 0.0,
        weatherCode: (current['weather_code'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.now(),
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kCachedWeatherKey, jsonEncode(snapshot.toJson()));
      return snapshot;
    } catch (_) {
      return null;
    }
  }
}
