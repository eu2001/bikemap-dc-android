// ignore_for_file: constant_identifier_names
import 'package:flutter/material.dart';

import '../localization.dart';


/// DC Bike Map amenities + user reports.
/// Order drives the legend / Layers panel display order.
enum POIType {
  secure_parking,
  capital_bikeshare,
  fixit_stand,
  bike_shop,
  furto,
  acidente_ferido,
  acidente_morte,
  trail_access,
  water_fill,
  restroom,
  metrorail,
  commuter_rail,
  rec_center,
  landmark;

  /// Name in the database.
  String get raw => name;

  String get emoji {
    switch (this) {
      case POIType.secure_parking:    return '🚲';
      case POIType.capital_bikeshare: return '🚴';
      case POIType.fixit_stand:       return '🔧';
      case POIType.bike_shop:         return '🏪';
      case POIType.furto:             return '🔓';
      case POIType.acidente_ferido:   return '⚠️';
      case POIType.acidente_morte:    return '❌';
      case POIType.trail_access:      return '🟢';
      case POIType.water_fill:        return '💧';
      case POIType.restroom:          return '🚻';
      case POIType.metrorail:         return 'Ⓜ️';
      case POIType.commuter_rail:     return '🚆';
      case POIType.rec_center:        return '🏀';
      case POIType.landmark:          return '🏛';
    }
  }

  String get label {
    switch (this) {
      case POIType.secure_parking:    return L('Bike Parking', 'Estacionamiento de bicis');
      case POIType.capital_bikeshare: return L('Capital Bikeshare', 'Capital Bikeshare');
      case POIType.fixit_stand:       return L('Fix-it Stand', 'Estación de reparación');
      case POIType.bike_shop:         return L('Bike Sales & Repairs', 'Venta y reparación de bicis');
      case POIType.furto:             return L('Bike Thefts', 'Robos de bicis');
      case POIType.acidente_ferido:   return L('Cyclist Accidents', 'Accidentes de ciclistas');
      case POIType.acidente_morte:    return L('Fatal Accidents', 'Accidentes fatales');
      case POIType.trail_access:      return L('Trail Access Point', 'Punto de acceso al sendero');
      case POIType.water_fill:        return L('Water Fill Stations', 'Estaciones de agua');
      case POIType.restroom:          return L('Public Restrooms', 'Baños públicos');
      case POIType.metrorail:         return L('Metro', 'Metro');
      case POIType.commuter_rail:     return L('Commuter Rail Station', 'Estación de tren regional');
      case POIType.rec_center:        return L('DC Recreation Center', 'Centro recreativo de DC');
      case POIType.landmark:          return L('Landmark', 'Punto de interés');
    }
  }

  Color get color {
    switch (this) {
      case POIType.secure_parking:    return const Color(0xFF1A1A1A);
      case POIType.capital_bikeshare: return const Color(0xFFDB2626);
      case POIType.fixit_stand:       return const Color(0xFF1A1A1A);
      case POIType.bike_shop:         return const Color(0xFFD9780A);
      case POIType.furto:             return const Color(0xFF4A5666);
      case POIType.acidente_ferido:   return const Color(0xFFEBB300);
      case POIType.acidente_morte:    return const Color(0xFFDB2626);
      case POIType.trail_access:      return const Color(0xFF1F8C33);
      case POIType.water_fill:        return const Color(0xFF089AB3);
      case POIType.restroom:          return const Color(0xFF1A1A1A);
      case POIType.metrorail:         return const Color(0xFF1A1A1A);
      case POIType.commuter_rail:     return const Color(0xFF1A1A1A);
      case POIType.rec_center:        return const Color(0xFF1A1A1A);
      case POIType.landmark:          return const Color(0xFF1A1A1A);
    }
  }

