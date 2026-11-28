import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:slope_net/Services/Api_Services/Api_Endpoint.dart';
import 'package:slope_net/Services/Api_Services/Api_services.dart';

class DetectedHazardZone {
  final double latitude;
  final double longitude;
  final double precipitationMm;
  final double rainfall72hMm;
  final double soilMoisture;
  final int riskScore;
  final String riskLevel; // 'Safe' | 'Moderate' | 'High Risk'

  const DetectedHazardZone({
    required this.latitude,
    required this.longitude,
    required this.precipitationMm,
    required this.rainfall72hMm,
    required this.soilMoisture,
    required this.riskScore,
    required this.riskLevel,
  });

  bool get isHazardous => riskLevel == 'Moderate' || riskLevel == 'High Risk';
}

class WeatherRiskController extends GetxController {
  final ApiServices _api = ApiServices();

  final isScanning = false.obs;
  final errorMessage = ''.obs;

  final hazardousZones = <DetectedHazardZone>[].obs;
  final primaryHazard = Rxn<DetectedHazardZone>();

  final currentPrecipitationMm = 0.0.obs;
  final rainfall72hMm = 0.0.obs;
  final soilMoistureTop = 0.0.obs;
  final computedRiskScore = 0.obs;
  final riskLevel = 'Safe'.obs;

  // Used to ignore old responses when a newer scan has started
  int _scanCounter = 0;

  Future<void> scanViewportForWeatherHazards({
    required List<double> latitudes,
    required List<double> longitudes,
  }) async {
    if (latitudes.isEmpty || latitudes.length != longitudes.length) return;

    final int scanId = ++_scanCounter;
    isScanning.value = true;
    errorMessage.value = '';

    try {
      final url = ApiEndpoint.multiPointHazardWeather(
        latitudes: latitudes,
        longitudes: longitudes,
      );
      final raw = await _api.getMethod(url, requiresToken: false);
      final decoded = raw is String ? jsonDecode(raw) : raw;

      // Open-Meteo reports problems as {"error": true, "reason": "..."}
      if (decoded is Map && decoded['error'] == true) {
        throw Exception(decoded['reason'] ?? 'Weather service error');
      }

      // Open-Meteo returns a List for multiple points, or a Map for 1 point
      final List<Map<String, dynamic>> entries;
      if (decoded is List) {
        entries = decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      } else if (decoded is Map) {
        entries = [Map<String, dynamic>.from(decoded)];
      } else {
        entries = <Map<String, dynamic>>[];
      }

      // A newer scan has started, so this result is outdated
      if (scanId != _scanCounter) return;

      if (entries.isEmpty) {
        _resetToSafe();
        return;
      }

      // Use the coordinates we asked for. Open-Meteo returns grid-snapped
      // coordinates, which can be a few km away from the requested point.
      final bool sameCount = entries.length == latitudes.length;
      final allZones = <DetectedHazardZone>[];
      for (int i = 0; i < entries.length; i++) {
        allZones.add(_toHazardZone(
          entries[i],
          requestedLat: sameCount ? latitudes[i] : null,
          requestedLng: sameCount ? longitudes[i] : null,
        ));
      }

      final hazards = allZones.where((z) => z.isHazardous).toList()
        ..sort((a, b) => b.riskScore.compareTo(a.riskScore));

      // Only update reactive list if zones actually changed

      if (!listEquals(hazardousZones, hazards)) {
        hazardousZones.assignAll(hazards);
      }

      final focus = hazards.isNotEmpty ? hazards.first : allZones.first;
      primaryHazard.value = focus;

      if (currentPrecipitationMm.value != focus.precipitationMm) {
        currentPrecipitationMm.value = focus.precipitationMm;
      }
      if (rainfall72hMm.value != focus.rainfall72hMm) {
        rainfall72hMm.value = focus.rainfall72hMm;
      }
      if (soilMoistureTop.value != focus.soilMoisture) {
        soilMoistureTop.value = focus.soilMoisture;
      }
      if (computedRiskScore.value != focus.riskScore) {
        computedRiskScore.value = focus.riskScore;
      }
      if (riskLevel.value != focus.riskLevel) {
        riskLevel.value = focus.riskLevel;
      }
    } catch (e) {
      if (scanId != _scanCounter) return;
      debugPrint('Weather scan failed: $e');
      errorMessage.value = 'Could not load weather data. Please try again.';
    } finally {
      // Only the newest scan is allowed to turn the loading flag off
      if (scanId == _scanCounter) {
        isScanning.value = false;
      }
    }
  }

  void _resetToSafe() {
    hazardousZones.clear();
    primaryHazard.value = null;
    currentPrecipitationMm.value = 0.0;
    rainfall72hMm.value = 0.0;
    soilMoistureTop.value = 0.0;
    computedRiskScore.value = 0;
    riskLevel.value = 'Safe';
  }

  DetectedHazardZone _toHazardZone(
      Map<String, dynamic> json,{
        double? requestedLat,
        double? requestedLng,
      }) {
    final lat = requestedLat ?? ((json['latitude'] as num?) ?? 0.0).toDouble();
    final lng = requestedLng ?? ((json['longitude'] as num?) ?? 0.0).toDouble();

    final current = (json['current'] as Map<String, dynamic>?) ?? {};
    final hourly = (json['hourly'] as Map<String, dynamic>?) ?? {};

    final rainNow = ((current['precipitation'] as num?) ?? 0.0).toDouble();

    final times = (hourly['time'] as List<dynamic>?) ?? const [];
    final precipList = (hourly['precipitation'] as List<dynamic>?) ?? const [];
    final soilList =
        (hourly['soil_moisture_0_to_1cm'] as List<dynamic>?) ?? const [];

    // FIX: find the hourly slot for "now". Taking the last 72 values of the
    // array would include FORECAST hours if the API returns future data.
    int endIndex = precipList.length - 1;
    final String? nowStr = current['time']?.toString();
    if (nowStr != null && times.isNotEmpty) {
      int found = -1;
      for (int i = 0; i < times.length; i++) {
        if (times[i].toString().compareTo(nowStr) <= 0) {
          found = i;
        } else {
          break;
        }
      }
      if (found >= 0) endIndex = found;
    }
    if (endIndex >= precipList.length) endIndex = precipList.length - 1;

    // Sum the 72 hourly readings up to now
    double rain72 = 0.0;
    if (endIndex >= 0) {
      final start = endIndex - 71 < 0 ? 0 : endIndex - 71;
      for (int i = start; i <= endIndex; i++) {
        final v = precipList[i];
        if (v is num) rain72 += v.toDouble();
      }
    }
    rain72 = double.parse(rain72.toStringAsFixed(1));

    // Latest available top-layer soil moisture up to now
    double soil = 0.0;
    int soilStart = endIndex < soilList.length ? endIndex : soilList.length - 1;
    for (int i = soilStart; i >= 0; i--) {
      final v = soilList[i];
      if (v is num) {
        soil = v.toDouble();
        break;
      }
    }

    // FIX: clamp() returns num, so convert it to int
    final int score =
    ((rain72 * 1.4) + (rainNow * 4.5) + (soil * 55.0)).round().clamp(0, 100).toInt();

    final level = score >= 65 ? 'High Risk' : (score >= 35 ? 'Moderate' : 'Safe');

    return DetectedHazardZone(
      latitude: lat,
      longitude: lng,
      precipitationMm: rainNow,
      rainfall72hMm: rain72,
      soilMoisture: soil,
      riskScore: score,
      riskLevel: level,
    );
  }
}