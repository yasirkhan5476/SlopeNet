import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:get/get.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:slope_net/Component/CustomMapFormfield.dart';
import 'package:slope_net/Component/MetricStatTile.dart';
import 'package:slope_net/Component/RiskBadgePill.dart';
import 'package:slope_net/Component/SlopeSurfaceCard.dart';
import 'package:slope_net/Controller/MapLocationController.dart';
import 'package:slope_net/Controller/WeatherRiskController.dart';
import 'package:slope_net/Utils/AppColors.dart';

class Mapscreen extends StatefulWidget {
  const Mapscreen({super.key});

  @override
  State<Mapscreen> createState() => _MapscreenState();
}

class _MapscreenState extends State<Mapscreen> {
  final locationController = Get.put(Maplocationcontroller());
  final weatherController = Get.put(WeatherRiskController());

  MapboxMap? _map;
  CircleAnnotationManager? _circleManager;

  Worker? _locationWorker;
  StreamSubscription<QuerySnapshot>? _incidentsSub;
  Timer? _scanDebounce;

  final distanceKm = 0.0.obs;
  final verifiedReports = 0.obs;
  final persistedHazardCount = 0.obs;
  bool _scanningNow = false;

  // Keeps detected hazardous zones across pans so they do not disappear
  final Map<String, DetectedHazardZone> _knownHazards = {};
  List<DetectedHazardZone> _lastDrawnZones = const [];

  @override
  void initState() {
    super.initState();
    _listenToVerifiedIncidents();

    _locationWorker = ever(locationController.isLcoationReady, (ready) {
      if (ready) {
        _enableLocationPuck();
        _updateDistanceToHazard();
      }
    });
  }

  @override
  void dispose() {
    _scanDebounce?.cancel();
    _locationWorker?.dispose();
    _incidentsSub?.cancel();
    super.dispose();
  }

  String _zoneKey(DetectedHazardZone z) =>
      '${z.latitude.toStringAsFixed(2)},${z.longitude.toStringAsFixed(2)}';

  void _listenToVerifiedIncidents() {
    _incidentsSub = FirebaseFirestore.instance
        .collection('incidents')
        .where('verified', isEqualTo: true)
        .snapshots()
        .listen((snap) {
      if (verifiedReports.value != snap.docs.length) {
        verifiedReports.value = snap.docs.length;
      }
    });
  }

  void _scheduleScan() {
    _scanDebounce?.cancel();
    _scanDebounce = Timer(const Duration(milliseconds: 1400), scanVisibleMapArea);
  }


  Future<void> scanVisibleMapArea() async {
    if (_scanningNow || _map == null || !mounted) return;
    final size = MediaQuery.sizeOf(context);
    if (size.width <= 0 || size.height <= 0) return;

    _scanningNow = true;
    try {
      final lats = <double>[];
      final lngs = <double>[];

      const grid = [0.22, 0.50, 0.78];
      for (final fy in grid) {
        for (final fx in grid) {
          try {
            final pt = await _map!.coordinateForPixel(
              ScreenCoordinate(x: size.width * fx, y: size.height * fy),
            );
            lats.add(pt.coordinates.lat.toDouble());
            lngs.add(pt.coordinates.lng.toDouble());
          } catch (_) {}
        }
      }

      if (lats.isEmpty) return;

      await weatherController.scanViewportForWeatherHazards(
        latitudes: lats,
        longitudes: lngs,
      );

      if (weatherController.errorMessage.value.isEmpty) {
        // Merge newly detected hazardous zones into persistent map
        for (final zone in weatherController.hazardousZones) {
          _knownHazards[_zoneKey(zone)] = zone;
        }
        persistedHazardCount.value = _knownHazards.length;

        await _drawHazardCircles();
        await _updateDistanceToHazard();
      }
    } finally {
      _scanningNow = false;
    }
  }

  // Hazardous zones (Moderate and High Risk) show in red on the map
  Color _colorForRisk(String level) {
    if (level == 'High Risk') return Appcolors.softRed; // Red (>= 70)
    if (level == 'Moderate') return Colors.amber; // Moderate (< 70)
    return Appcolors.Softcolor; // Safe
  }

  Future<void> _drawHazardCircles() async {
    if (_circleManager == null) return;
    final zonesToDraw = _knownHazards.values.toList();

    if (listEquals(_lastDrawnZones, zonesToDraw)) return;
    _lastDrawnZones = zonesToDraw;

    await _circleManager!.deleteAll();

    for (final zone in zonesToDraw) {
      final color = _colorForRisk(zone.riskLevel).toARGB32();
      await _circleManager!.create(
        CircleAnnotationOptions(
          geometry: Point(coordinates: Position(zone.longitude, zone.latitude)),
          circleColor: color,
          circleRadius: zone.riskLevel == 'High Risk' ? 22.0 : 17.0,
          circleOpacity: 0.55,
          circleStrokeColor: color,
          circleStrokeWidth: 2.0,
        ),
      );
    }
  }

