import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:afriomarkets_cust_app/screens/product_details.dart';
import 'package:afriomarkets_cust_app/helpers/path_helper.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:afriomarkets_cust_app/helpers/shimmer_helper.dart';

class ProductCard extends StatefulWidget {
  final int? id;
  final String? image;
  final String? name;
  final String? main_price;
  final String? stroked_price;
  final bool? has_discount;

  const ProductCard({
    Key? key,
    this.id,
    this.image,
    this.name,
    this.main_price,
    this.stroked_price,
    this.has_discount,
  }) : super(key: key);

  @override
  _ProductCardState createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard> {
  @override
  Widget build(BuildContext context) {
    final isDark = MyTheme.isDark(context);
    final primaryColor = MyTheme.primary(context);

    return InkWell(
      onTap: () {
        Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(
            builder: (context) => ProductDetails(id: widget.id ?? 0),
          ),
        );
      },
      borderRadius: BorderRadius.circular(MyTheme.cardRadius),
      child: Container(
        decoration: MyTheme.cardDecoration(context, radius: MyTheme.cardRadius),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(MyTheme.cardRadius),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // 1. Product Image + Floating Badges
              AspectRatio(
                aspectRatio: 1.05,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    (() {
                      String? imageUrl = PathHelper.getImageUrl(widget.image);
                      return imageUrl != null
                          ? CachedNetworkImage(
                              imageUrl: imageUrl,
                              fit: BoxFit.cover,
                              placeholder: (context, url) =>
                                  ShimmerHelper().buildBasicShimmer(radius: 0),
                              errorWidget: (context, url, error) => Container(
                                color: MyTheme.border(context).withOpacity(0.2),
                                child: Icon(
                                  Icons.image_not_supported_outlined,
                                  color: MyTheme.secondaryText(context).withOpacity(0.3),
                                  size: 28,
                                ),
                              ),
                            )
                          : Container(
                              color: MyTheme.border(context).withOpacity(0.2),
                              child: Icon(
                                Icons.image_not_supported_outlined,
                                color: MyTheme.secondaryText(context).withOpacity(0.3),
                                size: 28,
                              ),
                            );
                    })(),

                    // Subtle Dark Gradient Overlay at the bottom of the image
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      height: 24,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(isDark ? 0.25 : 0.08),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Discount / Offer Badge
                    if (widget.has_discount ?? false)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [MyTheme.market_red, Color(0xFFE48629)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.25),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Text(
                            'OFFER',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // 2. Product Name & Pricing Details
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Product Title
                      Text(
                        widget.name ?? "",
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                        style: GoogleFonts.comfortaa(
                          color: MyTheme.primaryText(context),
                          fontSize: 12,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      // Price & Quick-Add Affordance
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.main_price ?? "",
                                  style: TextStyle(
                                    color: primaryColor,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.3,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (widget.has_discount ?? false)
                                  Text(
                                    widget.stroked_price ?? "",
                                    style: TextStyle(
                                      decoration: TextDecoration.lineThrough,
                                      color: MyTheme.secondaryText(context).withOpacity(0.6),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          ),
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: primaryColor.withOpacity(0.12),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: primaryColor.withOpacity(0.25),
                                width: 1,
                              ),
                            ),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 13,
                              color: primaryColor,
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
