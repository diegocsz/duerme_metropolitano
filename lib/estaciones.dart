import 'package:latlong2/latlong.dart';

class Estacion {
  const Estacion(this.nombre, this.punto);

  final String nombre;
  final LatLng punto;
}

// Regular C, de norte a sur. Coordenadas aproximadas de la tabla 39 (UNI).
// https://repositorio.uni.edu.pe/bitstream/20.500.14076/22099/1/tapia_qb.pdf#page=148
// Para las estaciones con dos puntos se usa el centro entre ambos.
const estacionesC = [
  Estacion('Ramón Castilla', LatLng(-12.0438334, -77.0417289)),
  Estacion('Tacna', LatLng(-12.0461285, -77.0379041)),
  Estacion('Jirón de la Unión', LatLng(-12.0489057, -77.0333845)),
  Estacion('Colmena', LatLng(-12.0522640, -77.0328736)),
  Estacion('Central', LatLng(-12.0576764, -77.0359753)),
  Estacion('Estadio Nacional', LatLng(-12.0685302, -77.0321386)),
  Estacion('México', LatLng(-12.0761016, -77.0292237)),
  Estacion('Canadá', LatLng(-12.0825564, -77.0265013)),
  Estacion('Javier Prado', LatLng(-12.0893704, -77.0235320)),
  Estacion('Canaval y Moreyra', LatLng(-12.0966099, -77.0249873)),
  Estacion('Aramburú', LatLng(-12.1026563, -77.0273261)),
  Estacion('Domingo Orué', LatLng(-12.1084679, -77.0264329)),
  Estacion('Angamos', LatLng(-12.1126430, -77.0260065)),
  Estacion('Ricardo Palma', LatLng(-12.1189574, -77.0259296)),
  Estacion('Benavides', LatLng(-12.1251887, -77.0241960)),
  Estacion('28 de Julio', LatLng(-12.1293792, -77.0228415)),
  Estacion('Plaza de Flores', LatLng(-12.1359005, -77.0187292)),
  Estacion('Balta', LatLng(-12.1393886, -77.0178131)),
  Estacion('Bulevar', LatLng(-12.1483917, -77.0201145)),
  Estacion('Estadio Unión', LatLng(-12.1529051, -77.0197335)),
  Estacion('Escuela Militar', LatLng(-12.1597668, -77.0189703)),
  Estacion('Terán', LatLng(-12.1686435, -77.0186235)),
  Estacion('Rosario de Villa', LatLng(-12.1730247, -77.0151099)),
  Estacion('Matellini', LatLng(-12.1782643, -77.0104387)),
];

// Las coordenadas también permiten recuperar el nombre desde un favorito
// o al volver a abrir la app durante el monitoreo.
Estacion? estacionEn(LatLng? punto) {
  for (final estacion in estacionesC) {
    if (estacion.punto == punto) return estacion;
  }
  return null;
}
