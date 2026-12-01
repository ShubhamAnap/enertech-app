import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalogue_models.dart';
import 'customer_profile_repository.dart';

class CatalogueException implements Exception {
  const CatalogueException(this.message);
  final String message;
  @override
  String toString() => message;
}

class CatalogueRepository {
  CatalogueRepository({String? baseUrl}) : _baseUrl = baseUrl;

  final String? _baseUrl;

  String get baseUrl => _baseUrl ?? CustomerProfileRepository.effectiveBaseUrl;

  static const String _categoriesCacheKey = 'enertech_cached_categories_v2';
  static const String _productsCacheKey = 'enertech_cached_products_v2';

  Future<List<ProductCategory>> getCategories() async {
    // 1. Try local cache first for instant opening
    List<ProductCategory> cached = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_categoriesCacheKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          cached = decoded
              .map(
                (row) => ProductCategory.fromJson(row as Map<String, dynamic>),
              )
              .toList();
        }
      }
    } catch (_) {}

    // 2. Fetch fresh categories from backend API
    try {
      final json = await _getJson('/catalogue/categories');
      if (json is List<dynamic>) {
        final fresh = json
            .map((row) => ProductCategory.fromJson(row as Map<String, dynamic>))
            .toList(growable: false);
        // A successful empty response is authoritative (for example, all
        // categories were unpublished), so replace stale cached data too.
        unawaited(
          SharedPreferences.getInstance().then(
            (p) => p.setString(_categoriesCacheKey, jsonEncode(json)),
          ),
        );
        return fresh;
      }
    } catch (e) {
      debugPrint('CatalogueRepository.getCategories network note: $e');
    }

    return cached;
  }

  Future<ProductPageData> getProducts({
    String query = '',
    String? category,
    List<String> collectionIds = const [],
    List<String> productIds = const [],
    int limit = 24,
    int offset = 0,
  }) async {
    // 1. Try local cache first for instant display
    List<ProductSummary> cachedProducts = [];
    String? cachedCategoryId;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_productsCacheKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          cachedProducts = ProductPageData.fromJson(decoded).items;
        }
      }
      if (category != null && category.isNotEmpty) {
        final categoriesRaw = prefs.getString(_categoriesCacheKey);
        if (categoriesRaw != null && categoriesRaw.isNotEmpty) {
          final decodedCategories = jsonDecode(categoriesRaw);
          if (decodedCategories is List) {
            for (final row
                in decodedCategories.whereType<Map<String, dynamic>>()) {
              if (row['slug'] == category) {
                cachedCategoryId = row['id'] as String?;
                break;
              }
            }
          }
        }
      }
    } catch (_) {}

    // 2. Fetch fresh products from backend API
    try {
      final json = await _getJson(
        '/catalogue/products',
        queryParameters: {
          'limit': '$limit',
          'offset': '$offset',
          if (collectionIds.isNotEmpty) 'category_ids': collectionIds.join(','),
          if (productIds.isNotEmpty) 'ids': productIds.join(','),
          if (query.trim().isNotEmpty) 'q': query.trim(),
          if (category != null && category.isNotEmpty) 'category': category,
        },
      );
      if (json is Map<String, dynamic>) {
        final freshData = ProductPageData.fromJson(json);
        // A successful empty response must clear old products rather than
        // resurrecting products that were unpublished or filtered out.
        if (offset == 0 && productIds.isEmpty && collectionIds.isEmpty && query.trim().isEmpty && (category == null || category.isEmpty)) {
          unawaited(
            SharedPreferences.getInstance().then(
              (p) => p.setString(_productsCacheKey, jsonEncode(json)),
            ),
          );
        }
        return freshData;
      }
    } catch (e) {
      debugPrint('CatalogueRepository.getProducts network note: $e');
    }

    // 3. If network fails or empty, filter cached real products
    final filtered = cachedProducts.where((p) {
      if (productIds.isNotEmpty && !productIds.contains(p.id)) return false;
      if (collectionIds.isNotEmpty && !p.categoryIds.any(collectionIds.contains)) return false;
      if (category != null &&
          category.isNotEmpty &&
          (cachedCategoryId == null || !p.categoryIds.contains(cachedCategoryId))) {
        return false;
      }
      if (query.trim().isNotEmpty) {
        final q = query.trim().toLowerCase();
        final match =
            p.name.toLowerCase().contains(q) ||
            (p.summary?.toLowerCase().contains(q) ?? false) ||
            (p.modelCode?.toLowerCase().contains(q) ?? false);
        if (!match) return false;
      }
      return true;
    }).toList();

    return ProductPageData(
      items: filtered.skip(offset).take(limit).toList(),
      total: filtered.length,
      fromCache: true,
    );
  }

  Future<ProductDetails> getProduct(String slug, {String? category}) async {
    try {
      final json = await _getJson(
        '/catalogue/products/${Uri.encodeComponent(slug)}',
        queryParameters: {if (category != null) 'category': category},
      );
      if (json is Map<String, dynamic>) {
        if (category == null) unawaited(_syncCachedProductSummary(json));
        return ProductDetails.fromJson(json);
      }
    } catch (e) {
      debugPrint('CatalogueRepository.getProduct network note: $e');
    }

    throw const CatalogueException('Product could not be loaded from server.');
  }

  Future<void> _syncCachedProductSummary(
    Map<String, dynamic> detailJson,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_productsCacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final rawItems = decoded['items'];
      if (rawItems is! List) return;

      final targetId = detailJson['id'];
      final targetSlug = detailJson['slug'];
      var changed = false;
      final updatedItems = rawItems.map((entry) {
        if (entry is Map<String, dynamic> &&
            ((targetId != null && entry['id'] == targetId) ||
                (targetSlug != null && entry['slug'] == targetSlug))) {
          changed = true;
          return <String, dynamic>{
            ...entry,
            if (detailJson.containsKey('category_id'))
              'category_id': detailJson['category_id'],
            if (detailJson.containsKey('category_ids'))
              'category_ids': detailJson['category_ids'],
            if (detailJson.containsKey('documents'))
              'documents': detailJson['documents'],
            if (detailJson.containsKey('catalog_pdf_url'))
              'catalog_pdf_url': detailJson['catalog_pdf_url'],
            if (detailJson.containsKey('price_minor'))
              'price_minor': detailJson['price_minor'],
            if (detailJson.containsKey('stock_status'))
              'stock_status': detailJson['stock_status'],
            if (detailJson.containsKey('stock_quantity'))
              'stock_quantity': detailJson['stock_quantity'],
            if (detailJson.containsKey('summary'))
              'summary': detailJson['summary'],
          };
        }
        return entry;
      }).toList(growable: false);

      if (changed) {
        await prefs.setString(
          _productsCacheKey,
          jsonEncode(<String, dynamic>{...decoded, 'items': updatedItems}),
        );
      }
    } catch (_) {}
  }

  Future<dynamic> _getJson(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final base = Uri.tryParse(baseUrl);
    if (base == null || !base.hasScheme || !base.hasAuthority) {
      throw const CatalogueException(
        'Catalogue connection settings are invalid.',
      );
    }
    final root = base.path.endsWith('/')
        ? base
        : base.replace(path: '${base.path}/');
    final uri = root
        .resolve(path.startsWith('/') ? path.substring(1) : path)
        .replace(queryParameters: queryParameters);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CatalogueException(
          'Catalogue service returned ${response.statusCode}.',
        );
      }
      return jsonDecode(body);
    } finally {
      client.close(force: true);
    }
  }
}
