import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:afriomarkets_cust_app/helpers/path_helper.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:afriomarkets_cust_app/helpers/shimmer_helper.dart';
import 'package:afriomarkets_cust_app/screens/seller_details.dart';
import 'package:afriomarkets_cust_app/data_model/shop_response.dart';

class StoreCard extends StatelessWidget {
  final Shop store;
  final VoidCallback? onTap;

  const StoreCard({
    Key? key,
    required this.store,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // final isDark = MyTheme.isDark(context);
    final primary = MyTheme.primary(context);

    // Image URLs
    final String? bannerUrl = PathHelper.getImageUrl(store.banner);
    final String? logoUrl = PathHelper.getImageUrl(store.logo);

    return InkWell(
      onTap: onTap ??
          () {
            Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(
                builder: (context) => SellerDetails(id: store.id ?? 0),
              ),
            );
          },
      borderRadius: BorderRadius.circular(MyTheme.cardRadiusLarge),
      child: Container(
        decoration: MyTheme.cardDecoration(
          context,
          radius: MyTheme.cardRadiusLarge,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(MyTheme.cardRadiusLarge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Banner & Floating Logo Section
              Expanded(
                flex: 4,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Banner Image
                    Positioned.fill(
                      child: bannerUrl != null && bannerUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: bannerUrl,
                              fit: BoxFit.cover,
                              placeholder: (c, u) =>
                                  ShimmerHelper().buildBasicShimmer(radius: 0),
                              errorWidget: (c, u, e) => Container(
                                decoration: const BoxDecoration(
                                  gradient: MyTheme.heroGradient,
                                ),
                              ),
                            )
                          : Container(
                              decoration: const BoxDecoration(
                                gradient: MyTheme.heroGradient,
                              ),
                            ),
                    ),

                    // Ambient Dark Gradient Overlay
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withOpacity(0.05),
                              Colors.black.withOpacity(0.55),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Verified Badge (Top-Right)
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: MyTheme.teal_accent.withOpacity(0.92),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.2),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              color: Colors.white,
                              size: 11,
                            ),
                            SizedBox(width: 4),
                            Text(
                              "VERIFIED",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Merchant Logo (Floating overlapping banner)
                    Positioned(
                      bottom: -16,
                      left: 14,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: MyTheme.surface(context),
                          shape: BoxShape.circle,
                          border: Border.all(color: MyTheme.golden, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.25),
                              blurRadius: 6,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: logoUrl != null && logoUrl.isNotEmpty
                              ? CachedNetworkImage(
                                  imageUrl: logoUrl,
                                  fit: BoxFit.cover,
                                  placeholder: (c, u) =>
                                      ShimmerHelper().buildBasicShimmer(radius: 0),
                                  errorWidget: (c, u, e) => Icon(
                                    Icons.storefront_rounded,
                                    color: MyTheme.golden,
                                    size: 22,
                                  ),
                                )
                              : Icon(
                                  Icons.storefront_rounded,
                                  color: MyTheme.golden,
                                  size: 22,
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // 2. Info Section
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            store.name ?? "Store Name",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.comfortaa(
                              color: MyTheme.primaryText(context),
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            store.tagline ?? "Authentic African artisan market",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: MyTheme.secondaryText(context),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              if (store.rating != null && (store.rating is num) && (store.rating as num) > 0) ...[
                                const Icon(
                                  Icons.star_rounded,
                                  color: MyTheme.golden,
                                  size: 14,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  "${store.rating}",
                                  style: TextStyle(
                                    color: MyTheme.primaryText(context),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (store.reviewCount != null && (store.reviewCount is num) && (store.reviewCount as num) > 0) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    "(${store.reviewCount})",
                                    style: TextStyle(
                                      color: MyTheme.secondaryText(context),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ] else ...[
                                Icon(
                                  Icons.storefront_rounded,
                                  color: primary,
                                  size: 13,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  "Verified Stall",
                                  style: TextStyle(
                                    color: MyTheme.secondaryText(context),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: primary.withOpacity(0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              color: primary,
                              size: 13,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
