import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/app_scope.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'mobile_boot.dart';

enum _Mode { login, signup, reset }

/// 이메일 로그인 · 회원가입 · 비밀번호 재설정 (앱·웹 공용, 서버 모드 전용).
/// 가입과 재설정은 메일로 받은 6자리 인증 코드를 확인한다.
class EmailAuthScreen extends StatefulWidget {
  const EmailAuthScreen({super.key});

  @override
  State<EmailAuthScreen> createState() => _EmailAuthScreenState();
}

class _EmailAuthScreenState extends State<EmailAuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  final _name = TextEditingController();
  final _code = TextEditingController();
  var _mode = _Mode.login;
  var _busy = false;
  var _codeSent = false;

  @override
  void dispose() {
    for (final c in [_email, _password, _password2, _name, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _mail => _email.text.trim();

  /// 입력이 모자라면 그 이유, 아니면 null.
  String? get _inputError {
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_mail)) return '이메일 주소를 확인해 주세요';
    if (_mode == _Mode.login) return _password.text.isEmpty ? '비밀번호를 입력해 주세요' : null;
    if (_mode == _Mode.signup && _name.text.trim().isEmpty) return '이름을 입력해 주세요';
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) return '메일로 받은 인증 코드 6자리를 입력해 주세요';
    if (_password.text.length < 8) return '비밀번호는 8자 이상으로 정해 주세요';
    if (_mode == _Mode.signup && _password.text != _password2.text) return '비밀번호 확인이 비밀번호와 달라요';
    return null;
  }

  void _setMode(_Mode mode) => setState(() {
        _mode = mode;
        _codeSent = false;
        _code.clear();
        _password.clear();
        _password2.clear();
      });

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    } catch (_) {
      if (mounted) showToast(context, '서버와 통신하지 못했어요');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_mail)) {
      showToast(context, '이메일 주소를 확인해 주세요');
      return;
    }
    final api = AppScope.read(context).api!;
    await _run(() async {
      await api.post('/api/auth/email/code',
          {'email': _mail, 'purpose': _mode == _Mode.signup ? 'signup' : 'reset'});
      if (!mounted) return;
      setState(() => _codeSent = true);
      showToast(context, '인증 코드를 메일로 보냈어요');
    });
  }

  Future<void> _submit() async {
    final error = _inputError;
    if (error != null) {
      showToast(context, error);
      return;
    }
    final api = AppScope.read(context).api!;
    final code = _code.text.trim();
    await _run(() async {
      switch (_mode) {
        case _Mode.login:
          final j = await api.post('/api/auth/email/login', {'email': _mail, 'password': _password.text});
          if (mounted) await enterWithTokens(context, j as Map<String, dynamic>);
        case _Mode.signup:
          final j = await api.post('/api/auth/email/signup',
              {'email': _mail, 'code': code, 'password': _password.text, 'name': _name.text.trim()});
          if (mounted) await enterWithTokens(context, j as Map<String, dynamic>);
        case _Mode.reset:
          await api.post('/api/auth/email/password', {'email': _mail, 'code': code, 'password': _password.text});
          if (!mounted) return;
          _setMode(_Mode.login);
          showToast(context, '비밀번호를 바꿨어요. 새 비밀번호로 로그인해 주세요');
      }
    });
  }

  Widget _link(String label, _Mode mode) => TextButton(
        onPressed: _busy ? null : () => _setMode(mode),
        child: Text(label, style: AppText.style(14, FontWeight.w500, AppColors.textSecondary)),
      );

  @override
  Widget build(BuildContext context) {
    final (title, action, doing) = switch (_mode) {
      _Mode.login => ('이메일로 로그인', '로그인', '로그인 중…'),
      _Mode.signup => ('이메일로 회원가입', '가입하기', '가입 중…'),
      _Mode.reset => ('비밀번호 재설정', '비밀번호 바꾸기', '바꾸는 중…'),
    };
    final needsCode = _mode != _Mode.login;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppHeader(title),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_mode == _Mode.signup) ...[
                    LabeledField('이름',
                        child: AppTextField(
                            controller: _name,
                            hint: '실명을 입력해 주세요',
                            maxLength: 50,
                            autofillHints: const [AutofillHints.name])),
                    const SizedBox(height: 8),
                  ],
                  LabeledField('이메일',
                      child: AppTextField(
                          controller: _email,
                          hint: 'name@example.com',
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email])),
                  if (needsCode) ...[
                    const SizedBox(height: 12),
                    AppButton(_codeSent ? '인증 코드 다시 받기' : '인증 코드 받기',
                        variant: AppButtonVariant.soft,
                        verticalPadding: 13,
                        fontSize: 15,
                        onPressed: _busy ? null : _sendCode),
                    const SizedBox(height: 20),
                    LabeledField('인증 코드',
                        child: AppTextField(
                            controller: _code,
                            hint: '메일로 받은 6자리',
                            keyboardType: TextInputType.number,
                            autofillHints: const [AutofillHints.oneTimeCode])),
                  ],
                  const SizedBox(height: 20),
                  LabeledField(_mode == _Mode.reset ? '새 비밀번호' : '비밀번호',
                      child: AppTextField(
                          controller: _password,
                          hint: needsCode ? '8자 이상' : null,
                          obscureText: true,
                          autofillHints: [needsCode ? AutofillHints.newPassword : AutofillHints.password])),
                  if (_mode == _Mode.signup) ...[
                    const SizedBox(height: 20),
                    LabeledField('비밀번호 확인',
                        child: AppTextField(
                            controller: _password2,
                            hint: '비밀번호를 한 번 더 입력해 주세요',
                            obscureText: true,
                            autofillHints: const [AutofillHints.newPassword])),
                  ],
                  const SizedBox(height: 28),
                  AppButton(_busy ? doing : action, onPressed: _busy ? null : _submit),
                  const SizedBox(height: 12),
                  if (_mode == _Mode.login)
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _link('회원가입', _Mode.signup),
                      _link('비밀번호를 잊었어요', _Mode.reset),
                    ])
                  else
                    _link('로그인으로 돌아가기', _Mode.login),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
