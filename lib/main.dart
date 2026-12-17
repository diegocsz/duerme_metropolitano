import 'dart:async';
import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'estaciones.dart';
import 'favoritos.dart';
import 'geofence_task_handler.dart';
import 'selector_estacion.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Alarm.init();
  FlutterForegroundTask.initCommunicationPort();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Duerme Metropolitano',
      theme: ThemeData(primarySwatch: Colors.indigo),
      home: const MapaScreen(),
    );
  }
}

class MapaScreen extends StatefulWidget {
  const MapaScreen({super.key});

  @override
  State<MapaScreen> createState() => _MapaScreenState();
}

class _MapaScreenState extends State<MapaScreen> {
  final MapController _mapController = MapController();
  final FavoritosStore _favoritosStore = FavoritosStore();
  StreamSubscription<Position>? _posicionSub;
  late final AppLifecycleListener _ciclo;

  LatLng? _destino;
  LatLng? _miUbicacion;
  double _velocidad = 0; // m/s, según el GPS
  double _radio = 500; // metros
  bool _servicioActivo = false;
  bool _ocupado = false;
  // Mientras el monitoreo está activo el mapa sigue al usuario,
  // salvo que lo mueva a mano.
  bool _seguirUbicacion = true;
  List<LatLng> _ruta = [];
  List<Favorito> _favoritos = [];
  LatLng _centroInicial = const LatLng(-12.0464, -77.0428); // Lima por defecto

  @override
  void initState() {
    super.initState();
    // Al volver a la app, trae lo que el servicio recorrió en segundo plano.
    _ciclo = AppLifecycleListener(onResume: _sincronizarConServicio);
    _initForegroundTask();
    _sincronizarConServicio();
    _cargarFavoritos();
    _ubicarme();
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _posicionSub?.cancel();
    super.dispose();
  }

