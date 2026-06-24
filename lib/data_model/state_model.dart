class StateModel {
  final String id;
  final String stateName;
  final String? funFact;
  final String? handle;
  
  final String? bannerImageUrl;
  final List<Map<String, dynamic>>? promotionalAds;
  final Map<String, dynamic>? stats;
  final List<Map<String, dynamic>>? highlights;
  final List<Map<String, dynamic>>? stories;
  
  StateModel({
    required this.id,
    required this.stateName,
    this.funFact,
    this.handle,
    this.bannerImageUrl,
    this.promotionalAds,
    this.stats,
    this.highlights,
    this.stories,
  });

  factory StateModel.fromJson(Map<String, dynamic> json) {
    return StateModel(
      id: json['id'].toString(), // UUIDs or strings
      stateName: json['state']?.toString() ?? '',
      funFact: json['fun_fact']?.toString(),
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
      'state': stateName,
      'fun_fact': funFact,
      'handle': handle,
      'banner_image_url': bannerImageUrl,
      'promotional_ads': promotionalAds,
      'stats': stats,
      'highlights': highlights,
      'stories': stories,
    };
  }
}