  bool get canContribute {
    switch (this) {
      case POIType.capital_bikeshare:
      case POIType.fixit_stand:
      case POIType.bike_shop:
      case POIType.secure_parking:
      case POIType.water_fill:
      case POIType.restroom:
      case POIType.trail_access:
      case POIType.furto:
      case POIType.acidente_ferido:
        return true;
      case POIType.metrorail:
      case POIType.commuter_rail:
      case POIType.rec_center:
      case POIType.landmark:
      case POIType.acidente_morte:
        return false;
    }
  }

  static POIType? fromString(String s) => fromRaw(s);

  static POIType? fromRaw(String? raw) {
    for (final t in POIType.values) {
      if (t.name == raw) return t;
    }
    return null;
  }
}


/// Cycle-route categories mirroring the DC bike-map legend.
/// Order here drives the legend / Layers panel display order.
enum InfraType {
  protected_lane,
  bike_lane,
  contraflow_lane,
  bus_bike_lane,
  shared_lane,
  signed_route,
  off_street_trail,
  unpaved_trail,
  mountain_bike_trail;

  /// Name in the database.
  String get raw => name;

  String get label {
    switch (this) {
      case InfraType.protected_lane:      return L('Protected Bike Lane', 'Ciclovía protegida');
      case InfraType.bike_lane:           return L('Bike Lane', 'Ciclovía');
      case InfraType.contraflow_lane:     return L('Contraflow Lane', 'Carril a contraflujo');
      case InfraType.bus_bike_lane:       return L('Bus/Bike Lane', 'Carril bus/bici');
      case InfraType.shared_lane:         return L('Shared Lane (Sharrow)', 'Carril compartido (sharrow)');
      case InfraType.signed_route:        return L('On-Street Signed Route', 'Ruta señalizada en calle');
      case InfraType.off_street_trail:    return L('Off-Street Trail', 'Sendero fuera de calle');
      case InfraType.unpaved_trail:       return L('Unpaved Trail', 'Sendero sin pavimentar');
      case InfraType.mountain_bike_trail: return L('Mountain Bike Trail', 'Sendero de MTB');
    }
  }

  Color get color {
    switch (this) {
      case InfraType.protected_lane:      return const Color(0xFF1F8C33);
      case InfraType.bike_lane:           return const Color(0xFF1A1A1A);
      case InfraType.contraflow_lane:     return const Color(0xFF333333);
      case InfraType.bus_bike_lane:       return const Color(0xFF404040);
      case InfraType.shared_lane:         return const Color(0xFF333333);
      case InfraType.signed_route:        return const Color(0xFF595959);
      case InfraType.off_street_trail:    return const Color(0xFF73C273);
      case InfraType.unpaved_trail:       return const Color(0xFF8C5A2B);
      case InfraType.mountain_bike_trail: return const Color(0xFF8C2BBE);
    }
  }

  double get strokeWidth {
    switch (this) {
      case InfraType.protected_lane:
      case InfraType.off_street_trail:
        return 5;
      case InfraType.bike_lane:
      case InfraType.bus_bike_lane:
      case InfraType.contraflow_lane:
        return 4;
      case InfraType.shared_lane:
      case InfraType.unpaved_trail:
      case InfraType.mountain_bike_trail:
        return 3;
      case InfraType.signed_route:
        return 2;
    }
  }

  bool get dashed => dashPattern != null;
  bool get isDashed => dashed;

  /// Dash pattern for the polyline (null = solid).
  List<double>? get dashPattern {
    switch (this) {
      case InfraType.protected_lane:
      case InfraType.bike_lane:
      case InfraType.off_street_trail:    return null;
      case InfraType.contraflow_lane:     return [2, 3];
      case InfraType.bus_bike_lane:       return [6, 3, 2, 3];
      case InfraType.shared_lane:         return [10, 6];
      case InfraType.signed_route:        return [2, 4];
      case InfraType.unpaved_trail:       return [8, 4];
      case InfraType.mountain_bike_trail: return [6, 4];
    }
  }

  static InfraType? fromString(String s) => fromRaw(s);

  static InfraType? fromRaw(String? raw) {
    for (final t in InfraType.values) {
      if (t.name == raw) return t;
    }
    return null;
  }
}
