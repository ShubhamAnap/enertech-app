/// Normalised key specifications parsed from the published WooCommerce
/// attributes (`Rating`, `Phase`, `DC Voltage`), with the product name as a
/// fallback for the power rating.
class ProductKeySpecs {
  const ProductKeySpecs({
    this.ratingUnit,
    this.ratingMin,
    this.ratingMax,
    this.ratingLabel,
    this.singlePhase = false,
    this.threePhase = false,
    this.dcVolts = const {},
  });

  /// `kVA` or `kW`.
  final String? ratingUnit;
  final double? ratingMin;
  final double? ratingMax;
  final String? ratingLabel;
  final bool singlePhase;
  final bool threePhase;
  final Set<int> dcVolts;

  bool get hasRating => ratingUnit != null && ratingMin != null;

  String? get phaseLabel => singlePhase && threePhase
      ? '1 & 3 phase'
      : singlePhase
      ? 'Single phase'
      : threePhase
      ? 'Three phase'
      : null;

  String? get dcLabel {
    if (dcVolts.isEmpty) return null;
    final values = dcVolts.toList()..sort();
    return '${values.join('/')} V DC';
  }

  /// Short chips shown on product cards and detail headers.
  List<String> get chips => [
    if (ratingLabel != null) ratingLabel!,
    if (phaseLabel != null) phaseLabel!,
    if (dcLabel != null) dcLabel!,
  ];

  static final _ratingPattern = RegExp(
    r'(\d+(?:\.\d+)?)\s*(?:(?:–|—|-|to)\s*(\d+(?:\.\d+)?))?\s*(kva|kw)\b',
    caseSensitive: false,
  );
  static final _number = RegExp(r'\d+(?:\.\d+)?');

  factory ProductKeySpecs.parse(Map<String, dynamic> specifications, {String name = ''}) {
    String joined(String key) {
      for (final entry in specifications.entries) {
        if (entry.key.trim().toLowerCase() != key) continue;
        final value = entry.value;
        if (value is List) return value.map((item) => '$item').join(' / ');
        return value?.toString() ?? '';
      }
      return '';
    }

    String? unit;
    double? minimum;
    double? maximum;
    String? label;
    final ratingSource = joined('rating').isNotEmpty ? joined('rating') : name;
    final match = _ratingPattern.firstMatch(ratingSource);
    if (match != null) {
      unit = match.group(3)!.toLowerCase() == 'kw' ? 'kW' : 'kVA';
      minimum = double.parse(match.group(1)!);
      maximum = match.group(2) == null ? minimum : double.parse(match.group(2)!);
      if (maximum < minimum) {
        final swap = minimum;
        minimum = maximum;
        maximum = swap;
      }
      label = minimum == maximum
          ? '${_formatNumber(minimum)} $unit'
          : '${_formatNumber(minimum)}–${_formatNumber(maximum)} $unit';
    }

    final phase = joined('phase').toLowerCase();
    final single = phase.contains('single') ||
        RegExp(r'(^|[^0-9])1\s*-?\s*(phase|ph|p)\b').hasMatch(phase) ||
        RegExp(r'(^|[^0-9])[13]\s*-\s*1\b').hasMatch(phase);
    final three = phase.contains('three') ||
        phase.contains('4-wire') ||
        RegExp(r'(^|[^0-9])3\s*-?\s*(phase|ph|p)\b').hasMatch(phase) ||
        RegExp(r'(^|[^0-9])3\s*-\s*[13]\b').hasMatch(phase);

    final dc = joined('dc voltage');
    final volts = <int>{
      for (final item in _number.allMatches(dc))
        if ((double.tryParse(item.group(0)!) ?? 0) > 0) double.parse(item.group(0)!).round(),
    };

    return ProductKeySpecs(
      ratingUnit: unit,
      ratingMin: minimum,
      ratingMax: maximum,
      ratingLabel: label,
      singlePhase: single,
      threePhase: three,
      dcVolts: volts,
    );
  }

  static String _formatNumber(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
}

/// A power band in the filter sheet. [low] is exclusive except for the first
/// band; [high] is inclusive. A product rating range overlaps the band when
/// any part of it falls inside.
class RatingBand {
  const RatingBand(this.label, this.low, this.high);
  final String label;
  final double low;
  final double high;

  bool matches(ProductKeySpecs specs) {
    if (!specs.hasRating) return false;
    final min = specs.ratingMin!;
    final max = specs.ratingMax!;
    final aboveLow = low == 0 ? max >= 0 : max > low;
    return aboveLow && min <= high;
  }
}

const ratingBands = <RatingBand>[
  RatingBand('Up to 10', 0, 10),
  RatingBand('10–30', 10, 30),
  RatingBand('30–100', 30, 100),
  RatingBand('Above 100', 100, double.infinity),
];

enum PhaseFilter { single, three }

class ProductFilters {
  const ProductFilters({
    this.unit,
    this.bands = const {},
    this.phase,
    this.dcVolts = const {},
  });

  /// `kVA` or `kW`; null means any unit.
  final String? unit;
  final Set<int> bands;
  final PhaseFilter? phase;
  final Set<int> dcVolts;

  int get activeCount =>
      (unit != null ? 1 : 0) + bands.length + (phase != null ? 1 : 0) + dcVolts.length;
  bool get isEmpty => activeCount == 0;

  ProductFilters copyWith({
    String? unit,
    bool clearUnit = false,
    Set<int>? bands,
    PhaseFilter? phase,
    bool clearPhase = false,
    Set<int>? dcVolts,
  }) => ProductFilters(
    unit: clearUnit ? null : (unit ?? this.unit),
    bands: bands ?? this.bands,
    phase: clearPhase ? null : (phase ?? this.phase),
    dcVolts: dcVolts ?? this.dcVolts,
  );

  bool matches(ProductKeySpecs specs) {
    if (unit != null && specs.ratingUnit != unit) return false;
    if (bands.isNotEmpty &&
        !bands.any((index) => index >= 0 && index < ratingBands.length && ratingBands[index].matches(specs))) {
      return false;
    }
    if (phase == PhaseFilter.single && !specs.singlePhase) return false;
    if (phase == PhaseFilter.three && !specs.threePhase) return false;
    if (dcVolts.isNotEmpty && !specs.dcVolts.any(dcVolts.contains)) return false;
    return true;
  }
}
