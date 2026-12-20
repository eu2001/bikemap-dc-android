/// Area of BikeMap DC: Washington, DC and the close-in suburbs of the official
/// DC Bike Map (Bethesda and Silver Spring, New Carrollton, Alexandria, Tysons).
library;

import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'localization.dart';

const double dcMinLat = 38.76, dcMaxLat = 39.05;
const double dcMinLng = -77.27, dcMaxLng = -76.80;
const dcCenter = LatLng(38.9072, -77.0369);

bool insideDC(double lat, double lng) =>
    lat >= dcMinLat && lat <= dcMaxLat && lng >= dcMinLng && lng <= dcMaxLng;

/// Distance in km to the DC area; 0 inside.
double kmOutsideDC(double lat, double lng) {
  final dy = math.max(math.max(dcMinLat - lat, 0), lat - dcMaxLat) * 110.57;
  final dx = math.max(math.max(dcMinLng - lng, 0), lng - dcMaxLng) *
      111.32 * math.cos(lat * math.pi / 180);
  return math.sqrt(dx * dx + dy * dy);
}

/// Routes and contributions: at most 5 miles outside the area.
const double maxRouteKmOutside = 8.05;

String get routeTooFarMessage => L(
    "You're more than 5 miles from the DC area. BikeMap DC only plans routes in and around DC, so it doesn't send you onto dangerous highways.",
    'Estás a más de 5 millas del área de DC. BikeMap DC solo crea rutas en DC y sus alrededores, para no enviarte por carreteras peligrosas.');

String get contributeTooFarMessage => L(
    "To keep the map accurate, you can only add places or reports while you're within 5 miles of the DC area.",
    'Para mantener el mapa confiable, solo puedes agregar lugares o reportes si estás a menos de 5 millas del área de DC.');
