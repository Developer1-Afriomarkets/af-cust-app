import 'dart:async';
import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:afriomarkets_cust_app/custom/input_decorations.dart';
import 'package:afriomarkets_cust_app/helpers/auth_helper.dart';
import 'package:afriomarkets_cust_app/screens/login.dart';
import 'package:afriomarkets_cust_app/screens/registration.dart';
import 'package:afriomarkets_cust_app/screens/main.dart';
import 'package:afriomarkets_cust_app/services/medusa_auth_service.dart';
import 'package:afriomarkets_cust_app/custom/toast_component.dart';

import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/l10n/app_localizations.dart';

class Otp extends StatefulWidget {
  Otp({
    Key? key,
    this.verify_by = "email",
    required this.user_id,
    this.pendingFirstName,
    this.pendingLastName,
    this.pendingEmail,
    this.pendingPhone,
    this.pendingPassword,
    this.maskedTarget,
  }) : super(key: key);

  final String verify_by;
  final int user_id;
  final String? pendingFirstName;
  final String? pendingLastName;
  final String? pendingEmail;
  final String? pendingPhone;
  final String? pendingPassword;
  final String? maskedTarget;

  @override
  _OtpState createState() => _OtpState();
}

class _OtpState extends State<Otp> {
  final TextEditingController _verificationCodeController =
      TextEditingController();
  bool _isSubmitting = false;
  int _resendCooldown = 45;
  Timer? _timer;

