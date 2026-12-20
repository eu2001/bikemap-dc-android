/// Mirror of the iOS BikeRow — one row in the Supabase "bikes" table.
class Bike {
  final String id;
  final String userId;
  final String nickname;
  final String brand;
  final String color;
  final String aro;
  final String serialNumber;
  final String details;
  final String? imageUrl;

  Bike({
    required this.id,
    required this.userId,
    required this.nickname,
    required this.brand,
    required this.color,
    required this.aro,
    required this.serialNumber,
    required this.details,
    this.imageUrl,
  });

  factory Bike.fromJson(Map<String, dynamic> j) => Bike(
        id: j['id'] as String,
        userId: j['user_id'] as String,
        nickname: (j['nickname'] ?? '') as String,
        brand: (j['brand'] ?? '') as String,
        color: (j['color'] ?? '') as String,
        aro: (j['aro'] ?? '') as String,
        serialNumber: (j['serial_number'] ?? '') as String,
        details: (j['details'] ?? '') as String,
        imageUrl: j['image_url'] as String?,
      );
}
