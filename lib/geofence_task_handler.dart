import 'dart:async';
import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:vibration/vibration.dart';

// Metros antes del borde del radio en los que se avisa "ya casi llegas".
const double distanciaPreAvisoMetros = 1500;
const int intervaloInicialMs = 5000;

bool shouldTriggerAlarm(double distance, double radius, bool alarmAlreadyActive) {
  return distance <= radius && !alarmAlreadyActive;
}

bool shouldSendPreAlert(double distance, double radius, bool preAlertAlreadySent) {
  return distance > radius &&
      distance <= radius + distanciaPreAvisoMetros &&
      !preAlertAlreadySent;
}

// Lejos del destino revisa con menos frecuencia para ahorrar batería;
// cerca, más seguido para no pasarse del radio.
int checkIntervalMs(double distance, double radius) {
  final distanciaAlBorde = distance - radius;
  if (distanciaAlBorde > 5000) return 60000;
  if (distanciaAlBorde > distanciaPreAvisoMetros) return 20000;
  return 5000;
}

// Esta función arranca el handler dentro del isolate que usa el foreground service.
@pragma('vm:entry-point')
void startGeofenceCallback() {
  FlutterForegroundTask.setTaskHandler(GeofenceTaskHandler());
}

class GeofenceTaskHandler extends TaskHandler {
  static const int _alarmId = 1;
  bool _alarmSonando = false;
  bool _preAvisoEnviado = false;
  int _intervaloMs = intervaloInicialMs;
  // Puntos [lat, lng] del recorrido; se guardan para que la UI los dibuje.
  final List<List<double>> _ruta = [];

  double? destinoLat;
  double? destinoLng;
  double radioMetros = 500;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Datos guardados por la UI antes de iniciar el servicio.
    destinoLat = await FlutterForegroundTask.getData<double>(key: 'lat');
    destinoLng = await FlutterForegroundTask.getData<double>(key: 'lng');
    radioMetros =
        await FlutterForegroundTask.getData<double>(key: 'radio') ?? 500;
    _alarmSonando = false;
    _preAvisoEnviado = false;
    _intervaloMs = intervaloInicialMs;

    // La UI vacía la ruta al activar; si Android reinicia el servicio,
    // se conserva lo recorrido hasta ese momento.
    final rutaGuardada = await FlutterForegroundTask.getData<String>(key: 'ruta');
    _ruta.clear();
    if (rutaGuardada != null) {
      for (final punto in jsonDecode(rutaGuardada) as List<dynamic>) {
        final p = punto as List<dynamic>;
        _ruta.add([(p[0] as num).toDouble(), (p[1] as num).toDouble()]);
      }
    }
  }

  Future<void> _sendPreAlert() async {
    _preAvisoEnviado = true;
    if (await Vibration.hasVibrator()) {
      await Vibration.vibrate(pattern: [0, 400, 200, 400]);
    }
  }

  Future<void> _ajustarIntervalo(double distancia) async {
    final nuevoIntervalo = checkIntervalMs(distancia, radioMetros);
    if (nuevoIntervalo == _intervaloMs) return;

    _intervaloMs = nuevoIntervalo;
    await FlutterForegroundTask.updateService(
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(nuevoIntervalo),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  Future<void> _triggerAlarm() async {
    if (_alarmSonando) return;

    _alarmSonando = true;

    try {
      await Alarm.stop(_alarmId);
      final programada = await Alarm.set(
        alarmSettings: AlarmSettings(
          id: _alarmId,
          dateTime: DateTime.now().add(const Duration(seconds: 1)),
          assetAudioPath: 'assets/alarm.mp3',
          loopAudio: true,
          vibrate: true,
          warningNotificationOnKill: true,
          androidFullScreenIntent: true,
          volumeSettings: VolumeSettings.fixed(
            volume: 1.0,
            volumeEnforced: true,
            showSystemUI: false,
          ),
          notificationSettings: const NotificationSettings(
            title: 'Duerme Metropolitano',
            body: '¡Llegaste al destino! Pulsa detener para apagar la alarma.',
            stopButton: 'Detener',
          ),
        ),
      );
      if (!programada) throw StateError('La alarma no se pudo programar');
    } catch (e) {
      _alarmSonando = false;
      FlutterForegroundTask.updateService(
        notificationTitle: 'Duerme Metropolitano',
        notificationText: '¡Llegaste al destino! El audio no pudo iniciarse: $e',
      );
      return;
    }
    FlutterForegroundTask.updateService(
      notificationTitle: 'Duerme Metropolitano',
      notificationText: '¡Llegaste al destino! La alarma está activa.',
    );
  }

  @override
  Future<void> onRepeatEvent(DateTime timestamp) async {
    if (destinoLat == null || destinoLng == null) {
      FlutterForegroundTask.updateService(
        notificationTitle: 'Duerme Metropolitano',
        notificationText: 'ERROR: no se guardó el destino',
      );
      return;
    }

    double distancia;
    try {
      final posicion = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );

      distancia = Geolocator.distanceBetween(
        posicion.latitude,
        posicion.longitude,
        destinoLat!,
        destinoLng!,
      );

      _ruta.add([posicion.latitude, posicion.longitude]);
      await FlutterForegroundTask.saveData(key: 'ruta', value: jsonEncode(_ruta));

      // Actualiza el texto de la notificación persistente.
      // Este texto es tu forma de "debuggear" sin logs: si ves la distancia
      // bajando en tiempo real, el tracking sí funciona.
      final metros = distancia.toStringAsFixed(0);
      final String texto;
      if (_alarmSonando) {
        texto = '¡Llegaste al destino! ($metros m)';
      } else if (distancia <= radioMetros + distanciaPreAvisoMetros) {
        texto = 'Ya casi llegas · Distancia al destino: $metros m';
      } else {
        texto = 'Distancia al destino: $metros m';
      }
      FlutterForegroundTask.updateService(
        notificationTitle: 'Duerme Metropolitano',
        notificationText: texto,
      );
    } catch (e) {
      // Ya NO se traga el error: lo muestra en la notificación para que puedas verlo.
      FlutterForegroundTask.updateService(
        notificationTitle: 'Duerme Metropolitano',
        notificationText: 'ERROR ubicación: $e',
      );
      return;
    }

    if (shouldTriggerAlarm(distancia, radioMetros, _alarmSonando)) {
      await _triggerAlarm();
    } else if (shouldSendPreAlert(distancia, radioMetros, _preAvisoEnviado)) {
      await _sendPreAlert();
    }

    await _ajustarIntervalo(distancia);
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {
    await Alarm.stop(_alarmId);
  }

  // Se llama cuando el usuario toca la notificación (opcional para el MVP).
  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }
}
