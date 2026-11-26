import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/services/medusa_auth_service.dart';

class AuthHelper {
  /// Called after a successful legacy API login response.
  /// (Kept for any remaining legacy paths.)
  setUserData(loginResponse) {
    if (loginResponse.result == true) {
      is_logged_in.$ = true;
      is_logged_in.save();
      access_token.$ = loginResponse.access_token ?? "";
      access_token.save();
      user_id.$ = loginResponse.user?.id ?? 0;
      user_id.save();
      user_name.$ = loginResponse.user?.name ?? "";
      user_name.save();
      user_email.$ = loginResponse.user?.email ?? "";
      user_email.save();
      user_phone.$ = loginResponse.user?.phone ?? "";
      user_phone.save();
      avatar_original.$ = loginResponse.user?.avatar_original ?? "";
      avatar_original.save();
    }
  }

  /// Called after a successful Medusa auth operation (login / register /
  /// session restore). Updates all SharedValue globals so every screen
  /// correctly sees the user as logged in, while NEVER wiping an existing
  /// valid access token when a profile refresh omits `result.token`.
  void setUserDataFromMedusa(AuthResult result) {
    if (!result.success) return;

    is_logged_in.$ = true;
    is_logged_in.save();

    user_name.$ = result.customerName;
    user_name.save();

    user_email.$ = result.customerEmail;
    user_email.save();

    user_phone.$ = result.customerPhone;
    user_phone.save();

    // Medusa customers use string IDs (cus_...). Store a stable int hash
    // so legacy code reading user_id.$ keeps working.
    final idStr = result.customerId;
    if (idStr.isNotEmpty) {
      user_id.$ = MedusaAuthService.stableId(idStr);
      user_id.save();
    }

    // Preserve real Medusa Bearer JWT; never overwrite with empty string.
    final incomingToken = result.token;
    if (incomingToken != null && incomingToken.isNotEmpty) {
      access_token.$ = incomingToken;
      access_token.save();
    }
  }

  /// Signs out of Medusa (clearing stored JWT, session cookie, customer ID),
  /// clears cached cart ID, and resets all persisted user SharedValues.
  Future<void> clearUserData() async {
    await MedusaAuthService.logout();

    is_logged_in.$ = false;
    is_logged_in.save();
    access_token.$ = "";
    access_token.save();
    user_id.$ = 0;
    user_id.save();
    user_name.$ = "";
    user_name.save();
    user_email.$ = "";
    user_email.save();
    user_phone.$ = "";
    user_phone.save();
    avatar_original.$ = "";
    avatar_original.save();
    medusa_cart_id.$ = "";
    medusa_cart_id.save();
  }
}
