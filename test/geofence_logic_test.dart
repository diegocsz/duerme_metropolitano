import 'package:flutter_test/flutter_test.dart';
import 'package:duerme_metropolitano/geofence_task_handler.dart';

void main() {
  test('debe disparar la alarma al entrar dentro del radio', () {
    expect(shouldTriggerAlarm(50, 100, false), isTrue);
  });

  test('no debe disparar la alarma si ya está activa', () {
    expect(shouldTriggerAlarm(50, 100, true), isFalse);
  });

  test('no debe disparar la alarma si está fuera del radio', () {
    expect(shouldTriggerAlarm(150, 100, false), isFalse);
  });

  test('debe disparar la alarma justo en el borde del radio', () {
    expect(shouldTriggerAlarm(100, 100, false), isTrue);
  });

  group('pre-aviso', () {
    test('se envía al entrar en la franja antes del radio', () {
      expect(shouldSendPreAlert(1500, 500, false), isTrue);
    });

    test('no se envía si todavía estás lejos', () {
      expect(shouldSendPreAlert(2500, 500, false), isFalse);
    });

    test('no se envía dentro del radio (ahí suena la alarma)', () {
      expect(shouldSendPreAlert(400, 500, false), isFalse);
    });

    test('no se repite si ya se envió', () {
      expect(shouldSendPreAlert(1500, 500, true), isFalse);
    });
  });

  group('intervalo de revisión', () {
    test('lejos del destino revisa cada minuto', () {
      expect(checkIntervalMs(10000, 500), 60000);
    });

    test('a distancia media revisa cada 20 segundos', () {
      expect(checkIntervalMs(3000, 500), 20000);
    });

    test('cerca del destino revisa cada 5 segundos', () {
      expect(checkIntervalMs(1000, 500), 5000);
    });
  });
}
