import 'package:afriomarkets_cust_app/app_config.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:afriomarkets_cust_app/data_model/product_mini_response.dart';
import 'package:afriomarkets_cust_app/data_model/product_details_response.dart';
import 'package:afriomarkets_cust_app/data_model/category_response.dart';
import 'package:afriomarkets_cust_app/data_model/brand_response.dart' hide Meta;
import 'package:afriomarkets_cust_app/data_model/slider_response.dart';
import 'package:afriomarkets_cust_app/data_model/variant_response.dart';
import 'package:afriomarkets_cust_app/helpers/safe_api_helper.dart';
import 'package:afriomarkets_cust_app/helpers/price_helper.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/services/region_service.dart';

/// Central Medusa service — wraps the Medusa v1 storefront API and maps
/// responses to the legacy data models used throughout the app.
class MedusaService {
  static final String _baseUrl = AppConfig.MEDUSA_BASE_URL;
  static const String _storefrontBaseUrl = 'https://www.afriomarkets.com';

  static Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  // ─── Internal caches: stableId(int) → Medusa string IDs ─────────────────
  static final Map<int, String> _stableIdToMedusaId = {};
  static final Map<int, String> _stableIdToStoreId = {};
  static final Map<int, String> _stableIdToDefaultVariantId = {};
  static final Map<int, String> _stableIdToCurrency = {};

  /// Returns region/currency query parameters so Medusa calculates accurate
  /// regional prices (`calculated_price` / `original_price`).
  static Map<String, String> _pricingQueryParams() {
    final regionId = current_region_id.$.isNotEmpty
        ? current_region_id.$
        : (RegionService.currentRegionSync?.id ?? '');
    if (regionId.isNotEmpty && !regionId.startsWith('default_')) {
      return {'region_id': regionId};
    }
    final cartId = medusa_cart_id.$;
    if (cartId.isNotEmpty) {
      return {'cart_id': cartId};
    }
    final currency = RegionService.currencyCodeSync.toLowerCase();
    if (currency.isNotEmpty) {
      return {'currency_code': currency};
    }
    return {};
  }

  static String? getCachedStoreId(int stableId) => _stableIdToStoreId[stableId];
  static String? getCachedDefaultVariantId(int stableId) =>
      _stableIdToDefaultVariantId[stableId];
  static String getCachedCurrency(int stableId) =>
      _stableIdToCurrency[stableId] ?? RegionService.currencyCodeSync;

  /// Throws a descriptive exception if [body] is an HTML response rather than JSON.
  /// This surfaces a clear error via safeApiCall instead of a cryptic FormatException.
  static void _assertJson(http.Response response) {
    final trimmed = response.body.trimLeft();
    if (trimmed.startsWith('<')) {
      final snippet =
          trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed;
      print('[CommerceService] HTML Response detected: $snippet');
      throw Exception(
          'Afriomarkets API returned HTML (status ${response.statusCode}) '
          'for ${response.request?.url}. '
          'Snippet: $snippet');
    }
    if (response.statusCode >= 400) {
      final snippet =
          trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed;
      throw Exception('Afriomarkets API error ${response.statusCode} for '
          '${response.request?.url}: $snippet');
    }
  }


  // ═══════════════════════════════════════════════════════════════════════════
  // Products — mapped to legacy ProductMiniResponse
  // ═══════════════════════════════════════════════════════════════════════════

  /// Fetches products from Medusa `/store/products` and maps to
  /// [ProductMiniResponse] so the rest of the app keeps working unchanged.
  ///
  /// Pass [categoryId] (the Medusa category string ID) to filter by category.
  static Future<ProductMiniResponse> getProductsMapped({
    int page = 1,
    int limit = 20,
    String? categoryId,
    List<String>? brandIds,
    double? minPrice,
    double? maxPrice,
    String? q,
    List<String>? productIds,
  }) async {
    return _getProductsInternal(
      page: page, 
      limit: limit, 
      categoryId: categoryId, 
      brandIds: brandIds,
      minPrice: minPrice,
      maxPrice: maxPrice,
      q: q,
      ids: productIds,
    );
  }

