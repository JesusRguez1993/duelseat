import 'package:duelseat/services/catalog_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normaliza nombres para buscar', () {
    expect(CatalogService.normalize('Café  Botín'), 'cafe botin');
    expect(CatalogService.normalize("L'Àpat & Cía."), 'l apat cia');
    expect(CatalogService.normalize('Ñam-Ñam 2'), 'nam nam 2');
  });
}
