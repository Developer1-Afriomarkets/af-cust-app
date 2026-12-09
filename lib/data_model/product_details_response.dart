// To parse this JSON data, do
//
//     final productDetailsResponse = productDetailsResponseFromJson(jsonString);
// https://app.quicktype.io/
import 'dart:convert';

ProductDetailsResponse productDetailsResponseFromJson(String str) =>
    ProductDetailsResponse.fromJson(json.decode(str));

String productDetailsResponseToJson(ProductDetailsResponse data) =>
    json.encode(data.toJson());

class ProductDetailsResponse {
  ProductDetailsResponse({
    required this.detailed_products,
    this.success,
    this.status,
  });

  List<DetailedProduct> detailed_products;
  bool? success;
  int? status;

  factory ProductDetailsResponse.fromJson(Map<String, dynamic> json) =>
      ProductDetailsResponse(
        detailed_products: (json["data"] == null)
            ? []
            : List<DetailedProduct>.from(
                json["data"].map((x) => DetailedProduct.fromJson(x))),
        success: json["success"],
        status: json["status"],
      );

  Map<String, dynamic> toJson() => {
        "data": List<dynamic>.from(detailed_products.map((x) => x.toJson())),
        "success": success,
        "status": status,
      };
}

class DetailedProduct {
  DetailedProduct(
      {this.id,
      this.name,
      this.added_by,
      this.seller_id,
      this.shop_id,
      this.shop_name,
      this.shop_logo,
      required this.photos,
      this.thumbnail_image,
      required this.tags,
      this.price_high_low,
      required this.choice_options,
      required this.colors,
      this.has_discount,
      this.stroked_price,
      this.main_price,
      this.calculable_price,
      this.currency_symbol,
      this.current_stock,
      this.unit,
      this.rating,
      this.rating_count,
      this.earn_point,
      this.description,
      this.video_link,
      this.videos = const [],
      this.link,
      this.brand});

  dynamic id;
  String? name;
  String? added_by;
  dynamic seller_id;
  dynamic shop_id;
  String? shop_name;
  String? shop_logo;
  List<Photo> photos;
  String? thumbnail_image;
  List<String> tags;
  String? price_high_low;
  List<ChoiceOption> choice_options;
  List<dynamic> colors;
  bool? has_discount;
  String? stroked_price;
  String? main_price;
  dynamic calculable_price;
  String? currency_symbol;
  int? current_stock;
  String? unit;
  int? rating;
  int? rating_count;
  int? earn_point;
  String? description;
  String? video_link;
  List<ProductVideo> videos;
  String? link;
  Brand? brand;

  factory DetailedProduct.fromJson(Map<String, dynamic> json) =>
      DetailedProduct(
        id: json["id"],
        name: json["name"],
        added_by: json["added_by"],
        seller_id: json["seller_id"],
        shop_id: json["shop_id"],
        shop_name: json["shop_name"],
        shop_logo: json["shop_logo"],
        photos: (json["photos"] == null)
            ? []
            : List<Photo>.from(json["photos"].map((x) => Photo.fromJson(x))),
        thumbnail_image: json["thumbnail_image"],
        tags: (json["tags"] == null)
            ? []
            : List<String>.from(json["tags"].map((x) => x)),
        price_high_low: json["price_high_low"],
        choice_options: (json["choice_options"] == null)
            ? []
            : List<ChoiceOption>.from(
                json["choice_options"].map((x) => ChoiceOption.fromJson(x))),
        colors: (json["colors"] == null)
            ? []
            : List<String>.from(json["colors"].map((x) => x)),
        has_discount: json["has_discount"],
        stroked_price: json["stroked_price"],
        main_price: json["main_price"],
        calculable_price: json["calculable_price"],
        currency_symbol: json["currency_symbol"],
        current_stock: json["current_stock"],
        unit: json["unit"],
        rating: json["rating"].toInt(),
        rating_count: json["rating_count"],
        earn_point: json["earn_point"].toInt(),
        description: json["description"] == null || json["description"] == ""
            ? "No Description is available"
            : json['description'],
        video_link: json["video_link"],
        videos: (json["videos"] == null)
            ? []
            : List<ProductVideo>.from(
                (json["videos"] as List)
                    .whereType<Map>()
                    .map((x) => ProductVideo.fromJson(Map<String, dynamic>.from(x))),
              ),
        link: json["link"],
        brand: (json["brand"] == null) ? null : Brand.fromJson(json["brand"]),
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "added_by": added_by,
        "seller_id": seller_id,
        "shop_id": shop_id,
        "shop_name": shop_name,
        "shop_logo": shop_logo,
        "photos": List<dynamic>.from(photos.map((x) => x.toJson())),
        "thumbnail_image": thumbnail_image,
        "tags": List<dynamic>.from(tags.map((x) => x)),
        "price_high_low": price_high_low,
        "choice_options":
            List<dynamic>.from(choice_options.map((x) => x.toJson())),
        "colors": List<dynamic>.from(colors.map((x) => x)),
        "has_discount": has_discount,
        "stroked_price": stroked_price,
        "main_price": main_price,
        "calculable_price": calculable_price,
        "currency_symbol": currency_symbol,
        "current_stock": current_stock,
        "unit": unit,
        "rating": rating,
        "rating_count": rating_count,
        "earn_point": earn_point,
        "description": description,
        "video_link": video_link,
        "videos": List<dynamic>.from(videos.map((x) => x.toJson())),
        "link": link,
        "brand": brand?.toJson(),
      };
}