  Future<void> _updateDistanceToHazard() async {
    final target = weatherController.primaryHazard.value;
    if (target == null || !locationController.isLcoationReady.value) return;

    try {
      // Use last known position first to avoid blocking on GPS hardware
      geo.Position? pos = await geo.Geolocator.getLastKnownPosition();
      pos ??= await geo.Geolocator.getCurrentPosition(
        desiredAccuracy: geo.LocationAccuracy.low,
      );

      final meters = geo.Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        target.latitude,
        target.longitude,
      );
      distanceKm.value = double.parse((meters / 1000).toStringAsFixed(1));
    } catch (_) {}
  }

  Future<void> _centerOnCurrentLocation() async {
    if (!locationController.isLcoationReady.value) {
      await locationController.checkRequestPermission();
    }
    if (!locationController.isLcoationReady.value) return;

    try {
      await _enableLocationPuck();
      final pos = await geo.Geolocator.getCurrentPosition(
        desiredAccuracy: geo.LocationAccuracy.medium,
      );

      _map?.flyTo(
        CameraOptions(
          center: Point(coordinates: Position(pos.longitude, pos.latitude)),
          zoom: 12.0,
        ),
        MapAnimationOptions(duration: 1000),
      );
      Future.delayed(const Duration(milliseconds: 1100), scanVisibleMapArea);
    } catch (e) {
      Get.snackbar('Error', 'Could not get current location: $e');
    }
  }

  Future<void> _enableLocationPuck() async {
    await _map?.location.updateSettings(
      LocationComponentSettings(enabled: true, pulsingEnabled: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Appcolors.backgroundcolor,
      body: Stack(
        children: [
          Listener(
            onPointerUp: (_) => _scheduleScan(),
            child: MapWidget(
              key: const ValueKey('slope_net_home_map'),
              onMapCreated: (controller) async {
                _map = controller;
                await controller.logo.updateSettings(LogoSettings(enabled: false));
                await controller.attribution.updateSettings(
                  AttributionSettings(enabled: false),
                );
                _circleManager = await controller.annotations
                    .createCircleAnnotationManager();
                if (locationController.isLcoationReady.value) {
                  await _enableLocationPuck();
                }

                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) scanVisibleMapArea();
                });
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Custommapformfield(
                    hinText: 'Search any region or corridor...',
                    prefixIcon: Icon(
                      Icons.search,
                      color: Colors.white54,
                      size: 20,
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Top Hazard Banner
                  Obx(() {
                    final count = persistedHazardCount.value;
                    final level = weatherController.riskLevel.value;
                    final top = weatherController.primaryHazard.value;
                    final badgeColor = _colorForRisk(level);

                    return SlopeSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      backgroundColor: count > 0
                          ? const Color(0xFF2A1416).withValues(alpha: 0.95)
                          : const Color(0xFF182230).withValues(alpha: 0.95),
                      borderColor: badgeColor.withValues(alpha: 0.55),
                      onTap: () {},
                      child: Row(
                        children: [
                          Icon(
                            count > 0
                                ? Icons.warning_amber_rounded
                                : Icons.shield_outlined,
                            color: badgeColor,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  count > 0
                                      ? '$count hazard zone(s) mapped · $level'
                                      : 'No active weather hazard zones in view',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  top != null
                                      ? 'Peak ${top.latitude.toStringAsFixed(2)}, ${top.longitude.toStringAsFixed(2)} · ${distanceKm.value} km away'
                                      : 'Pan or zoom anywhere on the map to scan',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: Colors.white70),
                        ],
                      ),
                    );
                  }),

                  const Spacer(),

                  // Action Buttons
                  Row(
                    children: [
                      Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {},
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            child: Text(
                              'SOS',
                              style: TextStyle(
                                color: Color(0xFFB91C1C),
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Material(
                          color: const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {},
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 11,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.add, color: Colors.white, size: 16),
                                  SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Report Incident',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Obx(
                            () => FloatingActionButton.small(
                          heroTag: 'scan_map_hazards_btn',
                          backgroundColor: const Color(0xFF182230),
                          onPressed: scanVisibleMapArea,
                          child: weatherController.isScanning.value
                              ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF10B981),
                            ),
                          )
                              : const Icon(
                            Icons.radar,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Bottom Telemetry Card
                  Obx(() {
                    final count = persistedHazardCount.value;
                    final level = weatherController.riskLevel.value;
                    final score = weatherController.computedRiskScore.value;
                    final rain = weatherController.currentPrecipitationMm.value;
                    final badgeColor = _colorForRisk(level);

                    return SlopeSurfaceCard(
                      backgroundColor:
                      Appcolors.MapScreendowncolor.withValues(alpha: 0.96),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Text(
                                  'GLOBAL VIEWPORT · LIVE WEATHER SCAN',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 10.5,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '$count active zones',
                                style: TextStyle(
                                  color: badgeColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    '$score',
                                    style: TextStyle(
                                      color: badgeColor,
                                      fontSize: 32,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const Text(
                                    '/100',
                                    style: TextStyle(
                                      color: Colors.white54,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                              RiskBadgePill(
                                label: level,
                                color: badgeColor,
                                icon: Icons.error_outline,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: MetricStatTile(
                                  title: 'Rainfall',
                                  value: rain.toStringAsFixed(1),
                                  unit: 'mm',
                                  subtitle: 'Rain · Open-Meteo',
                                  accentColor: Colors.amber,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: MetricStatTile(
                                  title: 'Verified reports',
                                  value: '${verifiedReports.value}',
                                  subtitle: 'Active alerts',
                                  accentColor: Colors.redAccent,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: MetricStatTile(
                                  title: 'Hazard zones',
                                  value: '$count',
                                  subtitle: 'Mapped zones',
                                  accentColor: Colors.orangeAccent,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'my_location_btn',
        mini: true,
        backgroundColor: Colors.teal,
        onPressed: _centerOnCurrentLocation,
        child: const Icon(
          Icons.my_location,
          color: Colors.white,
          size: 20,
        ),
      ),
    );
  }
}