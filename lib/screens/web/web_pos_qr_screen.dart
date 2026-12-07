import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/api_client.dart';
import '../../data/app_scope.dart';
import '../../data/app_store.dart';
import '../../data/format.dart';
import '../../data/models.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../employer/employer_parts.dart';

/// W8 POS 동적 QR / W9 POS 출근 완료(전체 화면). 사장님 앱 홈 "출근 QR" 도 이 화면을 연다(좁으면 줄여서 그린다).
///
/// 데모: QR 을 누르면 오늘 아직 출근하지 않은 다음 근무자가 출근한다(W9 토스트).
class WebPosQrScreen extends StatefulWidget {
  const WebPosQrScreen({super.key});

  @override
  State<WebPosQrScreen> createState() => _WebPosQrScreenState();
}

class _WebPosQrScreenState extends State<WebPosQrScreen> {
  static const _qrSeconds = 18;

  late final Timer _timer;
  int _tick = 0;

  /// 출근 완료 토스트 (이름, 설명). 3초 뒤 사라진다.
  (String, String)? _checked;
  int _checkedAt = 0;

  /// 서버 모드: 서버가 준 QR 문자열과 만료 시각, 갱신 실패 문구.
  String? _token;
  DateTime? _expiresAt;
  String? _error;
  bool _fetching = false;
  /// 받는 중에 다시 받으라는 신호가 오면 끝난 뒤 한 번 더 받는다(받는 중인 응답은 쓰이기 전 토큰일 수 있다).
  bool _again = false;
  AppStore? _watched;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        _tick++;
        if (_tick - _checkedAt >= 3) _checked = null;
      });
      final store = AppScope.read(context);
      if (!store.remote) return;
      final exp = _expiresAt;
      // 만료 3초 전에 미리 갱신. 실패했으면 5초마다 재시도.
      if (exp == null ? _tick % 5 == 0 : DateTime.now().isAfter(exp.subtract(const Duration(seconds: 3)))) {
        _refreshToken(store);
      }
      if (_tick % 10 == 0) store.reload().catchError((Object _) {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final store = AppScope.read(context);
      if (!store.remote) return;
      _refreshToken(store);
      // 토큰은 출근 한 번에만 쓰여서, 쓰이면 서버가 새 토큰을 준다. 출근은 롱 폴링 → reload 로 알려지므로
      // 상태가 바뀔 때마다 다시 받아 다음 직원이 죽은 QR 을 스캔하지 않게 한다(롱 폴링이 끊겨도 10초 reload).
      _watched = store..addListener(_onStoreChanged);
    });
  }

  void _onStoreChanged() {
    if (_fetching) {
      _again = true;
    } else {
      _refreshToken(_watched!);
    }
  }

  Future<void> _refreshToken(AppStore store) async {
    if (_fetching) return;
    _fetching = true;
    _again = false;
    try {
      final j = await store.api!.get('/api/v1/stores/${store.store.id}/qr-token') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _token = j['token'] as String;
        _expiresAt = DateTime.parse(j['expiresAt'] as String);
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '서버와 통신하지 못했어요');
    } finally {
      _fetching = false;
    }
    if (_again && mounted) _refreshToken(store);
  }

  /// 만료까지 남은 초 (서버 모드).
  int get _remain => max(0, _expiresAt?.difference(DateTime.now()).inSeconds ?? 0);

  @override
  void dispose() {
    _timer.cancel();
    _watched?.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _scan() {
    final store = AppScope.read(context);
    final next = store
        .shiftsOn(store.today)
        .where((s) => store.attendanceFor(s.id) == null && !store.shiftEnd(s).isBefore(store.now))
        .firstOrNull;
    if (next == null) return showToast(context, '오늘 출근할 근무가 없어요');
    final a = store.clockIn(next.id);
    final late = store.lateMinutes(next);
    setState(() {
      _checkedAt = _tick;
      _checked = (
        '${store.nameOf(next.staffId)}님 출근 완료',
        '${clock(DateTime.parse(a.clockIn))} · QR 인증 · ${late > 0 ? '$late분 지각' : '정상 출근'}',
      );
    });
  }

  /// 오늘 출근 현황 한 줄 문구.
  String _status(AppStore store, Shift s) {
    final a = store.attendanceFor(s.id);
    final st = store.attendanceStatus(s);
    if (a == null) {
      return st == AttStatus.waiting ? '${hm(s.startMin)} 출근 예정' : attStyle(st).$1;
    }
    final inText = '${clock(DateTime.parse(a.clockIn))} 출근';
    if (a.clockOut != null) {
      final late = store.lateMinutes(s) > 0 ? ' · 지각' : '';
      return '$inText · ${clock(DateTime.parse(a.clockOut!))} 퇴근$late';
    }
    return store.lateMinutes(s) > 0 ? '$inText · 지각' : inText;
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final checkedIn = _checked != null;
    final today = store.shiftsOn(store.today);
    // 폰 폭에서는 여백을 줄이고, 380 폭 카드 두 개는 FittedBox 로 화면에 맞춰 줄인다.
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final pad = narrow ? 20.0 : 48.0;
    final qr = Opacity(
      opacity: checkedIn ? 0.35 : 1,
      child: Container(
        width: 380,
        height: 380,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: AppColors.surface, borderRadius: BorderRadius.circular(28)),
        child: Semantics(
          label: '출근 QR 코드',
          child: store.remote
              ? (_token == null
                  ? SizedBox(
                      width: 300,
                      child: Text(_error ?? 'QR 을 불러오는 중이에요',
                          key: const ValueKey('pos-qr-error'),
                          textAlign: TextAlign.center,
                          style: AppText.style(15, FontWeight.w500)))
                  : QrImageView(
                      key: const ValueKey('pos-qr'),
                      data: _token!,
                      size: 300,
                      backgroundColor: AppColors.surface,
                    ))
              : CustomPaint(
                  key: const ValueKey('pos-qr'),
                  size: const Size.square(300),
                  painter: _QrPainter(_tick ~/ _qrSeconds),
                ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: AppColors.textPrimary,
      body: SafeArea(
        child: Stack(fit: StackFit.expand, children: [
          Column(children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: narrow ? 20 : 36),
              child: Row(children: [
                // 디자인에 닫기 버튼이 없어 로고 탭으로 POS 모드를 빠져나간다.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).popUntil((r) => r.isFirst),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SvgPicture.asset('assets/images/app_icon.svg', width: 40, height: 40),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(store.store.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.style(18, FontWeight.w500, AppColors.surface)),
                            Text('매장 POS · 출퇴근 인증',
                                style: AppText.style(
                                    12, FontWeight.w400, AppColors.textTertiary)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(clock(store.now),
                    style: AppText.style(narrow ? 24 : 32, FontWeight.w500, AppColors.surface)),
              ]),
            ),
            Expanded(
              // 남는 높이가 있으면 화면 가운데(머리 줄 높이만큼 위로 보정), 넘치면 스크롤.
              child: LayoutBuilder(builder: (context, c) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, 112),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: max(0, c.maxHeight - 112)),
                  child: Center(
                    child: Wrap(
                      spacing: 48,
                      runSpacing: 48,
                      alignment: WrapAlignment.center,
                      children: [
                        FittedBox(fit: BoxFit.scaleDown, child: GestureDetector(
                          onTap: checkedIn || store.remote ? null : _scan,
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            qr,
                            const SizedBox(height: 22),
                            Text('스마트폰으로 QR을 스캔해 출퇴근을 기록하세요',
                                textAlign: TextAlign.center,
                                style: AppText.style(22, FontWeight.w500, AppColors.surface)),
                            const SizedBox(height: 22),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: const BoxDecoration(
                                    color: AppColors.primary, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                  store.remote
                                      ? (_error != null && _token != null
                                          ? 'QR 을 새로 받지 못했어요. 다시 시도하고 있어요'
                                          : '$_remain초 후 QR이 자동으로 바뀌어요')
                                      : '${_qrSeconds - _tick % _qrSeconds}초 후 QR이 자동으로 바뀌어요',
                                  style: AppText.style(
                                      15, FontWeight.w400, AppColors.textTertiary)),
                            ]),
                          ]),
                        )),
                        FittedBox(fit: BoxFit.scaleDown, child: Container(
                          width: 380,
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(24)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('오늘 출근 현황', style: AppText.style(16, FontWeight.w500)),
                              if (today.isEmpty) const EmptyNote('오늘 근무가 없어요'),
                              for (final s in today) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                      color: AppColors.bg,
                                      borderRadius: BorderRadius.circular(12)),
                                  child: Row(children: [
                                    Expanded(
                                        child: Text(store.nameOf(s.staffId),
                                            style: AppText.style(14, FontWeight.w500))),
                                    attStatusTag(store, s, label: _status(store, s)),
                                  ]),
                                ),
                              ],
                            ],
                          ),
                        )),
                      ],
                    ),
                  ),
                ),
              )),
            ),
          ]),
          if (_checked case (final title, final caption))
            Positioned(
              bottom: 32,
              left: 16,
              right: 16,
              child: Center(
                  child: FittedBox(fit: BoxFit.scaleDown, child: _CheckedInToast(title, caption))),
            ),
        ]),
      ),
    );
  }
}

