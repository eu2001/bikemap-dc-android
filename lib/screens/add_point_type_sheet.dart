import '../localization.dart';
import 'package:flutter/material.dart';

import '../models/poi_type.dart';

/// First step of the "Add point" flow — pick which kind of POI to add.
/// Mirrors the iOS sheet: "Cancelar" + "Adicionar ponto" header,
/// instructional text, then a card with one row per selectable type
/// (colored emoji square + label + chevron).
class AddPointTypeSheet extends StatelessWidget {
  const AddPointTypeSheet({super.key});

  static final _types = [for (final t in POIType.values) if (t.canContribute) t];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Center(
                  child: Text(L('Add place', 'Agregar lugar'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 4, offset: const Offset(0, 1)),
                      ],
                    ),
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                      ),
                      child: Text(L('Cancel', 'Cancelar'),
                          style: TextStyle(fontSize: 16)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Instructions
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                L('Select the type of place you want to add to the map. Then tap the exact location on the map.', 'Selecciona el tipo de lugar que quieres agregar al mapa. Luego toca la ubicación exacta en el mapa.'),
                style: TextStyle(fontSize: 15, color: Colors.black54),
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Section header
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(L('Place type', 'Tipo de lugar'),
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 8),

          // Type list card
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  for (int i = 0; i < _types.length; i++) ...[
                    _typeRow(context, _types[i]),
                    if (i < _types.length - 1)
                      const Padding(
                        padding: EdgeInsets.only(left: 76),
                        child: Divider(height: 1),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _typeRow(BuildContext context, POIType t) {
    return InkWell(
      onTap: () => Navigator.pop(context, t),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                color: t.color.withOpacity(0.18),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(t.emoji, style: const TextStyle(fontSize: 22)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      t == POIType.furto
                          ? L('Report a bike theft', 'Reportar robo de bicicleta')
                          : t.label,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w500)),
                  if (t == POIType.furto)
                    Text(L('Shows on the map after an admin approves it', 'Aparece en el mapa cuando un administrador lo aprueba'),
                        style:
                            TextStyle(fontSize: 12, color: Colors.black54)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.black38),
          ],
        ),
      ),
    );
  }
}
