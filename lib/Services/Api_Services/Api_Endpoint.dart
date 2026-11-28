class ApiEndpoint {
  ApiEndpoint._();

  static const String openMeteoBaseUrl = 'https://api.open-meteo.com/v1';
  static const String openMeteoGeocodingBaseUrl =
      'https://geocoding-api.open-meteo.com';
  static const String openMeteoElevationBase =
      'https://api.open-meteo.com/v1/elevation';
  static const String forecast = '$openMeteoBaseUrl/forecast';

  static String multiPointHazardWeather({
    required List<double> latitudes,
    required List<double> longitudes,
    int pastDays = 3,
    int forecastDays = 1,
  }) {
    final latParam = latitudes.map((e) => e.toStringAsFixed(4)).join(',');
    final lngParam = longitudes.map((e) => e.toStringAsFixed(4)).join(',');

    const currentVars =
        'temperature_2m,precipitation,rain,showers,wind_gusts_10m,weather_code';
    const hourlyVars =
        'precipitation,rain,showers,soil_moisture_0_to_1cm,precipitation_probability';

    return '$forecast'
        '?latitude=$latParam'
        '&longitude=$lngParam'
        '&current=$currentVars'
        '&hourly=$hourlyVars'
        '&past_days=$pastDays'
        '&forecast_days=$forecastDays'
        '&timezone=auto';
  }
}