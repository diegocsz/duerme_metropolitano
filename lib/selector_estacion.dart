import 'package:flutter/material.dart';

import 'estaciones.dart';

class SelectorEstacion extends StatefulWidget {
  const SelectorEstacion({super.key, this.seleccionada});

  final Estacion? seleccionada;

  @override
  State<SelectorEstacion> createState() => _SelectorEstacionState();
}

class _SelectorEstacionState extends State<SelectorEstacion> {
  String _busqueda = '';

  String _normalizar(String texto) => texto
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u');

  @override
  Widget build(BuildContext context) {
    final resultados = estacionesC
        .where((estacion) => _normalizar(estacion.nombre).contains(_busqueda))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Estaciones · Regular C')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar estación',
                  border: OutlineInputBorder(),
                ),
                onChanged: (texto) =>
                    setState(() => _busqueda = _normalizar(texto)),
              ),
            ),
            Expanded(
              child: resultados.isEmpty
                  ? const Center(child: Text('Sin coincidencias en la ruta C'))
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: resultados.length,
                      itemBuilder: (context, index) {
                        final estacion = resultados[index];
                        final seleccionada = estacion == widget.seleccionada;
                        return ListTile(
                          selected: seleccionada,
                          leading: const Icon(Icons.directions_bus_outlined),
                          title: Text(estacion.nombre),
                          trailing: seleccionada
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => Navigator.pop(context, estacion),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
