import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../data/app_scope.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../email_auth_screen.dart';
import '../mobile_boot.dart';
import 'kakao_consent_screen.dart';
import '../web/web_url.dart';


/// A1 로그인 (앱 진입점).
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.surface,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      GestureDetector(
                        // 서버 모드: 로고 길게 누르기 = 테스트 계정 로그인
                        onLongPress: AppScope.read(context).remote
                            ? () => testAccountLogin(context)
                            : null,
                        child: SvgPicture.asset('assets/images/app_icon.svg', width: 88, height: 88),
                      ),
                      const SizedBox(height: 16),
                      Text('돈벌래', style: AppText.style(34, FontWeight.w500)),
                      const SizedBox(height: 16),
                      Text(
                        '사장님의 행정 부담은 덜고,\n알바생의 권리는 지키는\n스마트 매장 관리',
                        textAlign: TextAlign.center,
                        style: AppText.style(
                                16, FontWeight.w400, AppColors.textSecondary)
                            .copyWith(height: 1.5),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
                child: Column(
                  children: [
                    KakaoButton('카카오로 시작하기',
                        onPressed: () => AppScope.read(context).remote
                            ? (kIsWeb
                                ? navigateTo(AppScope.read(context).api!.kakaoLoginUrl)
                                : kakaoAppLogin(context))
                            : Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => const KakaoConsentScreen()))),
                    // 데모에는 서버가 없어 이메일 로그인이 없다.
                    if (AppScope.read(context).remote) ...[
                      const SizedBox(height: 10),
                      AppButton('이메일로 시작하기',
                          variant: AppButtonVariant.outline,
                          onPressed: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => const EmailAuthScreen()))),
                    ],
                    const SizedBox(height: 12),
                    Text('로그인 후 사장님 / 알바생 역할을 선택해요',
                        style: AppText.style(
                            13, FontWeight.w400, AppColors.textTertiary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

/// 카카오 노란 버튼 (radius 14).
class KakaoButton extends StatelessWidget {
  const KakaoButton(this.label, {super.key, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.kakao,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
                child: Text(label, style: AppText.style(16, FontWeight.w500))),
          ),
        ),
      );
}