class Brand {
  Brand({
    this.id,
    this.name,
    this.logo,
  });

  dynamic id;
  String? name;
  String? logo;

  factory Brand.fromJson(Map<String, dynamic> json) => Brand(
        id: json["id"],
        name: json["name"],
        logo: json["logo"],
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "logo": logo,
      };
}

class Photo {
  Photo({
    this.variant,
    this.path,
  });

  String? variant;
  String? path;

  factory Photo.fromJson(Map<String, dynamic> json) => Photo(
        variant: json["variant"],
        path: json["path"],
      );

  Map<String, dynamic> toJson() => {
        "variant": variant,
        "path": path,
      };
}

class ChoiceOption {
  ChoiceOption({
    this.name,
    this.title,
    required this.options,
  });

  String? name;
  String? title;
  List<String> options;

  factory ChoiceOption.fromJson(Map<String, dynamic> json) => ChoiceOption(
        name: json["name"],
        title: json["title"],
        options: List<String>.from(json["options"].map((x) => x)),
      );

  Map<String, dynamic> toJson() => {
        "name": name,
        "title": title,
        "options": List<dynamic>.from(options.map((x) => x)),
      };
}

class ProductVideo {
  ProductVideo({
    this.id,
    this.provider,
    this.playbackUrl,
    this.mp4Url,
    this.hlsUrl,
    this.thumbnailUrl,
    this.title,
    this.durationSeconds,
    this.isFeatured = false,
  });

  String? id;
  String? provider;
  String? playbackUrl;
  String? mp4Url;
  String? hlsUrl;
  String? thumbnailUrl;
  String? title;
  num? durationSeconds;
  bool isFeatured;

  String? get bestPlayableUrl {
    if (hlsUrl != null && hlsUrl!.isNotEmpty) return hlsUrl;
    if (mp4Url != null && mp4Url!.isNotEmpty) return mp4Url;
    if (playbackUrl != null && playbackUrl!.isNotEmpty) return playbackUrl;
    return null;
  }

  factory ProductVideo.fromJson(Map<String, dynamic> json) => ProductVideo(
        id: json["id"]?.toString(),
        provider: json["provider"]?.toString(),
        playbackUrl: json["playback_url"]?.toString(),
        mp4Url: json["mp4_url"]?.toString(),
        hlsUrl: json["hls_url"]?.toString(),
        thumbnailUrl: json["thumbnail_url"]?.toString(),
        title: json["title"]?.toString(),
        durationSeconds: json["duration_seconds"] is num
            ? json["duration_seconds"] as num
            : num.tryParse(json["duration_seconds"]?.toString() ?? ""),
        isFeatured: json["is_featured"] == true,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "provider": provider,
        "playback_url": playbackUrl,
        "mp4_url": mp4Url,
        "hls_url": hlsUrl,
        "thumbnail_url": thumbnailUrl,
        "title": title,
        "duration_seconds": durationSeconds,
        "is_featured": isFeatured,
      };
}
