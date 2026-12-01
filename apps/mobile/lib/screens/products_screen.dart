import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/catalogue_models.dart';
import '../data/catalogue_repository.dart';
import '../data/friendly_errors.dart';
import '../data/product_formatters.dart';
import '../data/product_specs.dart';
import '../theme/app_theme.dart';
import '../widgets/app_components.dart';
import 'product_detail_screen.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({
    super.key,
    required this.repository,
    this.selectedCategorySlug,
    this.refreshVersion = 0,
  });
  final CatalogueRepository repository;
  final String? selectedCategorySlug;
  final int refreshVersion;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  /// The published catalogue is small (well under the API's 500-item cap),
  /// so the current collection/search result is loaded once and the
  /// technical filters run instantly on the device.
  static const _fetchLimit = 500;
  static const _pageSize = 24;
  final _searchController = TextEditingController();
  Timer? _debounce;
  List<ProductCategory> _categories = const [];
  List<ProductSummary> _products = const [];
  ProductFilters _filters = const ProductFilters();
  String? _selectedCategory;
  String? _error;
  bool _fromCache = false;
  int _visibleCount = _pageSize;
  int _requestGeneration = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.selectedCategorySlug;
    _load();
  }

  @override
  void didUpdateWidget(covariant ProductsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedCategorySlug != widget.selectedCategorySlug ||
        oldWidget.refreshVersion != widget.refreshVersion) {
      _selectedCategory = widget.selectedCategorySlug;
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _searchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load() async {
    final generation = ++_requestGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _visibleCount = _pageSize;
    });
    try {
      final results = await Future.wait([
        widget.repository.getCategories(),
        widget.repository.getProducts(
          query: _searchController.text,
          category: _selectedCategory,
          limit: _fetchLimit,
        ),
      ]);
      if (!mounted || generation != _requestGeneration) return;
      final page = results[1] as ProductPageData;
      setState(() {
        _categories = results[0] as List<ProductCategory>;
        _products = page.items;
        _fromCache = page.fromCache;
        _loading = false;
        if (page.fromCache && page.items.isEmpty) _error = offlineMessage;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _error = error is CatalogueException
            ? friendlyServerMessage(
                error.message,
                fallback: 'The catalogue could not load. Please try again.',
              )
            : friendlyError(
                error,
                fallback: 'The catalogue could not load. Please try again.',
              );
        _loading = false;
      });
    }
  }

  void _selectCategory(String? slug) {
    if (_selectedCategory == slug) return;
    setState(() => _selectedCategory = slug);
    _load();
  }

  List<ProductSummary> get _filtered => _filters.isEmpty
      ? _products
      : _products.where((product) => _filters.matches(product.keySpecs)).toList();

  String _categoryName(ProductSummary product) {
    for (final category in _categories) {
      if (category.slug == _selectedCategory && product.categoryIds.contains(category.id)) {
        return category.name;
      }
    }
    for (final category in _categories) {
      if (category.id == product.categoryId) return category.name;
    }
    for (final category in _categories) {
      if (product.categoryIds.contains(category.id)) return category.name;
    }
    return 'Product';
  }

  Future<void> _openFilters() async {
    final voltages = <int>{
      for (final product in _products) ...product.keySpecs.dcVolts,
    }.toList()
      ..sort();
    final result = await showModalBottomSheet<_FilterResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) => _FilterSheet(
        initial: _filters,
        categories: _categories,
        selectedCategory: _selectedCategory,
        voltages: voltages,
        products: _products,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _filters = result.filters;
      _visibleCount = _pageSize;
    });
    if (result.category != _selectedCategory) _selectCategory(result.category);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    final visible = filtered.take(_visibleCount).toList(growable: false);
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            sliver: SliverList.list(
              children: [
                const Text(
                  'Products',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.4,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Filter by rating, phase and battery voltage.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: _searchChanged,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _load(),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded),
                          hintText: 'Search model, kVA, application',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _FilterButton(
                      count: _filters.activeCount,
                      onPressed: _loading && _products.isEmpty ? null : _openFilters,
                    ),
                  ],
                ),
                if (_categories.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: const Text('All products'),
                            selected: _selectedCategory == null,
                            onSelected: (_) => _selectCategory(null),
                          ),
                        ),
                        ..._categories.map(
                          (category) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(category.name),
                              selected: _selectedCategory == category.slug,
                              onSelected: (_) => _selectCategory(category.slug),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (!_filters.isEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final chip in _activeChips())
                        InputChip(
                          label: Text(chip.label),
                          onDeleted: () => setState(() {
                            _filters = chip.remove(_filters);
                            _visibleCount = _pageSize;
                          }),
                          deleteIconColor: AppColors.muted,
                        ),
                      TextButton(
                        onPressed: () => setState(() {
                          _filters = const ProductFilters();
                          _visibleCount = _pageSize;
                        }),
                        child: const Text('Clear all'),
                      ),
                    ],
                  ),
                ],
                if (_fromCache && _products.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _OfflineBanner(onRetry: _load),
                ],
                const SizedBox(height: 14),
                if (!_loading && _error == null)
                  Text(
                    '${filtered.length} ${filtered.length == 1 ? 'product' : 'products'}',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: EmptyState(
                    icon: Icons.wifi_off_rounded,
                    title: 'Catalogue unavailable',
                    message: _error!,
                    actionLabel: 'Try again',
                    onAction: _load,
                  ),
                ),
              ),
            )
          else if (filtered.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: _products.isNotEmpty
                      ? EmptyState(
                          icon: Icons.filter_alt_off_outlined,
                          title: 'No products match these filters',
                          message: 'Remove a filter or choose another rating, phase or voltage.',
                          actionLabel: 'Clear filters',
                          onAction: () => setState(() => _filters = const ProductFilters()),
                        )
                      : EmptyState(
                          icon: Icons.inventory_2_outlined,
                          title: _searchController.text.isEmpty
                              ? 'No products published yet'
                              : 'No matching products',
                          message: _searchController.text.isEmpty
                              ? 'EnerTech’s verified product catalogue will appear here when published.'
                              : 'Try a different model or rating, or describe what you need to our technical team.',
                        ),
                ),
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              sliver: SliverList.separated(
                itemCount: visible.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final product = visible[index];
                  final category = _categoryName(product);
                  return _ProductCard(
                    product: product,
                    category: category,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ProductDetailScreen(
                          categorySlug: _selectedCategory,
                          repository: widget.repository,
                          product: product,
                          category: category,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                child: visible.length < filtered.length
                    ? OutlinedButton.icon(
                        onPressed: () => setState(() => _visibleCount += _pageSize),
                        icon: const Icon(Icons.expand_more_rounded),
                        label: Text('Show more (${filtered.length - visible.length} remaining)'),
                      )
                    : Text(
                        'Showing all ${filtered.length} products',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<_ActiveChip> _activeChips() => [
    if (_filters.unit != null)
      _ActiveChip(_filters.unit!, (f) => f.copyWith(clearUnit: true)),
    for (final band in _filters.bands)
      _ActiveChip(
        '${ratingBands[band].label} ${_filters.unit ?? 'kVA/kW'}',
        (f) => f.copyWith(bands: {...f.bands}..remove(band)),
      ),
    if (_filters.phase != null)
      _ActiveChip(
        _filters.phase == PhaseFilter.single ? 'Single phase' : 'Three phase',
        (f) => f.copyWith(clearPhase: true),
      ),
    for (final volt in _filters.dcVolts)
      _ActiveChip('$volt V DC', (f) => f.copyWith(dcVolts: {...f.dcVolts}..remove(volt))),
  ];
}

class _ActiveChip {
  const _ActiveChip(this.label, this.remove);
  final String label;
  final ProductFilters Function(ProductFilters) remove;
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.count, required this.onPressed});
  final int count;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: count > 0,
    label: Text('$count'),
    backgroundColor: AppColors.blue,
    child: SizedBox(
      height: 52,
      width: 52,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: count > 0 ? const Color(0xFFEAF3FA) : Colors.white,
          side: BorderSide(color: count > 0 ? AppColors.blue : AppColors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: onPressed,
        child: Icon(
          Icons.tune_rounded,
          semanticLabel: count > 0 ? 'Filters, $count active' : 'Filters',
        ),
      ),
    ),
  );
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
    decoration: BoxDecoration(
      color: const Color(0xFFFFFAEB),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFFEDF89)),
    ),
    child: Row(
      children: [
        const Icon(Icons.cloud_off_rounded, size: 18, color: Color(0xFFB54708)),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'You’re offline. Showing saved products — prices and stock may have changed.',
            style: TextStyle(color: Color(0xFF7A2E0E), fontSize: 12, height: 1.35),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

class _FilterResult {
  const _FilterResult(this.filters, this.category);
  final ProductFilters filters;
  final String? category;
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.initial,
    required this.categories,
    required this.selectedCategory,
    required this.voltages,
    required this.products,
  });
  final ProductFilters initial;
  final List<ProductCategory> categories;
  final String? selectedCategory;
  final List<int> voltages;
  final List<ProductSummary> products;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late ProductFilters _filters = widget.initial;
  late String? _category = widget.selectedCategory;

  int get _matchCount => _category != widget.selectedCategory
      ? -1
      : widget.products.where((p) => _filters.matches(p.keySpecs)).length;

  @override
  Widget build(BuildContext context) {
    final count = _matchCount;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Filter products',
                      style: TextStyle(color: AppColors.ink, fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _filters = const ProductFilters();
                      _category = null;
                    }),
                    child: const Text('Reset'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                children: [
                  if (widget.categories.isNotEmpty)
                    _section(
                      'Product type',
                      [
                        _choice('All', _category == null, () => setState(() => _category = null)),
                        for (final category in widget.categories)
                          _choice(
                            category.name,
                            _category == category.slug,
                            () => setState(() => _category = category.slug),
                          ),
                      ],
                    ),
                  _section('Rating unit', [
                    _choice('Any', _filters.unit == null, () => setState(() => _filters = _filters.copyWith(clearUnit: true))),
                    _choice('kVA', _filters.unit == 'kVA', () => setState(() => _filters = _filters.copyWith(unit: 'kVA'))),
                    _choice('kW', _filters.unit == 'kW', () => setState(() => _filters = _filters.copyWith(unit: 'kW'))),
                  ]),
                  _section('Power rating${_filters.unit == null ? '' : ' (${_filters.unit})'}', [
                    for (var index = 0; index < ratingBands.length; index++)
                      FilterChip(
                        label: Text(ratingBands[index].label),
                        selected: _filters.bands.contains(index),
                        onSelected: (selected) => setState(() {
                          final next = {..._filters.bands};
                          selected ? next.add(index) : next.remove(index);
                          _filters = _filters.copyWith(bands: next);
                        }),
                      ),
                  ]),
                  _section('Phase', [
                    _choice('Any', _filters.phase == null, () => setState(() => _filters = _filters.copyWith(clearPhase: true))),
                    _choice('Single phase', _filters.phase == PhaseFilter.single,
                        () => setState(() => _filters = _filters.copyWith(phase: PhaseFilter.single))),
                    _choice('Three phase', _filters.phase == PhaseFilter.three,
                        () => setState(() => _filters = _filters.copyWith(phase: PhaseFilter.three))),
                  ]),
                  if (widget.voltages.isNotEmpty)
                    _section('Battery / DC voltage', [
                      for (final volt in widget.voltages)
                        FilterChip(
                          label: Text('$volt V'),
                          selected: _filters.dcVolts.contains(volt),
                          onSelected: (selected) => setState(() {
                            final next = {..._filters.dcVolts};
                            selected ? next.add(volt) : next.remove(volt);
                            _filters = _filters.copyWith(dcVolts: next);
                          }),
                        ),
                    ]),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(_FilterResult(_filters, _category)),
                child: Text(
                  count < 0
                      ? 'Apply filters'
                      : count == 0
                      ? 'No matching products'
                      : 'Show $count ${count == 1 ? 'product' : 'products'}',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> chips) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(color: AppColors.ink, fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: chips),
      ],
    ),
  );

  Widget _choice(String label, bool selected, VoidCallback onTap) =>
      ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap());
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.category,
    required this.onTap,
  });
  final ProductSummary product;
  final String category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chips = product.keySpecs.chips;
    final hasPdf = product.documents.isNotEmpty ||
        (product.catalogPdfUrl?.startsWith('https://') ?? false);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 76,
                  height: 84,
                  color: const Color(0xFFF2F6FA),
                  padding: const EdgeInsets.all(6),
                  child: product.imageUrl == null
                      ? const Icon(Icons.bolt_rounded, color: AppColors.blue, size: 31)
                      : Image.network(
                          product.imageUrl!,
                          fit: BoxFit.contain,
                          semanticLabel: product.name,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.bolt_rounded,
                            color: AppColors.blue,
                            size: 31,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (chips.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SpecChips(values: chips),
                    ],
                    const SizedBox(height: 9),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (product.priceMinor != null)
                                Text(
                                  formatProductPrice(
                                    priceMinor: product.priceMinor!,
                                    currencyMinorUnit: product.currencyMinorUnit,
                                    currencyCode: product.currencyCode,
                                  ),
                                  style: const TextStyle(
                                    color: AppColors.navy,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              if (product.stockStatus != 'unknown')
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    stockLabel(product.stockStatus),
                                    style: TextStyle(
                                      color: product.stockStatus == 'instock'
                                          ? const Color(0xFF067647)
                                          : AppColors.muted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (hasPdf)
                          const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.picture_as_pdf_outlined, size: 15, color: AppColors.blue),
                                SizedBox(width: 3),
                                Text(
                                  'Brochure',
                                  style: TextStyle(
                                    color: AppColors.blue,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 4, top: 30),
                child: Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