  // Si la app se cerró con el monitoreo activo, el servicio sigue corriendo.
  // Al volver a abrirla, recupera ese estado para que el botón y el mapa coincidan.
  Future<void> _sincronizarConServicio() async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await _leerServicio();
    } catch (error) {
      _avisar('No se pudo comprobar el estado del monitoreo.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _leerServicio() async {
    if (!await FlutterForegroundTask.isRunningService) {
      if (_servicioActivo && mounted) setState(() => _servicioActivo = false);
      return;
    }

    final lat = await FlutterForegroundTask.getData<double>(key: 'lat');
    final lng = await FlutterForegroundTask.getData<double>(key: 'lng');
    final radio = await FlutterForegroundTask.getData<double>(key: 'radio');
    final rutaGuardada = await FlutterForegroundTask.getData<String>(key: 'ruta');
    if (!mounted) return;

    setState(() {
      _servicioActivo = true;
      if (lat != null && lng != null) _destino = LatLng(lat, lng);
      if (radio != null) _radio = radio;
      if (rutaGuardada != null) {
        _ruta = (jsonDecode(rutaGuardada) as List<dynamic>).map((punto) {
          final p = punto as List<dynamic>;
          return LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble());
        }).toList();
      }
    });
  }

  Future<void> _cargarFavoritos() async {
    final favoritos = await _favoritosStore.cargar();
    if (!mounted) return;
    setState(() => _favoritos = favoritos);
  }

  void _escucharUbicacion() {
    if (_posicionSub != null) return;
    // Actualiza el ícono y el recorrido en el mapa mientras la app está abierta.
    // El monitoreo real para la alarma lo hace el foreground service aparte.
    _posicionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen((pos) {
      final nuevaUbicacion = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _miUbicacion = nuevaUbicacion;
        _velocidad = pos.speed;
        // Lista nueva para que el mapa detecte el cambio y redibuje la línea.
        if (_servicioActivo) _ruta = [..._ruta, nuevaUbicacion];
      });
      if (_servicioActivo && _seguirUbicacion) {
        _mapController.move(nuevaUbicacion, _mapController.camera.zoom);
      }
    });
  }

  void _centrarEnMiUbicacion() {
    if (_miUbicacion != null) {
      setState(() => _seguirUbicacion = true);
      _mapController.move(_miUbicacion!, 16);
    }
  }

  void _initForegroundTask() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'geofence_channel',
        channelName: 'Alarma por ubicación',
        channelDescription: 'Notificación para mantener el monitoreo activo',
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        // El servicio ajusta este intervalo según qué tan lejos esté el destino.
        eventAction: ForegroundTaskEventAction.repeat(intervaloInicialMs),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  Future<void> _ubicarme() async {
    final permisoOk = await _pedirPermisos();
    if (!permisoOk || !mounted) return;

    try {
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final ubicacion = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _centroInicial = ubicacion;
        _miUbicacion = ubicacion;
      });
      // initialCenter solo aplica al construir el mapa, así que hay que
      // moverlo explícitamente una vez que tenemos la ubicación real.
      if (_destino == null || _servicioActivo) {
        _mapController.move(ubicacion, 16);
      }
    } catch (_) {
      // Se queda con la ubicación por defecto si falla.
    }

    if (mounted) _escucharUbicacion();
  }

  Future<bool> _pedirPermisos() async {
    final estadoUbicacion = await Permission.locationWhenInUse.request();
    if (!estadoUbicacion.isGranted) return false;

    // Necesario para que el servicio funcione con la app en segundo plano.
    await Permission.locationAlways.request();

    if (await FlutterForegroundTask.isIgnoringBatteryOptimizations == false) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }

    final notifPermiso =
    await FlutterForegroundTask.checkNotificationPermission();
    if (notifPermiso != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }

    return true;
  }

  void _avisar(String mensaje) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _cambiarMonitoreo() async {
    if (_ocupado) return;
    final iniciar = !_servicioActivo;
    final destino = _destino;
    if (iniciar && destino == null) {
      _avisar('Elige una estación o toca un destino en el mapa.');
      return;
    }

    setState(() => _ocupado = true);
    try {
      if (iniciar) {
        if (await FlutterForegroundTask.isRunningService) {
          await _leerServicio();
          return;
        }
        if (!await Permission.locationWhenInUse.isGranted) {
          _avisar('Permite el acceso a tu ubicación para activar la alarma.');
          return;
        }
        if (!await Geolocator.isLocationServiceEnabled()) {
          _avisar('Activa la ubicación del celular e intenta de nuevo.');
          return;
        }
        if (!mounted) return;
        _escucharUbicacion();
      }

      final resultado = iniciar
          ? await _iniciarAlarma(destino!)
          : await FlutterForegroundTask.stopService();
      if (resultado is ServiceRequestFailure) throw resultado.error;
      if (!mounted) return;
      setState(() {
        _servicioActivo = iniciar;
        if (iniciar) {
          _seguirUbicacion = true;
          _ruta = [?_miUbicacion];
        }
      });
    } catch (error) {
      debugPrint('Falló el cambio de monitoreo: $error');
      try {
        await _leerServicio();
      } catch (_) {
        _avisar('No se pudo comprobar el estado del monitoreo.');
        return;
      }
      if (_servicioActivo != iniciar) {
        _avisar(iniciar
            ? 'No se pudo iniciar el monitoreo. Intenta de nuevo.'
            : 'El monitoreo sigue activo. Intenta detenerlo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<ServiceRequestResult> _iniciarAlarma(LatLng destino) async {
    final datos = {
      'lat': destino.latitude,
      'lng': destino.longitude,
      'radio': _radio,
      'ruta': '[]',
    };
    for (final dato in datos.entries) {
      final guardado = await FlutterForegroundTask.saveData(
        key: dato.key,
        value: dato.value,
      );
      if (!guardado) throw StateError('No se pudo guardar ${dato.key}');
    }

    return FlutterForegroundTask.startService(
      serviceId: 1,
      notificationTitle: 'Duerme Metropolitano',
      notificationText: 'Monitoreando tu ubicación...',
      callback: startGeofenceCallback,
    );
  }

  Future<void> _elegirEstacion() async {
    final estacion = await Navigator.push<Estacion>(
      context,
      MaterialPageRoute(
        builder: (_) => SelectorEstacion(seleccionada: estacionEn(_destino)),
      ),
    );
    if (!mounted || estacion == null) return;
    _seleccionarDestino(estacion.punto);
  }

  void _seleccionarDestino(LatLng punto, {double? radio}) {
    if (_ocupado || _servicioActivo) return;
    setState(() {
      _destino = punto;
      if (radio != null) _radio = radio.clamp(100, 3000);
    });
    _mapController.move(punto, 15);
  }

  Future<void> _guardarFavorito() async {
    if (_destino == null) return;

    var textoNombre = estacionEn(_destino)?.nombre ?? '';
    final nombre = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Guardar destino'),
        content: TextFormField(
          initialValue: textoNombre,
          onChanged: (texto) => textoNombre = texto,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Ej.: Casa, Trabajo'),
          onFieldSubmitted: (texto) => Navigator.pop(context, texto),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, textoNombre),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    final nombreLimpio = nombre?.trim() ?? '';
    if (!mounted || nombreLimpio.isEmpty) return;

    final nuevo = Favorito(
      nombre: nombreLimpio,
      lat: _destino!.latitude,
      lng: _destino!.longitude,
      radio: _radio,
    );
    // Si ya existe uno con ese nombre, se reemplaza.
    final favoritos = [
      ..._favoritos.where((f) => f.nombre != nombreLimpio),
      nuevo,
    ];
    await _favoritosStore.guardar(favoritos);
    if (mounted) setState(() => _favoritos = favoritos);
  }

  Future<void> _borrarFavorito(Favorito favorito) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('¿Borrar "${favorito.nombre}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    final favoritos = _favoritos.where((f) => f != favorito).toList();
    await _favoritosStore.guardar(favoritos);
    if (mounted) setState(() => _favoritos = favoritos);
  }

  double? get _distanciaAlDestino {
    if (_miUbicacion == null || _destino == null) return null;
    return Geolocator.distanceBetween(
      _miUbicacion!.latitude,
      _miUbicacion!.longitude,
      _destino!.latitude,
      _destino!.longitude,
    );
  }

  String _formatearDistancia(double metros) {
    if (metros >= 1000) return '${(metros / 1000).toStringAsFixed(1)} km';
    return '${metros.toStringAsFixed(0)} m';
  }

  Widget _buildFavoritos() {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        children: [
          for (final favorito in _favoritos)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InputChip(
                avatar: const Icon(Icons.star, size: 18, color: Colors.amber),
                label: Text(favorito.nombre),
                backgroundColor: Colors.white,
                onPressed: () => _seleccionarDestino(
                  LatLng(favorito.lat, favorito.lng),
                  radio: favorito.radio,
                ),
                onDeleted: () => _borrarFavorito(favorito),
              ),
            ),
          if (_destino != null)
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Guardar destino'),
              backgroundColor: Colors.white,
              onPressed: _guardarFavorito,
            ),
        ],
      ),
    );
  }

  Widget _buildPanelViaje() {
    final distancia = _distanciaAlDestino;
    final String titulo;
    final String detalle;

    if (distancia == null) {
      titulo = '—';
      detalle = 'Esperando señal GPS...';
    } else if (distancia <= _radio) {
      titulo = '¡Llegaste!';
      detalle = 'Estás dentro de la zona de alarma';
    } else {
      titulo = _formatearDistancia(distancia);
      final faltaParaZona = distancia - _radio;
      final cercaDeLaZona = faltaParaZona <= distanciaPreAvisoMetros;
      // Por debajo de ~3.6 km/h se considera detenido y no se estima tiempo.
      final tiempo = _velocidad >= 1
          ? 'Llegas a la zona en ~${(faltaParaZona / _velocidad / 60).ceil()} min'
          : 'Detenido';
      detalle = cercaDeLaZona ? 'Ya casi llegas · $tiempo' : tiempo;
    }

    return Column(
      children: [
        Text(
          estacionEn(_destino)?.nombre ?? 'Distancia al destino',
          style: const TextStyle(color: Colors.black54),
        ),
        Text(
          titulo,
          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: Colors.indigo),
        ),
        Text(detalle, style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 4),
        Text(
          'Radio de alarma: ${_formatearDistancia(_radio)}',
          style: const TextStyle(color: Colors.black54),
        ),
      ],
    );
  }

  Widget _buildSliderRadio() {
    return Row(
      children: [
        const Text('Radio:'),
        Expanded(
          child: Slider(
            min: 100,
            max: 3000,
            divisions: 29,
            value: _radio,
            label: '${_radio.toStringAsFixed(0)} m',
            onChanged: _ocupado ? null : (v) => setState(() => _radio = v),
          ),
        ),
        Text('${_radio.toStringAsFixed(0)} m'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Duerme Metropolitano')),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _centroInicial,
                    initialZoom: 14,
                    onTap: (tapPosition, point) {
                      if (_servicioActivo || _ocupado) return;
                      setState(() => _destino = point);
                    },
                    onPositionChanged: (camera, hasGesture) {
                      // Si el usuario mueve el mapa, deja de seguirlo
                      // hasta que pulse el botón de centrar.
                      if (hasGesture && _seguirUbicacion) {
                        setState(() => _seguirUbicacion = false);
                      }
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.duerme_metropolitano',
                    ),
                    if (_destino != null)
                      CircleLayer(
                        circles: [
                          CircleMarker(
                            point: _destino!,
                            radius: _radio,
                            useRadiusInMeter: true,
                            color: Colors.indigo.withValues(alpha: 0.2),
                            borderColor: Colors.indigo,
                            borderStrokeWidth: 2,
                          ),
                        ],
                      ),
                    if (_ruta.length >= 2)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _ruta,
                            strokeWidth: 5,
                            color: Colors.deepOrange,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        if (_destino != null)
                          Marker(
                            point: _destino!,
                            width: 40,
                            height: 40,
                            child: const Icon(Icons.location_pin, color: Colors.red, size: 40),
                          ),
                        if (_miUbicacion != null)
                          _servicioActivo
                              ? Marker(
                                  point: _miUbicacion!,
                                  width: 40,
                                  height: 40,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.indigo,
                                      border: Border.all(color: Colors.white, width: 3),
                                      boxShadow: const [
                                        BoxShadow(color: Colors.black26, blurRadius: 4),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.directions_bus,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  ),
                                )
                              : Marker(
                                  point: _miUbicacion!,
                                  width: 24,
                                  height: 24,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.blue,
                                      border: Border.all(color: Colors.white, width: 3),
                                      boxShadow: const [
                                        BoxShadow(color: Colors.black26, blurRadius: 4),
                                      ],
                                    ),
                                  ),
                                ),
                      ],
                    ),
                  ],
                ),
                if (!_servicioActivo && !_ocupado)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: _buildFavoritos(),
                  ),
                Positioned(
                  bottom: 16,
                  right: 16,
                  child: FloatingActionButton(
                    mini: true,
                    backgroundColor: Colors.white,
                    onPressed: _centrarEnMiUbicacion,
                    child: Icon(
                      _seguirUbicacion ? Icons.my_location : Icons.location_searching,
                      color: Colors.indigo,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                if (_servicioActivo)
                  _buildPanelViaje()
                else ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.directions_bus, color: Colors.indigo),
                    title: Text(estacionEn(_destino)?.nombre ?? 'Elegir estación'),
                    subtitle: const Text('Metropolitano · Regular C'),
                    trailing: const Icon(Icons.chevron_right),
                    enabled: !_ocupado,
                    onTap: _elegirEstacion,
                  ),
                  _buildSliderRadio(),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _ocupado ? null : _cambiarMonitoreo,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _servicioActivo ? Colors.red : Colors.indigo,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(
                      _servicioActivo ? 'Detener monitoreo' : 'Activar alarma',
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
