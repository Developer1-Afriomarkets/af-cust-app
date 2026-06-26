import 'package:afriomarkets_cust_app/data_model/explorer_context.dart';
import 'package:afriomarkets_cust_app/services/supabase_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Data Models
// ─────────────────────────────────────────────────────────────────────────────

class SpotlightModel {
  final String id;
  final String title;
  final String subtitle;
  final String thumbnail;
  final String contextLevel; // 'region' | 'state' | 'market'
  final String? contextId;   // id of the state/market this belongs to
  final List<Map<String, dynamic>> stories;

  SpotlightModel({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.thumbnail,
    required this.contextLevel,
    this.contextId,
    required this.stories,
  });

  factory SpotlightModel.fromJson(Map<String, dynamic> json) {
    return SpotlightModel(
      id: json['id']?.toString() ?? '',
      title: json['title'] ?? '',
      subtitle: json['subtitle'] ?? '',
      thumbnail: json['thumbnail'] ?? '',
      contextLevel: json['context_level'] ?? 'region',
      contextId: json['context_id']?.toString(),
      stories: json['stories'] != null 
          ? List<Map<String, dynamic>>.from(json['stories']).map((e) => e.map((k, v) => MapEntry(k.toString(), v))).toList()
          : [],
    );
  }

  Map<String, dynamic> toMap() => {
    "id": id, "title": title, "subtitle": subtitle, "thumbnail": thumbnail,
    "contextLevel": contextLevel, "contextId": contextId, "stories": stories,
  };
}

class ArtisanModel {
  final String id;
  final String name;
  final String craft;
  final String location;
  final String imageUrl;
  final String bio;
  final String? stateId;

  ArtisanModel({
    required this.id,
    required this.name,
    required this.craft,
    required this.location,
    required this.imageUrl,
    required this.bio,
    this.stateId,
  });

  factory ArtisanModel.fromJson(Map<String, dynamic> json) {
    return ArtisanModel(
      id: json['id']?.toString() ?? '',
      name: json['name'] ?? '',
      craft: json['craft'] ?? '',
      location: json['location'] ?? '',
      imageUrl: json['image_url'] ?? '',
      bio: json['bio'] ?? '',
      stateId: json['state_id']?.toString(),
    );
  }
}

class EconomySnapshot {
  final String title;
  final String description;
  final String gdpContribution;
  final String activeMerchants;
  final List<Map<String, String>> sectors;

  EconomySnapshot({
    required this.title,
    required this.description,
    required this.gdpContribution,
    required this.activeMerchants,
    required this.sectors,
  });

  factory EconomySnapshot.fromJson(Map<String, dynamic> json) {
    return EconomySnapshot(
      title: json['title'] ?? '',
      description: json['description'] ?? '',
      gdpContribution: json['gdp_contribution'] ?? '',
      activeMerchants: json['active_merchants'] ?? '',
      sectors: json['sectors'] != null 
          ? List<Map<String, dynamic>>.from(json['sectors']).map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString()))).toList()
          : [],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Repository
// ─────────────────────────────────────────────────────────────────────────────

/// Repository to fetch cultural, heritage, and economic data from Supabase.
class CultureRepository {
  get _supabase => SupabaseService.client;

  // ── SPOTLIGHTS ──────────────────────────────────────────────────────────────

  /// Returns ALL available spotlights (all context levels).
  Future<List<SpotlightModel>> getAllSpotlights() async {
    try {
      final res = await _supabase.from('spotlights').select('*');
      return (res as List).map((e) => SpotlightModel.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  /// Returns spotlights filtered for the given [context].
  Future<List<SpotlightModel>> getMarketSpotlights(ExplorerContext context) async {
    try {
      if (context.isAtStateLevel && context.selectedState != null) {
        final res = await _supabase.from('spotlights')
            .select('*')
            .or('context_level.eq.state,context_id.eq.${context.selectedState!.id}');
        return (res as List).map((e) => SpotlightModel.fromJson(e)).toList();
      }
      if (context.isAtMarketLevel && context.selectedMarket != null) {
        final res = await _supabase.from('spotlights')
            .select('*')
            .or('context_level.eq.market,context_id.eq.${context.selectedMarket!.id}');
        return (res as List).map((e) => SpotlightModel.fromJson(e)).toList();
      }
      // Region level
      final res = await _supabase.from('spotlights')
          .select('*')
          .eq('context_level', 'region');
      return (res as List).map((e) => SpotlightModel.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  // ── ECONOMY ─────────────────────────────────────────────────────────────────

  Future<EconomySnapshot> getEconomyData(ExplorerContext context) async {
    try {
      // 1. Try Market level
      if (context.selectedMarket != null) {
        final res = await _supabase.from('economy_snapshots')
            .select('*')
            .eq('context_level', 'market')
            .eq('context_id', context.selectedMarket!.id)
            .maybeSingle();
        if (res != null) return EconomySnapshot.fromJson(res);
      }

      // 2. Try State level fallback
      if (context.selectedState != null) {
        final res = await _supabase.from('economy_snapshots')
            .select('*')
            .eq('context_level', 'state')
            .eq('context_id', context.selectedState!.id)
            .maybeSingle();
        if (res != null) return EconomySnapshot.fromJson(res);
      }

      // 3. Region level fallback (only if we are not restricted to state/market context)
      if (context.selectedState == null && context.selectedMarket == null) {
        final res = await _supabase.from('economy_snapshots')
            .select('*')
            .eq('context_level', 'region')
            .maybeSingle();
        if (res != null) return EconomySnapshot.fromJson(res);
      }
      
    } catch (e) {
      // Fallback below
    }

    // Graceful fallback if nothing in DB
    return EconomySnapshot(
      title: context.selectedMarket != null
          ? "${context.selectedMarket!.marketName} Economy"
          : (context.selectedState != null ? "${context.selectedState!.stateName} Economy" : "Regional Economy"),
      description: "Data not available at this time.",
      gdpContribution: "N/A",
      activeMerchants: "N/A",
      sectors: [],
    );
  }

  // ── ARTISANS ─────────────────────────────────────────────────────────────────

  Future<List<ArtisanModel>> getArtisans(ExplorerContext context) async {
    try {
      if (context.selectedState != null) {
        final res = await _supabase.from('artisans')
            .select('*')
            .eq('state_id', context.selectedState!.id);
        
        final list = (res as List).map((e) => ArtisanModel.fromJson(e)).toList();
        return list; // Do not fall back to other states' artisans!
      }
      // Region level (no selected state) -> Return all globally featured artisans
      final res = await _supabase.from('artisans').select('*');
      return (res as List).map((e) => ArtisanModel.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }
}

extension SpotlightExt on SpotlightModel {
  String? get stateId => contextLevel == 'state' ? contextId : null;
}