  @override
  void initState() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: [SystemUiOverlay.bottom]);
    _startCooldown();
    super.initState();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _resendCooldown = 45);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        t.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: [SystemUiOverlay.top, SystemUiOverlay.bottom]);
    _verificationCodeController.dispose();
    super.dispose();
  }

  onTapResend() async {
    if (_resendCooldown > 0) return;
    final phone = widget.pendingPhone ?? widget.pendingEmail ?? '';
    if (phone.isEmpty) {
      ToastComponent.showDialog('Missing phone or email to resend OTP.', context);
      return;
    }
    final res = await MedusaAuthService.sendSignupOtp(
      phone: phone,
      email: widget.pendingEmail,
    );
    if (!mounted) return;
    ToastComponent.showDialog(res.message, context);
    if (res.success) _startCooldown();
  }

  onPressConfirm() async {
    var code = _verificationCodeController.text.trim();
    if (code.length < 6) {
      ToastComponent.showDialog(
          'Please enter the 6-digit verification code.', context);
      return;
    }

    final phone = widget.pendingPhone ?? widget.pendingEmail ?? '';
    setState(() => _isSubmitting = true);

    final verifyRes = await MedusaAuthService.verifySignupOtp(
      phone: phone,
      code: code,
    );

    if (!verifyRes.valid) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ToastComponent.showDialog(verifyRes.message, context);
      }
      return;
    }

    // Complete Medusa customer registration with verified phone/email
    if (widget.pendingEmail != null && widget.pendingPassword != null) {
      final regRes = await MedusaAuthService.register(
        firstName: widget.pendingFirstName ?? 'Customer',
        lastName: widget.pendingLastName ?? '',
        email: widget.pendingEmail!,
        password: widget.pendingPassword!,
        phone: verifyRes.normalizedPhone ?? widget.pendingPhone,
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);

      if (!regRes.success) {
        ToastComponent.showDialog(
            regRes.message ?? 'Registration failed after verification.', context);
        return;
      }

      AuthHelper().setUserDataFromMedusa(regRes);
      ToastComponent.showDialog('Account verified & created!', context);
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => Main()),
        (route) => false,
      );
      return;
    }

    if (!mounted) return;
    setState(() => _isSubmitting = false);
    ToastComponent.showDialog('Verification successful!', context);
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => Login()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    String _verify_by = widget.verify_by; //phone or email
    final _screen_height = MediaQuery.of(context).size.height;
    final _screen_width = MediaQuery.of(context).size.width;
    return Directionality(
      textDirection: app_language_rtl.$ ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: Navigator.of(context).canPop()
              ? IconButton(
                  icon: Icon(Icons.arrow_back_ios_new, color: MyTheme.primaryText(context), size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                )
              : null,
        ),
        body: MyTheme.brandBackground(
          context: context,
          child: Stack(
          children: [
            // Container(
            //   width: _screen_width * (3 / 4),
            //   child: Image.asset(
            //       "assets/splash_login_registration_background_image.png"),
            // ),
            Container(
              width: double.infinity,
              child: SingleChildScrollView(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 80.0, bottom: 20),
                    child: Container(
                      width: 140,
                      height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: MyTheme.isDark(context) ? Colors.white.withOpacity(0.08) : Colors.white,
                        border: Border.all(color: MyTheme.golden.withOpacity(0.4), width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: MyTheme.golden.withOpacity(0.15),
                            blurRadius: 25,
                            spreadRadius: 5,
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Image.asset(
                          'assets/login_registration_form_logo.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24.0),
                    child: Column(
                      children: [
                        Text(
                          "${AppLocalizations.of(context)!.otp_screen_verify_your} " +
                              (_verify_by == "email"
                                  ? AppLocalizations.of(context)!.otp_screen_email_account
                                  : AppLocalizations.of(context)!.otp_screen_phone_number),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: MyTheme.primaryText(context),
                              fontSize: 22,
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: 40,
                          height: 3,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [Colors.transparent, MyTheme.golden, Colors.transparent]),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16.0),
                    child: Container(
                        width: _screen_width * (3 / 4),
                        child: _verify_by == "email"
                            ? Text(
                                AppLocalizations.of(context)!
                                    .otp_screen_enter_verification_code_to_email,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: MyTheme.secondaryText(context), fontSize: 14))
                            : Text(
                                AppLocalizations.of(context)!
                                    .otp_screen_enter_verification_code_to_phone,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: MyTheme.secondaryText(context), fontSize: 14))),
                  ),
                  Container(
                    width: _screen_width * (3 / 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                                Container(
                                  height: 52,
                                  child: TextField(
                                    controller: _verificationCodeController,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    textAlign: TextAlign.center,
                                    autofocus: false,
                                    style: TextStyle(
                                      color: MyTheme.primaryText(context),
                                      fontSize: 20,
                                      letterSpacing: 8,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    decoration:
                                        InputDecorations.buildInputDecoration_1(context,
                                            hint_text: "000000").copyWith(counterText: ''),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 40.0),
                          child: Container(
                            height: 45,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                minimumSize:
                                    Size(MediaQuery.of(context).size.width, 50),
                                backgroundColor: MyTheme.golden,
                                shape: const RoundedRectangleBorder(
                                    borderRadius: BorderRadius.all(
                                        Radius.circular(12.0))),
                              ),
                              child: _isSubmitting
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white))
                                  : Text(
                                      AppLocalizations.of(context)!
                                          .otp_screen_confirm,
                                      style: TextStyle(
                                          color: MyTheme.isDark(context)
                                              ? const Color(0xFF1A1400)
                                              : Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700),
                                    ),
                              onPressed: _isSubmitting ? null : () {
                                onPressConfirm();
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: InkWell(
                      onTap: () {
                        onTapResend();
                      },
                      child: Text(
                          AppLocalizations.of(context)!.otp_screen_resend_code,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: MyTheme.primary(context),
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              fontSize: 13)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: InkWell(
                      onTap: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          Navigator.of(context, rootNavigator: true).pushReplacement(
                            MaterialPageRoute(builder: (context) => Registration()),
                          );
                        }
                      },
                      child: Text(
                          "Back to Registration",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: MyTheme.secondaryText(context),
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              fontSize: 13)),
                    ),
                  ),
                ],
              )),
            )
          ],
        ),
      ),
      ),
    );
  }
}
