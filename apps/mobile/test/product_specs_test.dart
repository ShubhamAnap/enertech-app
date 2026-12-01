import 'package:enertech_customer/data/product_specs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProductKeySpecs.parse', () {
    test('reads rating, phase and DC voltage from published attributes', () {
      final specs = ProductKeySpecs.parse({
        'Rating': ['10 kVA'],
        'Phase': ['Single Phase'],
        'DC Voltage': ['120 V DC'],
      });
      expect(specs.ratingUnit, 'kVA');
      expect(specs.ratingMin, 10);
      expect(specs.singlePhase, isTrue);
      expect(specs.threePhase, isFalse);
      expect(specs.dcVolts, {120});
      expect(specs.chips, ['10 kVA', 'Single phase', '120 V DC']);
    });

    test('handles rating ranges and kW units', () {
      final specs = ProductKeySpecs.parse({'Rating': ['100–215 kW']});
      expect(specs.ratingUnit, 'kW');
      expect(specs.ratingMin, 100);
      expect(specs.ratingMax, 215);
      expect(specs.ratingLabel, '100–215 kW');
    });

    test('falls back to the product name for the rating', () {
      final specs = ProductKeySpecs.parse(const {}, name: '100KVA 240V Industrial Inverter');
      expect(specs.ratingLabel, '100 kVA');
    });

    test('normalises the many phase formats', () {
      bool single(String v) => ProductKeySpecs.parse({'Phase': [v]}).singlePhase;
      bool three(String v) => ProductKeySpecs.parse({'Phase': [v]}).threePhase;
      expect(three('Three Phase'), isTrue);
      expect(three('3-Phase'), isTrue);
      expect(three('4-Wire'), isTrue);
      expect(single('3-Phase'), isFalse);
      expect(single('1-Phase In / 1-Phase Out'), isTrue);
      expect(three('1-Phase In / 1-Phase Out'), isFalse);
      expect(single('3-Phase In / 1-Phase Out'), isTrue);
      expect(three('3-Phase In / 1-Phase Out'), isTrue);
      expect(single('1P-1P / 3P-3P'), isTrue);
      expect(three('1P-1P / 3P-3P'), isTrue);
      expect(single('1-1 / 3-3 Phase'), isTrue);
      expect(three('1-1 / 3-3 Phase'), isTrue);
    });

    test('reads multi-voltage DC values', () {
      final specs = ProductKeySpecs.parse({'DC Voltage': ['24/48/110/200 V DC']});
      expect(specs.dcVolts, {24, 48, 110, 200});
    });
  });

  group('ProductFilters', () {
    final tenKva = ProductKeySpecs.parse({
      'Rating': ['10 kVA'],
      'Phase': ['Single Phase'],
      'DC Voltage': ['120 V DC'],
    });
    final range = ProductKeySpecs.parse({'Rating': ['5–300 kVA'], 'Phase': ['Three Phase']});
    final kw = ProductKeySpecs.parse({'Rating': ['50 kW']});

    test('empty filters match everything', () {
      expect(const ProductFilters().matches(tenKva), isTrue);
    });

    test('unit filter', () {
      expect(const ProductFilters(unit: 'kW').matches(kw), isTrue);
      expect(const ProductFilters(unit: 'kW').matches(tenKva), isFalse);
    });

    test('rating bands use overlap', () {
      expect(const ProductFilters(bands: {0}).matches(tenKva), isTrue);
      expect(const ProductFilters(bands: {1}).matches(tenKva), isFalse);
      expect(const ProductFilters(bands: {3}).matches(range), isTrue);
      expect(const ProductFilters(bands: {0}).matches(range), isTrue);
    });

    test('phase and voltage filters', () {
      expect(const ProductFilters(phase: PhaseFilter.single).matches(tenKva), isTrue);
      expect(const ProductFilters(phase: PhaseFilter.three).matches(tenKva), isFalse);
      expect(const ProductFilters(dcVolts: {120, 240}).matches(tenKva), isTrue);
      expect(const ProductFilters(dcVolts: {240}).matches(tenKva), isFalse);
      expect(const ProductFilters(dcVolts: {240}).matches(range), isFalse);
    });

    test('active count', () {
      const filters = ProductFilters(unit: 'kVA', bands: {0, 1}, phase: PhaseFilter.three);
      expect(filters.activeCount, 4);
    });
  });
}
