class CorridorWeatherModel {
  final double latitude;
  final double longitude;
  final double temperatureC;
  final double precipitationMm;
  final double rainMm;
  final double windSpeedKmh;
  final double? soilMoisture0To1;
  final DateTime fetchedAt;

  const CorridorWeatherModel({
    required this.latitude,
    required this.longitude,
    required this.temperatureC,
    required this.precipitationMm,
    required this.rainMm,
    required this.windSpeedKmh,
    required this.soilMoisture0To1,
    required this.fetchedAt,
  });

  factory CorridorWeatherModel.fromOpenMeteoJson({
    required Map<String, dynamic> json,
    required double lat,
    required double lon,
  }) {
    final current = (json['current'] as Map<String, dynamic>?) ?? {};
    final hourly = (json['hourly'] as Map<String, dynamic>?) ?? {};
    final soilList = hourly['soil_moisture_0_to_1cm'] as List<dynamic>?;

    double? latestSoil;
    if (soilList != null && soilList.isNotEmpty) {
      final lastVal = soilList.last;
      if (lastVal is num) latestSoil = lastVal.toDouble();
    }

    return CorridorWeatherModel(
      latitude: lat,
      longitude: lon,
      temperatureC: ((current['temperature_2m'] as num?) ?? 0).toDouble(),
      precipitationMm: ((current['precipitation'] as num?) ?? 0).toDouble(),
      rainMm: ((current['rain'] as num?) ?? 0).toDouble(),
      windSpeedKmh: ((current['wind_speed_10m'] as num?) ?? 0).toDouble(),
      soilMoisture0To1: latestSoil,
      fetchedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'temperatureC': temperatureC,
    'precipitationMm': precipitationMm,
    'rainMm': rainMm,
    'windSpeedKmh': windSpeedKmh,
    'soilMoisture0To1': soilMoisture0To1,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory CorridorWeatherModel.fromCacheJson(Map<String, dynamic> map) {
    return CorridorWeatherModel(
      latitude: ((map['latitude'] as num?) ?? 0).toDouble(),
      longitude: ((map['longitude'] as num?) ?? 0).toDouble(),
      temperatureC: ((map['temperatureC'] as num?) ?? 0).toDouble(),
      precipitationMm: ((map['precipitationMm'] as num?) ?? 0).toDouble(),
      rainMm: ((map['rainMm'] as num?) ?? 0).toDouble(),
      windSpeedKmh: ((map['windSpeedKmh'] as num?) ?? 0).toDouble(),
      soilMoisture0To1: (map['soilMoisture0To1'] as num?)?.toDouble(),
      fetchedAt: DateTime.tryParse((map['fetchedAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  /// Simple baseline weather-driven landslide susceptibility score (0 - 100)
  int get weatherRiskScore {
    double score = 10;
    score += (precipitationMm * 8).clamp(0, 45);
    score += (rainMm * 6).clamp(0, 25);
    if (soilMoisture0To1 != null) {
      score += (soilMoisture0To1! * 40).clamp(0, 20);
    }
    return score.round().clamp(0, 100);
  }
}