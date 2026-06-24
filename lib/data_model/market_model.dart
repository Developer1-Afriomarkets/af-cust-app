class MarketModel {
  final String id;
  final String stateId;
  final String marketName;
  final String? handle;

  final String? bannerImageUrl;
  final List<Map<String, dynamic>>? promotionalAds;
  final Map<String, dynamic>? stats;
  final List<Map<String, dynamic>>? highlights;
  final List<Map<String, dynamic>>? stories;

  MarketModel({
    required this.id,
    required this.stateId,
    required this.marketName,
    this.handle,
    this.bannerImageUrl,
    this.promotionalAds,
    this.stats,
    this.highlights,
    this.stories,
  });

  factory MarketModel.fromJson(Map<String, dynamic> json) {
    return MarketModel(
      id: json['id'].toString(),
      stateId: json['state_id'].toString(),
      marketName: json['market_name']?.toString() ?? '',
      handle: json['handle']?.toString(),
      bannerImageUrl: json['banner_image_url']?.toString(),
      promotionalAds: json['promotional_ads'] != null ? List<Map<String, dynamic>>.from(json['promotional_ads']) : null,
      stats: json['stats'] != null ? Map<String, dynamic>.from(json['stats']) : null,
      highlights: json['highlights'] != null ? List<Map<String, dynamic>>.from(json['highlights']) : null,
      stories: json['stories'] != null ? List<Map<String, dynamic>>.from(json['stories']) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'state_id': stateId,
      'market_name': marketName,
      'handle': handle,
      'banner_image_url': bannerImageUrl,
      'promotional_ads': promotionalAds,
      'stats': stats,
      'highlights': highlights,
      'stories': stories,
    };
  }
}
