import 'package:afriomarkets_cust_app/data_model/state_model.dart';
import 'package:afriomarkets_cust_app/data_model/market_model.dart';
import 'package:afriomarkets_cust_app/services/supabase_service.dart';
import 'package:afriomarkets_cust_app/data_model/shop_response.dart';
import 'package:afriomarkets_cust_app/repositories/product_repository.dart';
import 'package:afriomarkets_cust_app/data_model/product_mini_response.dart';
import 'package:afriomarkets_cust_app/data_model/explorer_context.dart';
import 'package:flutter/foundation.dart';

class ExplorerRepository {
  get _supabase => SupabaseService.client;

  /// Fetch all States from Supabase, optionally filtered by name.
  Future<List<StateModel>> getStates({String query = ''}) async {
    try {
      var request = _supabase.from('state').select('*');
      if (query.isNotEmpty) {
        request = request.ilike('state', '%$query%');
      }
      final response = await request;
      
      final List<StateModel> states = [];
      if (response == null) return states;
      
      for (var row in response) {
        if (row != null) {
          states.add(StateModel.fromJson(row));
        }
      }
      return states;
    } catch (e) {
      debugPrint("Error fetching states: $e");
      return [];
    }
  }

  /// Fetch Markets belonging to a specific state from Supabase, optionally filtered.
  Future<List<MarketModel>> getMarketsByState(String stateId, {String query = ''}) async {
    try {
      var request = _supabase
          .from('market')
          .select('*')
          .eq('state_id', stateId);
      
      if (query.isNotEmpty) {
        request = request.ilike('market_name', '%$query%');
      }
      final response = await request;
      
      final List<MarketModel> markets = [];
      if (response == null) return markets;

      for (var row in response) {
        if (row != null) {
          markets.add(MarketModel.fromJson(row));
        }
      }
      return markets;
    } catch (e) {
      debugPrint("Error fetching markets: $e");
      return [];
    }
  }

  /// Fetch general top Markets without state bound
  Future<List<MarketModel>> getTopMarkets({String query = ''}) async {
    try {
      var request = _supabase.from('market').select('*');
      if (query.isNotEmpty) {
        request = request.ilike('market_name', '%$query%');
      }
      final response = await request.limit(10);
      
      final List<MarketModel> markets = [];
      if (response == null) return markets;

      for (var row in response) {
        if (row != null) {
          markets.add(MarketModel.fromJson(row));
        }
      }
      return markets;
    } catch (e) {
      debugPrint("Error fetching top markets: $e");
      return [];
    }
  }

  /// Fetch Stores. Currently uses the Medusa-backed ShopRepository,
  /// optionally filtered by name.
  /// Fetch all stores from Supabase (Featured/Top Level)
  Future<List<Shop>> getAllStores({int limit = 10, String? regionId}) async {
    try {
      var request = _supabase.from('store').select('*');
      if (regionId != null && regionId.isNotEmpty) {
        // Try both metadata->>region_id and metadata->region->>id for robustness
        request = request.or('metadata->>region_id.eq.$regionId,metadata->region->>id.eq.$regionId');
      }
      final response = await request.limit(limit);

      final List<Shop> shops = [];
      if (response == null) return shops;

      for (var row in response) {
        if (row != null) {
          shops.add(Shop(
            id: row['id']?.toString(),
            name: row['name'] ?? row['store_name'] ?? '',
            logo: row['logo'] ?? '',
          ));
        }
      }
      return shops;
    } catch (e) {
      debugPrint("Error fetching all stores: $e");
      return [];
    }
  }

  /// Fetch Stores directly from Supabase, bridging Store profiles into native Market environments.
  Future<List<Shop>> getStoresByMarket(String marketId, {int page = 1, String query = '', String? stateId}) async {
    try {
      var request = _supabase.from('store').select('*');
      
      if (marketId != 'global') {
        request = request.or('metadata->>market_id.eq.$marketId,metadata->market->>id.eq.$marketId');
      } else if (stateId != null && stateId.isNotEmpty) {
        request = request.or('metadata->>state_id.eq.$stateId,metadata->state->>id.eq.$stateId');
      }
          
      if (query.isNotEmpty) {
        // Search across 'name' column (store_name was confirmed missing in backend)
        request = request.ilike('name', '%$query%');
      }
      
      final response = await request;

      final List<Shop> shops = [];
      if (response == null) return shops;

      for (var row in response) {
        if (row != null) {
          // Handle ID mappings explicitly as Supabase migrations might carry raw string types or numeric mappings.
          shops.add(Shop(
            id: row['id']?.toString(),
            name: row['name'] ?? row['store_name'] ?? '',
            logo: row['logo'] ?? '',
          ));
        }
      }
      return shops;
    } catch (e) {
      debugPrint("Error fetching native Supabase stores: $e");
      return [];
    }
  }

