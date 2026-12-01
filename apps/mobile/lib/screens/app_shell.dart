import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/catalogue_repository.dart';
import '../data/app_content_repository.dart';
import '../data/push_notification_service.dart';
import '../data/catalogue_models.dart';
import 'home_screen.dart';
import 'products_screen.dart';
import 'requests_screen.dart';
import 'support_screen.dart';
import 'account_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  int _catalogueRefreshVersion = 0;
  String? _selectedCategorySlug;
  final CatalogueRepository _catalogue = CatalogueRepository();
  late Future<List<ProductCategory>> _categories = _catalogue.getCategories();
  late Future<Map<String, dynamic>> _appContent = AppContentRepository()
      .loadPublished();
  late Future<ProductPageData> _homepageProducts = _loadHomepageProducts();
  late Future<List<Map<String, dynamic>>> _knowledge = AppContentRepository()
      .loadPublishedKnowledge();
  StreamSubscription<String>? _notificationTapSubscription;

  @override
  void initState() {
    super.initState();
    _notificationTapSubscription = PushNotificationService
        .instance
        .notificationTaps
        .listen(_openNotificationDestination);
    unawaited(PushNotificationService.instance.initializeForSignedInUser());
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_enableNotificationsByDefault()),
    );
  }

  /// Notifications are on by default. Where Android already allows them
  /// (Android 12 and older, or permission granted earlier) the device is
  /// registered silently; otherwise a short explanation is shown once before
  /// Android's own permission prompt.
  Future<void> _enableNotificationsByDefault() async {
    final service = PushNotificationService.instance;
    try {
      if (!await service.shouldEnableByDefault()) return;
      if (!await service.isNotificationPermissionGranted) {
        if (!mounted) return;
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(Icons.notifications_active_outlined, size: 32),
            title: const Text('Stay updated'),
            content: const Text(
              'Get instant updates on your service requests and quotations, '
              'plus important announcements from EnerTech. You can turn this '
              'off anytime in Account.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Not now'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Turn on'),
              ),
            ],
          ),
        );
        await service.markDefaultHandled();
        if (accepted != true) return;
      } else {
        await service.markDefaultHandled();
      }
      await service.enableNotifications();
    } catch (error) {
      debugPrint('Default notification setup note: $error');
    }
  }

  void _openNotificationDestination(String destination) {
    if (!mounted) return;
    final index = switch (destination) {
      'products' => 1,
      'requests' => 2,
      'support' => 3,
      'account' => 4,
      _ => 0,
    };
    setState(() => _selectedIndex = index);
  }

  @override
  void dispose() {
    unawaited(_notificationTapSubscription?.cancel());
    super.dispose();
  }

  Future<void> _refreshCatalogueAndHome() async {
    final nextCategories = _catalogue.getCategories();
    final nextContent = AppContentRepository().loadPublished();
    final nextKnowledge = AppContentRepository().loadPublishedKnowledge();
    setState(() {
      _categories = nextCategories;
      _appContent = nextContent;
      _knowledge = nextKnowledge;
      _homepageProducts = _loadHomepageProductsFrom(nextContent);
      _catalogueRefreshVersion++;
    });
    try {
      await Future.wait([nextCategories, nextContent, _homepageProducts]);
    } catch (_) {}
  }

  Future<ProductPageData> _loadHomepageProducts() =>
      _loadHomepageProductsFrom(_appContent);

  Future<ProductPageData> _loadHomepageProductsFrom(
    Future<Map<String, dynamic>> contentFuture,
  ) async {
    final content = await contentFuture;
    final home = content['home'];
    final selected = home is Map && home['featured_product_ids'] is List
        ? (home['featured_product_ids'] as List)
              .map((value) => value.toString())
              .toList(growable: false)
        : const <String>[];
    final sources = home is Map ? home['featured_product_category_ids'] : null;
    return _catalogue.getProducts(
      productIds: selected,
      collectionIds: sources is List
          ? sources.whereType<String>().toList()
          : const [],
      limit: 300,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        onNavigate: (index) => setState(() {
          if (index == 1) _selectedCategorySlug = null;
          _selectedIndex = index;
        }),
        onOpenCategory: (slug) => setState(() {
          _selectedCategorySlug = slug;
          _selectedIndex = 1;
        }),
        onRefresh: _refreshCatalogueAndHome,
        appContent: _appContent,
        catalogue: _catalogue,
        categories: _categories,
        products: _homepageProducts,
      ),
      ProductsScreen(
        repository: _catalogue,
        selectedCategorySlug: _selectedCategorySlug,
        refreshVersion: _catalogueRefreshVersion,
      ),
      RequestsScreen(
        onNavigate: (index) => setState(() => _selectedIndex = index),
      ),
      SupportScreen(
        appContent: _appContent,
        knowledge: _knowledge,
        onNavigate: (index) => setState(() {
          if (index == 1) _selectedCategorySlug = null;
          _selectedIndex = index;
        }),
      ),
      const AccountScreen(),
    ];
    // Android Back on any tab other than Home returns to Home instead of
    // closing the app. Back on Home exits as usual. Screens pushed on top of
    // the shell (product detail, forms) keep their normal Back behaviour.
    return PopScope(
      canPop: _selectedIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectedIndex != 0) setState(() => _selectedIndex = 0);
      },
      child: _shell(pages),
    );
  }

  Widget _shell(List<Widget> pages) {
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: _selectedIndex, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view_rounded),
            label: 'Products',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment_rounded),
            label: 'Requests',
          ),
          NavigationDestination(
            icon: Icon(Icons.headset_mic_outlined),
            selectedIcon: Icon(Icons.headset_mic_rounded),
            label: 'Support',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}
