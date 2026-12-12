import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/analytics_service.dart';
import '../services/backend_service.dart';
import '../services/native_bridge_service.dart';
import '../services/remote_settings.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// Opens the UPI checkout. Returns true when Pro got turned on.
Future<bool> openUpiCheckout(BuildContext context, {required String plan, String externalToken = ''}) async {
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => UpiCheckoutScreen(plan: plan, externalToken: externalToken),
  ));
  return ok == true;
}

/// Pay once with UPI through Razorpay, like the real app:
///  - "Pay using UPI app" (opens Razorpay's page: GPay, PhonePe, Paytm ...)
///  - "Scan QR" (QR + 15:00 timer, scan from any phone)
///  - "Ask Parent to Scan & Pay" (share the payment link on WhatsApp)
/// The app checks every few seconds; the server also gets Razorpay's webhook,
/// so Pro turns on even if the app was closed.
class UpiCheckoutScreen extends StatefulWidget {
  final String plan; // "year" | "pass"
  final String externalToken; // from Google's choice screen ('' in test mode)
  const UpiCheckoutScreen({super.key, required this.plan, this.externalToken = ''});

  @override
  State<UpiCheckoutScreen> createState() => _UpiCheckoutScreenState();
}

enum _Stage { choose, loading, qr, waiting, verifying, done, error }

class _UpiCheckoutScreenState extends State<UpiCheckoutScreen> {
  final backend = BackendService.instance;
  late String _plan = widget.plan;
  _Stage _stage = _Stage.choose;
  String _error = '';
  String _ref = '';
  String _url = '';
  String _linkUrl = ''; // payment link, made once and reused for "share"
  String _linkRef = '';
  int _expiresMs = 0;
  Timer? _poll;
  Timer? _tick;

  List<UpiPlan> get _plans => RemoteSettings.instance.upiPlans;
  UpiPlan? get _current {
    for (final p in _plans) {
      if (p.id == _plan) return p;
    }
    return _plans.isNotEmpty ? _plans.first : null;
  }

