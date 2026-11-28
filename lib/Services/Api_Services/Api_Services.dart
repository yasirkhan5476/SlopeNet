import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:slope_net/Services/Api_Services/Api_headers.dart';

class ApiServices {
  Future<dynamic> getMethod(
      String completeUrl, {
        bool requiresToken = true,
      }) async {
    try {
      Map<String, String> headers = requiresToken
          ? ApiHeaders.HeaderwithTokenbearer()
          : ApiHeaders.HeaderwithApplication();

      debugPrint('Complete GET url: $completeUrl');
      final response = await http
          .get(Uri.parse(completeUrl), headers: headers)
          .timeout(const Duration(seconds: 20));
      return getResponse(response);
    } catch (e) {
      debugPrint('GET Error: $e');
      rethrow;
    }
  }

  Future<dynamic> postMethod(
      String completeUrl,
      Map<String, dynamic> apibody, {
        bool requiresToken = true,
      }) async {
    try {
      Map<String, String> headers = requiresToken
          ? ApiHeaders.HeaderwithTokenbearer()
          : ApiHeaders.HeaderwithApplication();

      debugPrint('Complete POST url: $completeUrl');
      final response = await http
          .post(
        Uri.parse(completeUrl),
        body: jsonEncode(apibody),
        headers: headers,
      )
          .timeout(const Duration(seconds: 20));
      return getResponse(response);
    } catch (e) {
      debugPrint('POST Error: $e');
      rethrow;
    }
  }

  Future<dynamic> patchMethod(
      String completeUrl,
      Map<String, dynamic> body, {
        bool requiresToken = true,
      }) async {
    try {
      Map<String, String> headers = requiresToken
          ? ApiHeaders.HeaderwithTokenbearer()
          : ApiHeaders.HeaderwithApplication();

      debugPrint('Complete PATCH url: $completeUrl');
      final response = await http
          .patch(
        Uri.parse(completeUrl),
        body: jsonEncode(body),
        headers: headers,
      )
          .timeout(const Duration(seconds: 20));
      return getResponse(response);
    } catch (e) {
      debugPrint('PATCH Error: $e');
      rethrow;
    }
  }

  Future<dynamic> deleteMethod(
      String completeUrl, {
        bool requiresToken = true,
      }) async {
    try {
      Map<String, String> headers = requiresToken
          ? ApiHeaders.HeaderwithTokenbearer()
          : ApiHeaders.HeaderwithApplication();

      debugPrint('Complete DELETE url: $completeUrl');
      final response = await http
          .delete(Uri.parse(completeUrl), headers: headers)
          .timeout(const Duration(seconds: 20));
      return getResponse(response);
    } catch (e) {
      debugPrint('DELETE Error: $e');
      rethrow;
    }
  }
}

dynamic getResponse(http.Response response) {
  debugPrint('Response status is: ${response.statusCode}');
  switch (response.statusCode) {
    case 200:
    case 201:
      return response.body;
    case 400:
      Get.snackbar('Error', 'Bad request');
      throw Exception('Bad request');
    case 401:
      Get.snackbar('Session Expired', 'Please sign in again.');
      throw Exception('Unauthorized access.');
    case 404:
      throw Exception('Resource not found.');
    case 409:
      throw Exception('USER_EXISTS');
    case 429:
      throw Exception('Rate limit exceeded. Please try again shortly.');
    case 500:
    default:
      throw Exception('Server Error: ${response.statusCode}');
  }
}