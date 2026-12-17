import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class Favorito {
  final String nombre;
  final double lat;
  final double lng;
  final double radio;

  const Favorito({
    required this.nombre,
    required this.lat,
    required this.lng,
    required this.radio,
  });

  factory Favorito.fromJson(Map<String, dynamic> json) => Favorito(
        nombre: json['nombre'] as String,
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        radio: (json['radio'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() =>
      {'nombre': nombre, 'lat': lat, 'lng': lng, 'radio': radio};
}

// Guarda la lista completa como un solo JSON; son pocos favoritos.
class FavoritosStore {
  static const _clave = 'favoritos';

  Future<List<Favorito>> cargar() async {
    final prefs = await SharedPreferences.getInstance();
    final texto = prefs.getString(_clave);
    if (texto == null) return [];

    final lista = jsonDecode(texto) as List<dynamic>;
    return lista
        .map((e) => Favorito.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> guardar(List<Favorito> favoritos) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _clave,
      jsonEncode(favoritos.map((f) => f.toJson()).toList()),
    );
  }
}
