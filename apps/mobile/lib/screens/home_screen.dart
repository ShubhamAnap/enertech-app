import 'package:material_ui/material_ui.dart';

import '../data/catalogue_models.dart';
import '../data/catalogue_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/app_components.dart';
import 'product_detail_screen.dart';
import 'service_request_screen.dart';
import 'warranty_amc_screen.dart';
import 'solution_finder_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onNavigate,
    required this.onOpenCategory,
    required this.appContent,
    required this.catalogue,
    required this.categories,
    required this.products,
    this.onRefresh,
  });
  final ValueChanged<int> onNavigate;
  final ValueChanged<String> onOpenCategory;
  final Future<void> Function()? onRefresh;
  final Future<Map<String, dynamic>> appContent;
  final CatalogueRepository catalogue;
  final Future<List<ProductCategory>> categories;
  final Future<ProductPageData> products;

  void _openSolutionFinder(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SolutionFinderScreen()),
    );
  }

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  static Map<dynamic, dynamic> _home(AsyncSnapshot<Map<String, dynamic>> snapshot) =>
      snapshot.data?['home'] is Map
      ? snapshot.data!['home'] as Map
      : const <String, dynamic>{};

  static bool _sectionVisible(Map<dynamic, dynamic> home, String key) {
    final visibleRaw = home['visible_sections'];
    if (visibleRaw is! List) return true;
    return visibleRaw.map((item) => item.toString()).contains(key);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh ?? () async {},
    child: FutureBuilder<Map<String, dynamic>>(
      future: appContent,
      builder: (context, snapshot) {
        final home = _home(snapshot);
        String text(String field, String fallback) =>
            home[field] is String && (home[field] as String).trim().isNotEmpty
            ? (home[field] as String).trim()
            : fallback;
        final ctaTarget = home['hero_cta_target'] as String? ?? 'solution_finder';
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              sliver: SliverList.list(
                children: [
                  Row(
                    children: [
                      Image.asset(
                        'assets/brand/enertech_logo.png',
                        width: 124,
                        height: 40,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        semanticLabel: 'EnerTech',
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Help and support',
                        onPressed: () => onNavigate(3),
                        icon: const Icon(Icons.headset_mic_outlined, color: AppColors.ink),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Semantics(
                    button: true,
                    label: 'Search products',
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onNavigate(1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.search_rounded, size: 21, color: AppColors.muted),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  text('search_hint', 'Search products, models, applications…'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppColors.muted, fontSize: 14),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_sectionVisible(home, 'categories')) _featuredCategories(context, home),
                  const SizedBox(height: 22),
                  _HeroBanner(
                    title: text('hero_title', 'Not sure which product fits?'),
                    description: text(
                      'hero_description',
                      'Answer a few questions and our engineers will recommend the right solution.',
                    ),
                    buttonLabel: text('hero_cta_label', 'Find the right solution'),
                    onPressed: () => ctaTarget == 'products'
                        ? onNavigate(1)
                        : ctaTarget == 'support'
                        ? onNavigate(3)
                        : _openSolutionFinder(context),
                  ),
                  const SizedBox(height: 22),
                  SectionTitle(title: text('intent_section_title', 'Need help with equipment?')),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: IntentCard(
                          icon: Icons.build_circle_outlined,
                          title: text('support_card_title', 'Report a problem'),
                          subtitle: text('support_card_subtitle', 'Raise a service request'),
                          onTap: () => _open(context, const ServiceRequestScreen()),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: IntentCard(
                          icon: Icons.verified_outlined,
                          title: 'Warranty & AMC',
                          subtitle: 'Register or renew cover',
                          onTap: () => _open(context, const WarrantyAmcScreen()),
                        ),
                      ),
                    ],
                  ),
                  _cmsSections(context, home),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _cmsSections(BuildContext context, Map<dynamic, dynamic> home) {
    final defaults = [
      'categories',
      'featured_products',
      'requests',
      'announcements',
    ];
    final visibleRaw = home['visible_sections'];
    final visible = visibleRaw is List
        ? visibleRaw.map((item) => item.toString()).toSet()
        : defaults.toSet();
    final orderRaw = home['section_order'];
    final order = orderRaw is List
        ? orderRaw.map((item) => item.toString()).toList()
        : [...defaults, 'announcements'];
    final sectionWidgets = <Widget>[];
    for (final key in order) {
      if (!visible.contains(key)) continue;
      switch (key) {
        case 'categories':
          // Rendered directly below search so categories stay above the fold.
          break;
        case 'featured_products':
          sectionWidgets.add(_featuredProducts(context, home));
          break;
        case 'requests':
          sectionWidgets.add(_requestsShortcut(context));
          break;
        case 'announcements':
          if (home['announcement_visible'] == true &&
              ((home['announcement_title'] as String?)?.isNotEmpty ?? false)) {
            sectionWidgets.add(
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: NoticeCard(
                  message:
                      '${home['announcement_title']} ${home['announcement_body'] ?? ''}',
                ),
              ),
            );
          }
          break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sectionWidgets,
    );
  }

  Widget _featuredCategories(
    BuildContext context,
    Map<dynamic, dynamic> home,
  ) => FutureBuilder<List<ProductCategory>>(
    future: categories,
    builder: (context, snapshot) {
      final idsRaw = home['featured_category_ids'];
      final ids = idsRaw is List
          ? idsRaw.map((item) => item.toString()).toSet()
          : <String>{};
      final values = (snapshot.data ?? const <ProductCategory>[])
          .where((category) => ids.isEmpty || ids.contains(category.id))
          .take(8)
          .toList();
      return Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(
              title: 'Browse by category',
              actionLabel: 'All products',
              onAction: () => onNavigate(1),
            ),
            const SizedBox(height: 8),
            if (snapshot.connectionState == ConnectionState.waiting)
              const LinearProgressIndicator(minHeight: 2)
            else if (values.isEmpty)
              const NoticeCard(
                message: 'Product categories will appear here once published.',
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 600 ? 4 : 2;
                  final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final category in values)
                        SizedBox(
                          width: width,
                          child: _CategoryTile(
                            category: category,
                            onTap: () => onOpenCategory(category.slug),
                          ),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
      );
    },
  );

  Widget _featuredProducts(BuildContext context, Map<dynamic, dynamic> home) =>
      FutureBuilder<List<dynamic>>(
        future: Future.wait([products, categories]),
        builder: (context, snapshot) {
          final pageData = snapshot.data != null ? snapshot.data![0] as ProductPageData : null;
          final catList = snapshot.data != null ? snapshot.data![1] as List<ProductCategory> : const <ProductCategory>[];
          final sourceIds = home['featured_product_category_ids'];
          final sources = sourceIds is List ? sourceIds.whereType<String>().toList() : <String>[];
          final catById = {for (final cat in catList) cat.id: cat};
          ProductCategory? collection(ProductSummary product) {
            for (final id in sources) {
              if (product.categoryIds.contains(id) && catById.containsKey(id)) return catById[id];
            }
            return catById[product.categoryId];
          }
          final singleSource = sources.length == 1 ? catById[sources.first] : null;
          final heading = home['featured_products_title']?.toString().trim() ?? '';
          final idsRaw = home['featured_product_ids'];
          final ids = idsRaw is List
              ? idsRaw.map((item) => item.toString()).toSet()
              : <String>{};
          final values = (pageData?.items ?? const <ProductSummary>[])
              .where((product) => ids.isEmpty || ids.contains(product.id))
              .take(6)
              .toList();
          return Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle(
                  title: heading.isEmpty ? 'Featured products' : heading,
                  actionLabel: 'View all',
                  onAction: () => singleSource == null ? onNavigate(1) : onOpenCategory(singleSource.slug),
                ),
                const SizedBox(height: 9),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator(minHeight: 2)
                else if (values.isEmpty)
                  const NoticeCard(
                    message: 'Featured products will appear here when products are published and selected in the CMS.',
                  ),
                for (final product in values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        leading: product.imageUrl == null
                            ? const Icon(
                                Icons.bolt_rounded,
                                color: AppColors.blue,
                              )
                            : Image.network(
                                product.imageUrl!,
                                width: 46,
                                height: 46,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => const Icon(
                                  Icons.bolt_rounded,
                                  color: AppColors.blue,
                                ),
                              ),
                        title: Text(
                          product.name,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          collection(product)?.name ?? product.summary ?? product.modelCode ??
                              'Published product',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ProductDetailScreen(
                              repository: catalogue,
                              product: product,
                              category: collection(product)?.name ?? 'Product',
                              categorySlug: collection(product)?.slug,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );

  Widget _requestsShortcut(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Your requests',
          actionLabel: 'View all',
          onAction: () => onNavigate(2),
        ),
        const SizedBox(height: 8),
        Card(
          child: InkWell(
            onTap: () => onNavigate(2),
            borderRadius: BorderRadius.circular(15),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 15, vertical: 14),
              child: Row(
                children: [
                  Icon(
                    Icons.assignment_outlined,
                    color: AppColors.blue,
                    size: 23,
                  ),
                  SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Track enquiries and service',
                          style: TextStyle(
                            color: AppColors.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'View request status and updates.',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});
  final ProductCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const fallback = Icon(Icons.grid_view_rounded, color: AppColors.blue, size: 22);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF2F6FA),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: category.imageUrl == null
                    ? fallback
                    : Image.network(
                        category.imageUrl!,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => fallback,
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (category.productCount > 0) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${category.productCount} ${category.productCount == 1 ? 'product' : 'products'}',
                        style: const TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.title,
    required this.description,
    required this.buttonLabel,
    required this.onPressed,
  });
  final String title;
  final String description;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF173B64), Color(0xFF102C4D)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  height: 1.25,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.bolt_rounded, color: Color(0xFF7FD3EA)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          description,
          style: const TextStyle(color: Color(0xFFD3E0EC), fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: AppColors.navy,
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.arrow_forward_rounded, size: 18),
          label: Text(buttonLabel),
        ),
      ],
    ),
  );
}
