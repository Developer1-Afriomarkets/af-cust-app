import 'package:afriomarkets_cust_app/data_model/slider_response.dart';
import 'package:afriomarkets_cust_app/services/supabase_service.dart';

class SlidersRepository {
  Future<SliderResponse> getSliders() async {
    try {
      final supabase = SupabaseService.client;
      // Query app_banners table for global hero sliders
      final response = await supabase.from('app_banners').select('*');
      
      if (response != null) {
        List<Slider> sliders = [];
        for (var row in response) {
          sliders.add(Slider(
            photo: row['image_url']?.toString(),
            title: row['title']?.toString(),
            subtitle: row['subtitle']?.toString(),
            type: row['type']?.toString() ?? 'PROMO',
            actionText: row['action_text']?.toString(),
            colorHex: row['color_hex']?.toString(),
          ));
        }
        
        return SliderResponse(
          success: true,
          status: 200,
          sliders: sliders,
        );
      }
    } catch (_) {}

    // Fallback to empty if DB fetch fails
    return SliderResponse(
      success: false,
      status: 500,
      sliders: [],
    );
  }
}