  @override
  void initState() {
    super.initState();
    if (_current != null) _plan = _current!.id;
    AnalyticsService.instance.log('upi_checkout_view', {'plan': _plan});
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  String _err(Object e) {
    final s = e.toString().toLowerCase();
    if (s.contains('socket') || s.contains('network') || s.contains('host')) return t('upi_no_internet');
    return t('upi_unavailable');
  }

  Future<void> _start(String method, {bool share = false}) async {
    HapticFeedback.lightImpact();
    // Reuse the link we already made (share it again, or open it again)
    if (method == 'link' && _linkUrl.isNotEmpty) {
      return share ? _share() : _openLink();
    }
    setState(() => _stage = _Stage.loading);
    try {
      final r = await backend.upiStart(_plan, method, externalToken: widget.externalToken);
      if (!mounted) return;
      _expiresMs = (r['expires_ms'] as num?)?.toInt() ?? 0;
      if (method == 'qr') {
        _ref = r['ref'] as String;
        _url = r['url'] as String;
        setState(() => _stage = _Stage.qr);
        _tick?.cancel();
        _tick = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          if (_expiresMs > 0 && DateTime.now().millisecondsSinceEpoch > _expiresMs && _stage == _Stage.qr) {
            _poll?.cancel();
            setState(() {
              _stage = _Stage.error;
              _error = t('upi_qr_expired');
            });
          } else {
            setState(() {});
          }
        });
        _watch(_ref);
      } else {
        _linkRef = r['ref'] as String;
        _linkUrl = r['url'] as String;
        if (_linkUrl.isEmpty) throw Exception('no link');
        _watch(_linkRef);
        share ? await _share() : await _openLink();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.error;
          _error = _err(e);
        });
      }
    }
  }

  Future<void> _openLink() async {
    setState(() => _stage = _Stage.waiting);
    await NativeBridgeService.instance.openUrl(_linkUrl);
  }

  Future<void> _share() async {
    final p = _current;
    final text = tf('upi_share_text', {'p': '₹${p?.rupees ?? ''}', 'u': _linkUrl});
    final ok = await backend.shareText(text, whatsapp: true);
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: _linkUrl));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('upi_link_copied'))));
    }
    if (mounted) setState(() => _stage = _Stage.waiting);
  }

  /// Asks the server every 4 s until the payment is in.
  void _watch(String ref) {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _check(ref));
  }

  Future<void> _check(String ref) async {
    try {
      final r = await backend.upiStatus(ref);
      if (r['paid'] == true) {
        _poll?.cancel();
        _tick?.cancel();
        if (!mounted) return;
        setState(() => _stage = _Stage.verifying);
        final until = (r['pro_until'] as num?)?.toInt() ?? 0;
        if (until > 0) await StorageService.instance.setProUntil(until);
        AnalyticsService.instance.log('pro_purchased', {'product': 'upi_$_plan', 'offer': 'upi'});
        await Future.delayed(const Duration(milliseconds: 900));
        if (mounted) setState(() => _stage = _Stage.done);
      }
    } catch (_) {
      // keep trying quietly (no internet for a moment)
    }
  }

  String _left() {
    final ms = _expiresMs - DateTime.now().millisecondsSinceEpoch;
    if (ms <= 0) return '00:00';
    final s = ms ~/ 1000;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = _current;
    return PopScope(
      // While the payment is being checked, going back would hide the result.
      canPop: _stage != _Stage.verifying,
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          backgroundColor: AppTheme.background,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded, color: AppTheme.textGrey),
            onPressed: () => Navigator.pop(context, _stage == _Stage.done),
          ),
        ),
        body: SafeArea(
          child: p == null
              ? Center(child: Text(t('upi_unavailable'), style: GoogleFonts.inter(color: AppTheme.textGrey)))
              : Padding(padding: const EdgeInsets.fromLTRB(22, 0, 22, 18), child: _body(p)),
        ),
      ),
    );
  }

  Widget _body(UpiPlan p) {
    switch (_stage) {
      case _Stage.loading:
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(color: AppTheme.primaryPeach),
            const SizedBox(height: 16),
            Text(t('upi_preparing'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
          ]),
        );
      case _Stage.qr:
        return _qrView(p);
      case _Stage.waiting:
        return _waitingView();
      case _Stage.verifying:
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(color: AppTheme.primaryPeach),
            const SizedBox(height: 18),
            Text(t('upi_verifying'),
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
            const SizedBox(height: 8),
            Text(t('upi_dont_close'), textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey)),
          ]),
        );
      case _Stage.done:
        return Column(children: [
          const Spacer(),
          const Text('🎉', style: TextStyle(fontSize: 72)),
          const SizedBox(height: 12),
          Text(t('upi_success'),
              style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
          const SizedBox(height: 6),
          Text(t('upi_all_set'), style: GoogleFonts.inter(fontSize: 17, color: AppTheme.textGrey)),
          const Spacer(),
          PeachButton(label: t('btn_continue_upi'), onTap: () => Navigator.pop(context, true)),
        ]);
      case _Stage.error:
        return Column(children: [
          const Spacer(),
          const Icon(Icons.error_outline_rounded, color: AppTheme.accentRed, size: 56),
          const SizedBox(height: 12),
          Text(_error, textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 17, color: AppTheme.textWhite)),
          const Spacer(),
          PeachButton(label: t('upi_try_again'), onTap: () => setState(() => _stage = _Stage.choose)),
        ]);
      case _Stage.choose:
        return _chooseView(p);
    }
  }

  Widget _chooseView(UpiPlan p) {
    return ListView(
      children: [
        Text(tf('upi_pay_once', {'p': '₹${p.rupees}'}),
            style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
        const SizedBox(height: 6),
        Text(p.id == 'year' ? t('upi_year_sub') : tf('upi_days_sub', {'n': p.days}),
            style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
        if (_plans.length > 1) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              for (final x in _plans)
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _plan = x.id;
                      _linkUrl = '';
                      _linkRef = '';
                    }),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: x.id == _plan ? const Color(0xFF2A1C10) : AppTheme.card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: x.id == _plan ? AppTheme.primaryPeach : const Color(0xFF2A2721), width: 2),
                      ),
                      child: Column(children: [
                        Text(x.id == 'year' ? t('upi_plan_year') : tf('upi_plan_days', {'n': x.days}),
                            style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                        Text('₹${x.rupees}',
                            style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
                      ]),
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Text(t('upi_pay_via'), style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
        const SizedBox(height: 10),
        _option(Icons.phone_android_rounded, t('upi_apps'), t('upi_apps_sub'), () => _start('link')),
        _option(Icons.qr_code_2_rounded, t('upi_scan_qr'), t('upi_scan_qr_sub'), () => _start('qr')),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            const Expanded(child: Divider(color: Color(0xFF2A2721))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(t('upi_or'), style: GoogleFonts.inter(color: AppTheme.textSubtle)),
            ),
            const Expanded(child: Divider(color: Color(0xFF2A2721))),
          ]),
        ),
        _option(Icons.family_restroom_rounded, t('upi_ask_parent'), t('upi_ask_parent_sub'),
            () => _start('link', share: true)),
        const SizedBox(height: 18),
        Text(t('upi_secure'), textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textSubtle)),
      ],
    );
  }

  Widget _option(IconData icon, String title, String sub, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF3A2614)),
            child: Icon(icon, color: AppTheme.primaryPeach),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
              Text(sub, style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.textGrey),
        ]),
      ),
    );
  }

  Widget _qrView(UpiPlan p) {
    return Column(children: [
      Text(tf('upi_scan_to_pay', {'p': '₹${p.rupees}'}),
          style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
      const SizedBox(height: 6),
      Text(t('upi_scan_hint'), textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey)),
      const SizedBox(height: 18),
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
          child: Image.network(
            _url,
            fit: BoxFit.contain,
            semanticLabel: t('upi_qr_label'),
            loadingBuilder: (c, child, prog) =>
                prog == null ? child : const Center(child: CircularProgressIndicator(color: AppTheme.primaryPeach)),
            errorBuilder: (c, e, s) => Center(child: Text(t('upi_unavailable'), textAlign: TextAlign.center)),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(_left(), style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
      Text(t('upi_dont_close'), textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
      const SizedBox(height: 10),
      TextButton(
        onPressed: () => _start('link', share: true),
        child: Text(t('upi_share_link'), style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
      ),
    ]);
  }

  Widget _waitingView() {
    return Column(children: [
      const Spacer(),
      const CircularProgressIndicator(color: AppTheme.primaryPeach),
      const SizedBox(height: 18),
      Text(t('upi_processing'),
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
      const SizedBox(height: 8),
      Text(t('upi_waiting_sub'), textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey)),
      const Spacer(),
      OutlineWideButton(label: t('upi_open_again'), icon: Icons.open_in_new_rounded, onTap: _openLink),
      const SizedBox(height: 10),
      OutlineWideButton(label: t('upi_share_link'), icon: Icons.share_rounded, onTap: _share),
      TextButton(
        onPressed: () {
          _poll?.cancel();
          setState(() => _stage = _Stage.choose);
        },
        child: Text(t('upi_other_method'), style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
      ),
    ]);
  }
}