  Future<ProductMiniResponse> getProductsByContext(
    ExplorerContext context, {
    String query = '', 
    int page = 1, 
    String sort_key = '',
    double? minPrice,
    double? maxPrice,
    String? categoryId,
    List<String>? brandIds,
  }) async {
    try {
      final productRepo = ProductRepository();
      final storeId = context.selectedStore?.id;
      final marketId = context.selectedMarket?.id;

      return await productRepo.getFilteredProducts(
        name: query, 
        page: page, 
        sort_key: sort_key,
        min_price: minPrice,
        max_price: maxPrice,
        category_id: categoryId,
        brand_ids: brandIds,
        store_id: storeId,
        market_id: marketId,
      );
    } catch (e) {
      debugPrint("Error fetching products: $e");
      return ProductMiniResponse(products: [], success: false, status: 0);
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  //  LIVE CONTEXTUAL ANALYTICS & HIGHLIGHTS (POSTGRES / SUPABASE)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Fetch real demographics and vendor statistics from Supabase for the active scope.
  Future<Map<String, String>> getContextStats(ExplorerContext context) async {
    if (context.isAtStoreLevel && context.selectedStore?.id != null) {
      try {
        final storeId = context.selectedStore!.id.toString();
        final storeRow = await _supabase
            .from('store')
            .select('created_at, metadata')
            .eq('id', storeId)
            .maybeSingle();
        final prodRows = await _supabase
            .from('product')
            .select('id')
            .eq('store_id', storeId)
            .eq('status', 'published');
        final count = (prodRows is List) ? prodRows.length : 0;
        final meta = (storeRow is Map && storeRow['metadata'] is Map)
            ? Map<String, dynamic>.from(storeRow['metadata'] as Map)
            : <String, dynamic>{};
        final createdAtStr = storeRow?['created_at']?.toString();
        final sinceYear = (createdAtStr != null && createdAtStr.length >= 4)
            ? createdAtStr.substring(0, 4)
            : null;
        final stateName = meta['state'] is Map
            ? (meta['state']['name'] ?? '').toString()
            : (meta['state'] ?? '').toString();
        final marketName = meta['market'] is Map
            ? (meta['market']['market_name'] ?? meta['market']['name'] ?? '').toString()
            : (meta['market'] ?? '').toString();
        return {
          'Live Products': '$count',
          if (sinceYear != null) 'Merchant Since': sinceYear,
          if (marketName.isNotEmpty) 'Market': marketName,
          if (stateName.isNotEmpty) 'State': stateName,
        };
      } catch (e) {
        debugPrint('[ExplorerRepository] live store stats error: $e');
        return {};
      }
    } else if (context.isAtMarketLevel) {
      final existing = context.selectedMarket?.stats
              ?.map((k, v) => MapEntry(k.toString(), v.toString())) ??
          {};
      if (existing.isNotEmpty) return existing;
      try {
        final stalls = await getStoresByMarket(context.selectedMarket!.id);
        return {'Active Stalls': '${stalls.length}'};
      } catch (_) {
        return {};
      }
    } else if (context.isAtStateLevel) {
      final existing = context.selectedState?.stats
              ?.map((k, v) => MapEntry(k.toString(), v.toString())) ??
          {};
      if (existing.isNotEmpty) return existing;
      try {
        final mkts = await getMarketsByState(context.selectedState!.id);
        return {'Registered Markets': '${mkts.length}'};
      } catch (_) {
        return {};
      }
    } else {
      try {
        final res = await _supabase
            .from('global_content')
            .select('stats')
            .maybeSingle();
        if (res != null && res['stats'] != null) {
          return Map<String, dynamic>.from(res['stats'])
              .map((k, v) => MapEntry(k.toString(), v.toString()));
        }
      } catch (_) {}
      return {};
    }
  }

  /// Fetch dynamic ad banners configured for this specific context level.
  Future<List<Map<String, String>>> getContextAds(ExplorerContext context) async {
    if (context.isAtStoreLevel) {
       return [];
    } else if (context.isAtMarketLevel) {
       return context.selectedMarket?.promotionalAds?.map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString()))).toList() ?? [];
    } else if (context.isAtStateLevel) {
       return context.selectedState?.promotionalAds?.map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString()))).toList() ?? [];
    } else {
       try {
         final res = await _supabase.from('global_content').select('promotional_ads').maybeSingle();
         if (res != null && res['promotional_ads'] != null) {
           return List<Map<String, dynamic>>.from(res['promotional_ads'])
               .map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString())))
               .toList();
         }
       } catch (_) {}
       return [];
    }
  }

  /// Fetch Economic/Cultural highlights for the active state/market/store from Supabase.
  Future<List<Map<String, String>>> getContextHighlights(ExplorerContext context) async {
    if (context.isAtStoreLevel && context.selectedStore?.id != null) {
      try {
        final storeRow = await _supabase
            .from('store')
            .select('metadata')
            .eq('id', context.selectedStore!.id.toString())
            .maybeSingle();
        final meta = (storeRow is Map && storeRow['metadata'] is Map)
            ? Map<String, dynamic>.from(storeRow['metadata'] as Map)
            : <String, dynamic>{};
        final rawHighlights = meta['highlights'];
        if (rawHighlights is List) {
          return rawHighlights
              .whereType<Map>()
              .map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString())))
              .toList();
        }
      } catch (_) {}
      return [];
    } else if (context.isAtMarketLevel) {
       return context.selectedMarket?.highlights?.map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString()))).toList() ?? [];
    } else if (context.isAtStateLevel) {
       return context.selectedState?.highlights?.map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString()))).toList() ?? [];
    } else {
       try {
         final res = await _supabase.from('global_content').select('highlights').maybeSingle();
         if (res != null && res['highlights'] != null) {
           return List<Map<String, dynamic>>.from(res['highlights'])
               .map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString())))
               .toList();
         }
       } catch (_) {}
       return [];
    }
  }

  /// Fetch contextual blog stories and articles.
  Future<List<Map<String, String>>> getContextStories(ExplorerContext context) async {
    if (context.isAtStoreLevel) {
       return [];
    } else if (context.isAtMarketLevel) {
       return context.selectedMarket?.stories?.map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString()))).toList() ?? [];
    } else if (context.isAtStateLevel) {
       return context.selectedState?.stories?.map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString()))).toList() ?? [];
    } else {
       try {
         final res = await _supabase.from('global_content').select('stories').maybeSingle();
         if (res != null && res['stories'] != null) {
           return List<Map<String, dynamic>>.from(res['stories'])
               .map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString())))
               .toList();
         }
       } catch (_) {}
       return [];
    }
  }
}