class _CheckedInToast extends StatelessWidget {
  const _CheckedInToast(this.title, this.caption);

  final String title, caption;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
        decoration: BoxDecoration(
            color: AppColors.primary, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration:
                const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
            child: const Icon(Icons.check_rounded, size: 20, color: AppColors.primary),
          ),
          const SizedBox(width: 14),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: AppText.style(18, FontWeight.w500, AppColors.onPrimary)),
            Text(caption,
                style: AppText.style(13, FontWeight.w400, AppColors.onPrimary)),
          ]),
        ]),
      );
}

/// 출근 QR 무늬(프로토타입). [seed] 가 바뀌면 무늬가 바뀐다. 실제로 읽히는 QR 은 아니다.
class _QrPainter extends CustomPainter {
  const _QrPainter(this.seed);

  final int seed;
  static const _n = 25;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / _n;
    final ink = Paint()
      ..color = AppColors.textPrimary
      ..isAntiAlias = false;
    final paper = Paint()
      ..color = AppColors.surface
      ..isAntiAlias = false;
    final corners = [(0, 0), (_n - 7, 0), (0, _n - 7)];
    bool inCorner(int x, int y) =>
        corners.any((c) => x >= c.$1 - 1 && x <= c.$1 + 7 && y >= c.$2 - 1 && y <= c.$2 + 7);
    final rnd = Random(seed);
    for (var y = 0; y < _n; y++) {
      for (var x = 0; x < _n; x++) {
        if (!inCorner(x, y) && rnd.nextBool()) {
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), ink);
        }
      }
    }
    // 세 모서리 위치 표시: 7칸 검정 · 5칸 흰색 · 3칸 검정.
    for (final (x, y) in corners) {
      final o = Offset(x * cell, y * cell);
      canvas.drawRect(o & Size.square(cell * 7), ink);
      canvas.drawRect(o + Offset(cell, cell) & Size.square(cell * 5), paper);
      canvas.drawRect(o + Offset(cell * 2, cell * 2) & Size.square(cell * 3), ink);
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.seed != seed;
}
