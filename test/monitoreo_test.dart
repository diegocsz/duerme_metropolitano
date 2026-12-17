import 'package:duerme_metropolitano/estaciones.dart';
import 'package:duerme_metropolitano/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('las 24 estaciones tienen destinos únicos y recuperables', () {
    expect(estacionesC, hasLength(24));
    for (final estacion in estacionesC) {
      expect(estacionEn(estacion.punto), estacion);
    }
  });

  testWidgets('elegir Canadá, reintentar el inicio y confirmar la detención', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'favoritos': '[{"nombre":"Casa","lat":-12.08,"lng":-77.03,"radio":800}]',
    });
    final canales = tester.binding.defaultBinaryMessenger;
    canales.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async {
        if (call.method == 'requestPermissions') {
          return {for (final permiso in call.arguments as List) permiso: 0};
        }
        return 1; // Permiso concedido al activar el monitoreo.
      },
    );
    canales.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      (call) async => true,
    );
    canales.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator_updates'),
      (call) async => null,
    );

    var activo = false;
    var inicios = 0;
    var detenciones = 0;
    canales.setMockMethodCallHandler(
      const MethodChannel('flutter_foreground_task/methods'),
      (call) async {
        switch (call.method) {
          case 'isRunningService':
            return activo;
          case 'startService':
            if (++inicios == 1) throw PlatformException(code: 'inicio');
            activo = true;
          case 'stopService':
            if (++detenciones == 1) throw PlatformException(code: 'detencion');
            activo = false;
        }
        return null;
      },
    );

    Future<void> pulsar(String texto) async {
      await tester.tap(find.text(texto));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    await pulsar('Elegir estación');
    await tester.enterText(find.byType(TextField), 'canada');
    await tester.pumpAndSettle();
    await pulsar('Canadá');
    expect(find.text('Canadá'), findsOneWidget);

    await pulsar('Activar alarma');
    expect(inicios, 1);
    expect(find.textContaining('No se pudo iniciar'), findsOneWidget);
    expect(find.text('Detener monitoreo'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await pulsar('Activar alarma');
    expect(activo, isTrue);
    expect(find.text('Canadá'), findsOneWidget);
    final punto = estacionesC.singleWhere((e) => e.nombre == 'Canadá').punto;
    expect(
      await FlutterForegroundTask.getData<double>(key: 'lat'),
      punto.latitude,
    );
    expect(
      await FlutterForegroundTask.getData<double>(key: 'lng'),
      punto.longitude,
    );

    await pulsar('Detener monitoreo');
    expect(find.textContaining('sigue activo'), findsOneWidget);
    expect(find.text('Activar alarma'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await pulsar('Detener monitoreo');
    expect(activo, isFalse);
    expect(find.text('Activar alarma'), findsOneWidget);

    await pulsar('Guardar destino');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Canadá',
    );
    await tester.enterText(find.byType(TextField), 'Trabajo');
    await pulsar('Guardar');
    await pulsar('Casa');
    expect(find.text('Elegir estación'), findsOneWidget);
    expect(find.text('800 m'), findsOneWidget);
    await pulsar('Trabajo');
    expect(find.text('Canadá'), findsOneWidget);
    expect(find.text('500 m'), findsOneWidget);
    await tester.tapAt(
      tester.getCenter(find.byType(FlutterMap)) + const Offset(80, 0),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Elegir estación'), findsOneWidget);
  });
}