  /// Fetches specific products by their Medusa string IDs.
  static Future<ProductMiniResponse> getProductsByIdsMapped(List<String> ids, {int page = 1, int limit = 20}) async {
    if (ids.isEmpty) return ProductMiniResponse(products: [], success: true, status: 200);
    return _getProductsInternal(page: page, limit: limit, ids: ids);
  }

  static Future<ProductMiniResponse> _getProductsInternal({
    int page = 1,
    int limit = 20,
    String? categoryId,
    List<String>? brandIds,
    double? minPrice,
    double? maxPrice,
    String? q,
    List<String>? ids,
  }) async {
    return safeApiCall(() async {
      final offset = (page - 1) * limit;

      final queryParams = <String, String>{
        'limit': '$limit',
        'offset': '$offset',
        'expand': 'variants,variants.prices,images',
        ..._pricingQueryParams(),
      };

      if (categoryId != null && categoryId.isNotEmpty) {
        queryParams['category_id[]'] = categoryId;
      }
      if (q != null && q.isNotEmpty) queryParams['q'] = q;

      var uri = Uri.parse('$_baseUrl/store/products')
          .replace(queryParameters: queryParams);

      // Handle multiple IDs and Brand IDs (collections) manually
      String url = uri.toString();
      if (ids != null && ids.isNotEmpty) {
        for (var id in ids) {
          url += '&id[]=${Uri.encodeQueryComponent(id)}';
        }
      }
      if (brandIds != null && brandIds.isNotEmpty) {
        for (var bid in brandIds) {
          url += '&collection_id[]=${Uri.encodeQueryComponent(bid)}';
        }
      }
      uri = Uri.parse(url);

      final response = await http.get(uri, headers: _headers);
      _assertJson(response);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final List<dynamic> rawProducts = body['products'] ?? [];
      final int total = (body['count'] as num?)?.toInt() ?? rawProducts.length;

      final products = rawProducts.map((p) {
        final sid = _stableId(p['id']);
        _stableIdToMedusaId[sid] = p['id'].toString();
        final storeId = p['store_id']?.toString() ?? p['store']?['id']?.toString();
        if (storeId != null && storeId.isNotEmpty) {
          _stableIdToStoreId[sid] = storeId;
        }
        final priceInfo = _extractBestPriceInfo(p);
        _stableIdToCurrency[sid] = priceInfo.currencyCode;
        return Product(
          id: sid,
          name: p['title'] ?? '',
          thumbnail_image: p['thumbnail'] ?? '',
          main_price: priceInfo.formattedCalculated,
          stroked_price: priceInfo.formattedOriginal,
          has_discount: priceInfo.hasDiscount,
          rating: 0,
          sales: 0,
          links: null,
        );
      }).toList();

      return ProductMiniResponse(
        products: products,
        success: true,
        status: 200,
        meta: Meta(
          currentPage: page,
          from: offset + 1,
          lastPage: (total / limit).ceil(),
          perPage: limit,
          to: offset + products.length,
          total: total,
        ),
      );
    }, ProductMiniResponse(products: [], success: false, status: 0));
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Product Details — mapped to legacy ProductDetailsResponse
  // ═══════════════════════════════════════════════════════════════════════════

  /// Fetches a single Medusa product by its Medusa string ID and maps it to
  /// the legacy [ProductDetailsResponse] / [DetailedProduct] model.
  static Future<ProductDetailsResponse> getProductDetailsMapped(
      String medusaProductId) async {
    return safeApiCall(() async {
      final uri = Uri.parse('$_baseUrl/store/products/$medusaProductId')
          .replace(queryParameters: {
        'expand': 'variants,variants.prices,images,tags,options,variants.options',
        ..._pricingQueryParams(),
      });
      final response = await http.get(uri, headers: _headers);
      _assertJson(response);

      if (response.statusCode != 200) {
        return ProductDetailsResponse(
            detailed_products: [], success: false, status: response.statusCode);
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final p = body['product'] as Map<String, dynamic>?;
      if (p == null) {
        return ProductDetailsResponse(
            detailed_products: [], success: false, status: 404);
      }

      final sid = _stableId(p['id']);
      _stableIdToMedusaId[sid] = p['id'].toString();

      final storeIdStr =
          p['store_id']?.toString() ?? p['store']?['id']?.toString() ?? '';
      if (storeIdStr.isNotEmpty) {
        _stableIdToStoreId[sid] = storeIdStr;
      }

      final priceInfo = _extractBestPriceInfo(p);
      _stableIdToCurrency[sid] = priceInfo.currencyCode;
      if (priceInfo.variantId != null && priceInfo.variantId!.isNotEmpty) {
        _stableIdToDefaultVariantId[sid] = priceInfo.variantId!;
      }

      final mainPriceStr = priceInfo.formattedCalculated;
      final calculablePrice = priceInfo.calculatedMinor.toDouble();

      // Map Medusa images → legacy Photo list
      final photos = <Photo>[];
      final images = p['images'] as List? ?? [];
      for (final img in images) {
        final url = img['url'] as String? ?? '';
        if (url.isNotEmpty) photos.add(Photo(variant: '', path: url));
      }
      // Fallback to thumbnail if no images
      if (photos.isEmpty && (p['thumbnail'] as String?) != null) {
        photos.add(Photo(variant: '', path: p['thumbnail'] as String));
      }

      // Stock from first variant (or 99 as a reasonable default)
      int stock = 99;
      final variants = p['variants'] as List? ?? [];
      if (variants.isNotEmpty) {
        final inv = variants.first['inventory_quantity'] as int? ?? 0;
        stock = inv > 0 ? inv : 99;
      }

      // Tags
      final tagObjs = p['tags'] as List? ?? [];
      final tags =
          tagObjs.map<String>((t) => t['value']?.toString() ?? '').toList();

      // Attempt to locate the cheapest Variant specifically to sort the options natively
      final preferredCurrency = RegionService.currencyCodeSync.toLowerCase();
      Map<String, dynamic>? cheapestVariant;
      Map<String, dynamic>? cheapestPrice;

      for (final variant in (p['variants'] as List? ?? [])) {
        final prices = variant['prices'] as List? ?? [];
        for (final price in prices) {
           final code = (price['currency_code'] as String?)?.toLowerCase();
           if (code == preferredCurrency) {
              if (cheapestPrice == null || (price['amount'] as int) < (cheapestPrice['amount'] as int)) {
                   cheapestPrice = price;
                   cheapestVariant = variant;
              }
           }
        }
      }

      // Map Medusa implicit Options to choice_options correctly bridging legacy variants UI
      final choiceOptions = <ChoiceOption>[];
      final options = p['options'] as List? ?? [];
      for (final opt in options) {
        final optId = opt['id']?.toString() ?? '';
        final title = opt['title']?.toString() ?? '';
        
        String? preferredValue;
        if (cheapestVariant != null) {
           final vOptions = cheapestVariant['options'] as List? ?? [];
           for (final vo in vOptions) {
               if (vo['option_id'] == optId && vo['value'] != null) {
                   preferredValue = vo['value'].toString();
               }
           }
        }

        final Set<String> uniqueValues = {};
        for(final v in p['variants'] as List? ?? []) {
          for(final vo in v['options'] as List? ?? []) {
            if(vo['option_id'] == optId && vo['value'] != null) {
              uniqueValues.add(vo['value'].toString());
            }
          }
        }
        
        if (title.isNotEmpty && uniqueValues.isNotEmpty) {
           List<String> sortedOptions = uniqueValues.toList();
           // Force cheapest option variant to index 0 ensuring correct default UI selection
           if (preferredValue != null && sortedOptions.contains(preferredValue)) {
               sortedOptions.remove(preferredValue);
               sortedOptions.insert(0, preferredValue);
           }
           choiceOptions.add(ChoiceOption(name: optId, title: title, options: sortedOptions));
        }
      }

      final handle = p['handle']?.toString() ?? '';
      final shareSlug = handle.isNotEmpty ? handle : medusaProductId;

      final rawMeta = p['metadata'] is Map ? Map<String, dynamic>.from(p['metadata']) : <String, dynamic>{};
      final rawVideos = rawMeta['videos'] is List ? rawMeta['videos'] as List : const [];
      final parsedVideos = rawVideos
          .whereType<Map>()
          .map((v) => ProductVideo.fromJson(Map<String, dynamic>.from(v)))
          .where((v) => (v.bestPlayableUrl ?? '').isNotEmpty)
          .toList();
      final primaryVideoUrl = parsedVideos.isNotEmpty
          ? parsedVideos.first.bestPlayableUrl
          : (rawMeta['video_url']?.toString().isNotEmpty == true
              ? rawMeta['video_url'].toString()
              : null);

      final detail = DetailedProduct(
        id: sid,
        name: p['title'] ?? '',
        added_by: 'admin',
        seller_id: 0,
        shop_id: storeIdStr.isNotEmpty ? storeIdStr : 0,
        shop_name: p['store']?['name'] ??
            p['collection']?['title'] ??
            'Afriomarkets',
        shop_logo: '',
        photos: photos,
        thumbnail_image: p['thumbnail'] ?? '',
        tags: tags,
        price_high_low: mainPriceStr,
        choice_options: choiceOptions,
        colors: [],

        has_discount: priceInfo.hasDiscount,
        stroked_price: priceInfo.formattedOriginal,
        main_price: mainPriceStr,
        calculable_price: calculablePrice,
        currency_symbol: PriceHelper.getSymbol(priceInfo.currencyCode),
        current_stock: stock,
        unit: '',
        rating: 0,
        rating_count: 0,
        earn_point: 0,
        description: (p['description'] as String?)?.isNotEmpty == true
            ? p['description'] as String
            : 'No description available.',
        video_link: primaryVideoUrl,
        videos: parsedVideos,
        link: '$_storefrontBaseUrl/products/$shareSlug',
        brand: null,
      );

      return ProductDetailsResponse(
        detailed_products: [detail],
        success: true,
        status: 200,
      );
    },
        ProductDetailsResponse(
            detailed_products: [], success: false, status: 0));
  }

  /// Find the Medusa string product ID for a legacy stable int ID.
  /// If not cached (e.g. cold launch → deep link), fetches the first 100
  /// products to build the cache, then looks up.
  static Future<String?> getMedusaIdForStableId(int stableId) async {
    if (_stableIdToMedusaId.containsKey(stableId)) {
      return _stableIdToMedusaId[stableId];
    }
    // Warm the cache
    await getProductsMapped(page: 1, limit: 100);
    return _stableIdToMedusaId[stableId];
  }

  /// Returns a [VariantResponse] derived from the selected product variant explicitly matching the Medusa payloads.
  /// If [selectedChoices] is empty/null, it natively defaults heavily to the lowest priced matching region variant dynamically mimicking Cart standards.
  static Future<VariantResponse> getVariantInfoForStableId(int stableId, {String? selectedChoices}) async {
    final medusaId = await getMedusaIdForStableId(stableId);
    if (medusaId == null) return VariantResponse();

    return safeApiCall(() async {
      final uri = Uri.parse('$_baseUrl/store/products/$medusaId').replace(
        queryParameters: {
          'expand': 'variants,variants.prices,variants.options,options',
          ..._pricingQueryParams(),
        },
      );
      final response = await http.get(uri, headers: _headers);
      _assertJson(response);
      if (response.statusCode != 200) return VariantResponse();

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final p = body['product'] as Map<String, dynamic>?;
      if (p == null) return VariantResponse();

      final preferredCurrency = RegionService.currencyCodeSync.toLowerCase();
      final variants = p['variants'] as List? ?? [];
      Map<String, dynamic>? selectedVariant;

      if (selectedChoices != null && selectedChoices.isNotEmpty) {
        final choicesList =
            selectedChoices.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        for (final variant in variants) {
          final vOptions = variant['options'] as List? ?? [];
          final vOptionValues =
              vOptions.map((v) => v['value'].toString().trim()).toList();
          if (choicesList.every((c) => vOptionValues.contains(c))) {
            selectedVariant = variant as Map<String, dynamic>;
            break;
          }
        }
      }

      // Use server-calculated price on the selected variant when available
      if (selectedVariant != null) {
        final extracted = _extractVariantPrice(selectedVariant, preferredCurrency);
        if (extracted != null) {
          final stock = (selectedVariant['inventory_quantity'] as num?)?.toInt() ?? 99;
          if (selectedVariant['id'] != null) {
            _stableIdToDefaultVariantId[stableId] = selectedVariant['id'].toString();
          }
          _stableIdToCurrency[stableId] = extracted.currencyCode;
          return VariantResponse(
            price: extracted.calculatedMinor.toDouble(),
            price_string: extracted.formattedCalculated,
            stock: stock > 0 ? stock : 99,
            variant: selectedChoices ?? '',
            image: '',
          );
        }
      }

      // Otherwise pick cheapest variant in current region/currency
      final best = _extractBestPriceInfo(p);
      if (best.hasPrice) {
        final stock = (selectedVariant?['inventory_quantity'] as num?)?.toInt() ?? 99;
        return VariantResponse(
          price: best.calculatedMinor.toDouble(),
          price_string: best.formattedCalculated,
          stock: stock > 0 ? stock : 99,
          variant: selectedChoices ?? '',
          image: '',
        );
      }

      return VariantResponse();
    }, VariantResponse());
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Categories — mapped to legacy CategoryResponse
  // ═══════════════════════════════════════════════════════════════════════════

  static Future<CategoryResponse> getCategoriesMapped({
    String? parentId,
  }) async {
    return safeApiCall(() async {
      final queryParams = <String, String>{
        'limit': '100',
        if (parentId != null && parentId.isNotEmpty)
          'parent_category_id': parentId,
      };
      final uri = Uri.parse('$_baseUrl/store/product-categories')
          .replace(queryParameters: queryParams);
      final response = await http.get(uri, headers: _headers);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final List<dynamic> rawCats = body['product_categories'] ?? [];

      final categories = rawCats.map((c) {
        final childCount = (c['category_children'] as List?)?.length ?? 0;
        return Category(
          id: _stableId(c['id']),
          name: c['name'] ?? '',
          banner: '',
          icon: '',
          number_of_children: childCount,
          links: null,
        );
      }).toList();

      return CategoryResponse(
        categories: categories,
        success: true,
        status: 200,
      );
    }, CategoryResponse(categories: [], success: false, status: 0));
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Collections (Brands) — mapped to legacy BrandResponse
  // ═══════════════════════════════════════════════════════════════════════════

  static Future<BrandResponse> getBrandsMapped({
    String? q,
  }) async {
    return safeApiCall(() async {
      final uri = Uri.parse('$_baseUrl/store/collections');
      final response = await http.get(uri, headers: _headers);
      _assertJson(response);
      
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final List<dynamic> rawCols = body['collections'] ?? [];

      final brands = rawCols.map((c) {
        return Brands(
          id: _stableId(c['id']),
          name: c['title'] ?? '',
          logo: '', // Medusa collections don't have logos by default, can use metadata if present
          links: BrandsLinks(products: ''),
        );
      }).toList();

      return BrandResponse(
        brands: brands,
        success: true,
        status: 200,
      );
    }, BrandResponse(brands: [], success: false, status: 0));
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Sliders / Carousel
  // ═══════════════════════════════════════════════════════════════════════════

  static Future<SliderResponse> getCarouselSliders({int count = 5}) async {
    return safeApiCall(() async {
      final response = await http.get(
        Uri.parse('$_baseUrl/store/products?limit=$count&offset=0'
            '&expand=images'),
        headers: _headers,
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final List<dynamic> rawProducts = body['products'] ?? [];

      final sliders = rawProducts
          .where((p) =>
              p['thumbnail'] != null && (p['thumbnail'] as String).isNotEmpty)
          .map((p) => Slider(photo: p['thumbnail']))
          .toList();

      return SliderResponse(
        sliders: sliders,
        success: true,
        status: 200,
      );
    }, SliderResponse(sliders: [], success: false, status: 0));
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Raw API helpers (kept for other parts of the app)
  // ═══════════════════════════════════════════════════════════════════════════

  static Future<Map<String, dynamic>> getProducts({
    int limit = 20,
    int offset = 0,
  }) async {
    final uri = Uri.parse('$_baseUrl/store/products').replace(queryParameters: {
      'limit': '$limit',
      'offset': '$offset',
      ..._pricingQueryParams(),
    });
    final response = await http.get(uri, headers: _headers);
    _assertJson(response);
    return jsonDecode(response.body);
  }

  /// Strict per-store published product fetch matching web storefront logic.
  /// Filters Medusa `/store/products` strictly by `store_id` (never leaks other stalls).
  static Future<ProductMiniResponse> getProductsForStoreMapped(
    String storeId, {
    int limit = 100,
    String? q,
  }) async {
    if (storeId.isEmpty) {
      return ProductMiniResponse(products: [], success: true, status: 200);
    }
    return safeApiCall(() async {
      final queryParams = <String, String>{
        'limit': '$limit',
        'offset': '0',
        'expand': 'variants,variants.prices,images',
        ..._pricingQueryParams(),
        if (q != null && q.isNotEmpty) 'q': q,
      };
      final uri = Uri.parse('$_baseUrl/store/products')
          .replace(queryParameters: queryParams);
      final response = await http.get(uri, headers: _headers);
      _assertJson(response);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawProducts = (body['products'] as List? ?? []);

      final filtered = rawProducts.where((p) {
        final sid = p['store_id']?.toString() ?? p['store']?['id']?.toString();
        return sid == storeId;
      }).toList();

      final products = filtered.map((p) {
        final sid = _stableId(p['id']);
        _stableIdToMedusaId[sid] = p['id'].toString();
        _stableIdToStoreId[sid] = storeId;
        final priceInfo = _extractBestPriceInfo(p);
        _stableIdToCurrency[sid] = priceInfo.currencyCode;
        return Product(
          id: sid,
          name: p['title'] ?? '',
          thumbnail_image: p['thumbnail'] ?? '',
          main_price: priceInfo.formattedCalculated,
          stroked_price: priceInfo.formattedOriginal,
          has_discount: priceInfo.hasDiscount,
          rating: 0,
          sales: 0,
          links: null,
        );
      }).toList();

      return ProductMiniResponse(
        products: products,
        success: true,
        status: 200,
        meta: Meta(
          currentPage: 1,
          from: products.isEmpty ? 0 : 1,
          lastPage: 1,
          perPage: limit,
          to: products.length,
          total: products.length,
        ),
      );
    }, ProductMiniResponse(products: [], success: false, status: 0));
  }

  /// Returns a map of store_id -> published product count from live Medusa products.
  static Future<Map<String, int>> getLiveProductCountsByStore() async {
    try {
      final uri = Uri.parse('$_baseUrl/store/products').replace(queryParameters: {
        'limit': '100',
        'offset': '0',
        ..._pricingQueryParams(),
      });
      final response = await http.get(uri, headers: _headers);
      if (response.statusCode != 200) return {};
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawProducts = (body['products'] as List? ?? []);
      final counts = <String, int>{};
      for (final p in rawProducts) {
        final sid = p['store_id']?.toString() ?? p['store']?['id']?.toString();
        if (sid != null && sid.isNotEmpty) {
          counts[sid] = (counts[sid] ?? 0) + 1;
        }
      }
      return counts;
    } catch (_) {
      return {};
    }
  }

  static Future<Map<String, dynamic>> getRegions() async {
    final response = await http.get(
      Uri.parse('$_baseUrl/store/regions'),
      headers: _headers,
    );
    _assertJson(response);
    return jsonDecode(response.body);
  }

  static Future<Map<String, dynamic>> createCart(String regionId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/store/carts'),
      headers: _headers,
      body: jsonEncode({'region_id': regionId}),
    );
    _assertJson(response);
    return jsonDecode(response.body);
  }

  static Future<Map<String, dynamic>> addToCart(
    String cartId,
    String variantId,
    int quantity,
  ) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/store/carts/$cartId/line-items'),
      headers: _headers,
      body: jsonEncode({
        'variant_id': variantId,
        'quantity': quantity,
      }),
    );
    _assertJson(response);
    return jsonDecode(response.body);
  }

  static Future<Map<String, dynamic>> getCollections() async {
    final response = await http.get(
      Uri.parse('$_baseUrl/store/collections'),
      headers: _headers,
    );
    _assertJson(response);
    return jsonDecode(response.body);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Private Price Extractors (Cheapest variant fallback)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Stable positive int from a Medusa string ID so legacy int-based UI works.
  static int _stableId(dynamic rawId) {
    if (rawId is int) return rawId;
    if (rawId == null) return 0;
    return rawId.toString().hashCode.abs();
  }

  static _ExtractedPrice? _extractVariantPrice(
    Map<String, dynamic> variant,
    String preferredCurrency,
  ) {
    final calcNum = variant['calculated_price'] as num?;
    final origNum = variant['original_price'] as num?;
    if (calcNum != null) {
      final calc = calcNum.toInt();
      final orig = (origNum ?? calcNum).toInt();
      final currency = preferredCurrency.toUpperCase();
      return _ExtractedPrice(
        calculatedMinor: calc,
        originalMinor: orig,
        currencyCode: currency,
        variantId: variant['id']?.toString(),
        hasPrice: true,
      );
    }

    final prices = variant['prices'] as List? ?? [];
    Map<String, dynamic>? matched;
    for (final price in prices) {
      final code = (price['currency_code'] as String?)?.toLowerCase();
      if (code == preferredCurrency) {
        matched = price as Map<String, dynamic>;
        break;
      }
    }
    if (matched == null && prices.isNotEmpty) {
      matched = prices.first as Map<String, dynamic>;
    }
    if (matched != null) {
      final amount = (matched['amount'] as num?)?.toInt() ?? 0;
      final currency =
          (matched['currency_code'] as String?)?.toUpperCase() ??
              preferredCurrency.toUpperCase();
      return _ExtractedPrice(
        calculatedMinor: amount,
        originalMinor: amount,
        currencyCode: currency,
        variantId: variant['id']?.toString(),
        hasPrice: true,
      );
    }
    return null;
  }

  /// Fetch public ready video assets for any entity (product, store_intro, market_story, platform_banner).
  static Future<List<ProductVideo>> getStoreMedia({
    required String entityType,
    String? entityId,
    int limit = 12,
  }) async {
    return safeApiCall(() async {
      final params = <String, String>{
        'entity_type': entityType,
        'limit': '$limit',
        if (entityId != null && entityId.isNotEmpty) 'entity_id': entityId,
      };
      final uri = Uri.parse('$_baseUrl/store/media').replace(queryParameters: params);
      final response = await http.get(uri, headers: _headers);
      if (response.statusCode != 200) return <ProductVideo>[];
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final assets = body['assets'] as List? ?? const [];
      return assets
          .whereType<Map>()
          .map((row) => ProductVideo.fromJson(Map<String, dynamic>.from(row)))
          .where((v) => (v.bestPlayableUrl ?? '').isNotEmpty)
          .toList();
    }, <ProductVideo>[]);
  }

  static _ExtractedPrice _extractBestPriceInfo(Map<String, dynamic> product) {
    final preferredCurrency = RegionService.currencyCodeSync.toLowerCase();
    final variants = product['variants'] as List? ?? [];
    _ExtractedPrice? best;
    for (final v in variants) {
      if (v is! Map<String, dynamic>) continue;
      final info = _extractVariantPrice(v, preferredCurrency);
      if (info != null && info.hasPrice) {
        if (best == null || info.calculatedMinor < best.calculatedMinor) {
          best = info;
        }
      }
    }
    return best ??
        _ExtractedPrice(
          calculatedMinor: 0,
          originalMinor: 0,
          currencyCode: RegionService.currencyCodeSync.toUpperCase(),
          hasPrice: false,
        );
  }
}

class _ExtractedPrice {
  final int calculatedMinor;
  final int originalMinor;
  final String currencyCode;
  final String? variantId;
  final bool hasPrice;

  const _ExtractedPrice({
    required this.calculatedMinor,
    required this.originalMinor,
    required this.currencyCode,
    this.variantId,
    required this.hasPrice,
  });

  bool get hasDiscount => hasPrice && originalMinor > calculatedMinor;

  String get formattedCalculated =>
      hasPrice ? PriceHelper.formatPrice(calculatedMinor, currencyCode) : 'Price N/A';

  String get formattedOriginal =>
      hasPrice ? PriceHelper.formatPrice(originalMinor, currencyCode) : 'Price N/A';
}
