import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';
import 'analytics_service.dart';
import 'backend_service.dart';
import 'storage_service.dart';
import 'auto_tr.dart';

/// One way to buy a plan on Google Play: the base plan, a free trial, or a discount offer.
class PlanOffer {
  final ProductDetails details;
  final String basePlanId;
  final String? offerId;
  final List<String> tags;
  final List<PricingPhaseWrapper> phases;
  PlanOffer(this.details, this.basePlanId, this.offerId, this.tags, this.phases);

  bool get isBase => offerId == null;
  bool get isTrial => phases.isNotEmpty && phases.first.priceAmountMicros == 0;

  /// Price the user pays after the trial / intro period (the normal recurring price).
  PricingPhaseWrapper? get recurring => phases.isEmpty ? null : phases.last;

  /// First period price (intro / discount price; 0 for a trial).
  PricingPhaseWrapper? get first => phases.isEmpty ? null : phases.first;

  /// Length of the free trial in days (P3D, P1W, P1M ...).
  int get trialDays => isTrial ? BillingService.periodDays(phases.first.billingPeriod) : 0;
}

/// Pro subscription through Google Play Billing.
///
/// Flow: load the two plans from Play → user taps one → Play shows its own
/// payment sheet → we get the purchase → the server checks it with Google and
/// saves "pro_until" → Pro is on. Without the server we trust Play on the phone.
class BillingService {
  static final BillingService instance = BillingService._();
  BillingService._();

  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;

  /// Plans loaded from Google Play (empty until loaded / when Play is not available).
  final ValueNotifier<List<ProductDetails>> products = ValueNotifier<List<ProductDetails>>([]);
  final ValueNotifier<bool> available = ValueNotifier<bool>(false);
  final ValueNotifier<bool> busy = ValueNotifier<bool>(false);

  /// Last message for the paywall ("Payment cancelled", "Pro is on!", ...).
  final ValueNotifier<String?> message = ValueNotifier<String?>(null);

  /// Set when a payment was started but did not finish (cancelled / failed):
  /// the Pro screen then offers "Try again / Start with monthly / Remind me later".
  final ValueNotifier<AbandonedCheckout?> abandoned = ValueNotifier<AbandonedCheckout?>(null);
  AbandonedCheckout? _lastBuy;

  /// User Choice Billing (India): the user picked "BrainPal UPI" on Google's choice
  /// screen. The Pro screen then opens the UPI checkout with this token.
  final ValueNotifier<UpiChoice?> upiChoice = ValueNotifier<UpiChoice?>(null);
  String _upiMode = 'off';
  String _appliedMode = '';
  StreamSubscription<GooglePlayUserChoiceDetails>? _choiceSub;

  /// Called with the admin's UPI mode. "choice" turns on Google's choice screen
  /// (only after Google approved User Choice Billing for the app).
  void applyUpiMode(String mode) {
    _upiMode = mode;
    if (_started) _applyBillingChoice();
  }

  Future<void> _applyBillingChoice() async {
    final want = _upiMode == 'choice' ? 'choice' : 'play';
    if (want == _appliedMode) return;
    if (want == 'play' && _appliedMode.isEmpty) {
      _appliedMode = 'play'; // Play billing is the default: nothing to change
      return;
    }
    _appliedMode = want;
    try {
      final add = _iap.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      if (want == 'choice') {
        await add.setBillingChoice(BillingChoiceMode.userChoiceBilling);
        _choiceSub ??= add.userChoiceDetailsStream.listen((d) {
          busy.value = false;
          final pid = d.products.isNotEmpty ? d.products.first.id : '';
          upiChoice.value = UpiChoice(d.externalTransactionToken, pid);
          AnalyticsService.instance.log('upi_chosen', {'product': pid});
        });
      } else {
        await add.setBillingChoice(BillingChoiceMode.playBillingOnly);
      }
      if (available.value) await loadProducts();
    } catch (_) {
      _appliedMode = '';
    }
  }

  bool _started = false;

  Future<void> init() async {
    if (_started) return;
    _started = true;
    try {
      _sub = _iap.purchaseStream.listen(_onPurchases, onError: (_) {});
      await _applyBillingChoice();
      available.value = await _iap.isAvailable();
      if (available.value) await loadProducts();
    } catch (_) {
      available.value = false;
    }
  }

  /// Every way to buy each plan (base plan + offers), by product id.
  final Map<String, List<PlanOffer>> _offers = {};

  /// The one-time "Pay once" pass (no AutoPay, UPI works), if it exists in Play Console.
  final ValueNotifier<ProductDetails?> pass = ValueNotifier<ProductDetails?>(null);

  Future<void> loadProducts() async {
    try {
      final res = await _iap.queryProductDetails({kProMonthlyId, kProYearlyId, kProPassId});
      final subs = <ProductDetails>[];
      _offers.clear();
      ProductDetails? passProduct;
      for (final p in res.productDetails) {
        if (p.id == kProPassId) {
          passProduct = p;
          continue;
        }
        if (p is GooglePlayProductDetails) {
          final i = p.subscriptionIndex;
          final all = p.productDetails.subscriptionOfferDetails;
          if (i != null && all != null && i < all.length) {
            final o = all[i];
            _offers.putIfAbsent(p.id, () => []).add(
                PlanOffer(p, o.basePlanId, o.offerId, o.offerTags, o.pricingPhases));
            if (o.offerId == null) subs.add(p);
            continue;
          }
        }
        subs.add(p);
        _offers.putIfAbsent(p.id, () => []).add(PlanOffer(p, '', null, const [], const []));
      }
      subs.sort((a, b) => a.id == kProYearlyId ? -1 : (b.id == kProYearlyId ? 1 : 0));
      products.value = subs;
      pass.value = passProduct;
    } catch (_) {}
  }

  /// The base plan (normal price) of a subscription.
  ProductDetails? product(String id) {
    for (final p in products.value) {
      if (p.id == id) return p;
    }
    return null;
  }

  PlanOffer? baseOffer(String id) {
    for (final o in _offers[id] ?? const <PlanOffer>[]) {
      if (o.isBase) return o;
    }
    return null;
  }

  /// Free-trial offer (Play Console → base plan → Add offer → Free trial), if the user can still get it.
  PlanOffer? trialOffer(String id) {
    for (final o in _offers[id] ?? const <PlanOffer>[]) {
      if (!o.isBase && o.isTrial) return o;
    }
    return null;
  }

  /// Discount offer: an offer tagged "discount" in Play Console (shown on the special offer screen).
  PlanOffer? discountOffer(String id) {
    for (final o in _offers[id] ?? const <PlanOffer>[]) {
      if (!o.isBase && !o.isTrial && o.tags.contains(kDiscountOfferTag)) return o;
    }
    return null;
  }

  /// "P3D" -> 3, "P1W" -> 7, "P1M" -> 30, "P1Y" -> 365.
  static int periodDays(String iso) {
    final m = RegExp(r'^P(\d+)([DWMY])$').firstMatch(iso);
    if (m == null) return 0;
    final n = int.parse(m.group(1)!);
    switch (m.group(2)) {
      case 'D':
        return n;
      case 'W':
        return n * 7;
      case 'M':
        return n * 30;
      default:
        return n * 365;
    }
  }

  String? _pendingOfferKind; // 'trial', 'discount' or null, for the purchase in progress
  int _pendingTrialDays = 0;

  /// Opens Google Play's payment sheet for a plan.
  /// [offer] = 'trial' or 'discount' to buy that offer instead of the normal price.
  Future<void> buy(String productId, {String? offer}) async {
    PlanOffer? chosen;
    if (offer == 'trial') chosen = trialOffer(productId);
    if (offer == 'discount') chosen = discountOffer(productId);
    final p = chosen?.details ?? product(productId);
    if (p == null) {
      message.value = L('Plans are not available. Make sure the app is installed from Play Store.');
      return;
    }
    busy.value = true;
    message.value = null;
    _pendingOfferKind = chosen == null ? null : offer;
    _pendingTrialDays = chosen?.trialDays ?? 0;
    _lastBuy = AbandonedCheckout(productId, offer);
    abandoned.value = null;
    AnalyticsService.instance.log('pro_buy_tap', {'product': productId, 'offer': offer ?? 'base'});
    try {
      final param = p is GooglePlayProductDetails
          ? GooglePlayPurchaseParam(productDetails: p)
          : PurchaseParam(productDetails: p);
      await _iap.buyNonConsumable(purchaseParam: param);
    } catch (_) {
      busy.value = false;
      message.value = L('Could not open Google Play. Try again.');
    }
  }

  /// "Pay once": a 30-day Pro pass bought one time (no AutoPay; UPI, cards, wallets).
  Future<void> buyPass() async {
    final p = pass.value;
    if (p == null) {
      message.value = L('Pay once is not available right now.');
      return;
    }
    busy.value = true;
    message.value = null;
    _pendingOfferKind = null;
    _lastBuy = AbandonedCheckout(kProPassId, null);
    abandoned.value = null;
    AnalyticsService.instance.log('pro_buy_tap', {'product': kProPassId});
    try {
      // Consumable, so the pass can be bought again next month
      await _iap.buyConsumable(purchaseParam: PurchaseParam(productDetails: p));
    } catch (_) {
      busy.value = false;
      message.value = L('Could not open Google Play. Try again.');
    }
  }

  /// Percent off of a plan's "discount" offer (first period vs normal price). 0 = no offer.
  int percentOff(String id) {
    final o = discountOffer(id);
    final first = o?.first, normal = o?.recurring;
    if (first == null || normal == null || normal.priceAmountMicros == 0) return 0;
    return (100 - first.priceAmountMicros * 100 / normal.priceAmountMicros).round();
  }

  /// "Remind me later" after a payment that did not finish: a notification in ~1 hour.
  /// Returns the reminder time.
  Future<DateTime> remindCheckoutLater() async {
    final at = DateTime.now().add(const Duration(hours: 1));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('checkout_remind_at_ms', at.millisecondsSinceEpoch);
    } catch (_) {}
    abandoned.value = null;
    return at;
  }

  /// "Restore purchases": Play sends old purchases back through the stream.
  Future<void> restore() async {
    busy.value = true;
    message.value = null;
    try {
      await _iap.restorePurchases();
    } catch (_) {}
    // Nothing came back after a moment -> nothing to restore.
    Future.delayed(const Duration(seconds: 4), () {
      if (busy.value) {
        busy.value = false;
        if (!StorageService.instance.isPro) message.value = L('No earlier purchase found.');
      }
    });
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      switch (p.status) {
        case PurchaseStatus.pending:
          busy.value = true;
          message.value = L('Waiting for payment…');
          break;
        case PurchaseStatus.canceled:
          busy.value = false;
          if (_lastBuy != null) {
            abandoned.value = _lastBuy;
            AnalyticsService.instance.log('checkout_abandoned', {'product': _lastBuy!.productId});
          } else {
            message.value = L('Payment cancelled.');
          }
          break;
        case PurchaseStatus.error:
          busy.value = false;
          message.value = L('Payment failed. You were not charged.');
          if (_lastBuy != null) abandoned.value = _lastBuy;
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _deliver(p);
          break;
      }
      if (p.pendingCompletePurchase) {
        try {
          await _iap.completePurchase(p);
        } catch (_) {}
      }
    }
  }

  /// Turns Pro on for a purchase (checked by the server when it is set up).
  Future<void> _deliver(PurchaseDetails p) async {
    final storage = StorageService.instance;
    final backend = BackendService.instance;
    final token = p.verificationData.serverVerificationData;
    final isPass = p.productID == kProPassId;
    final offerKind = p.status == PurchaseStatus.purchased ? _pendingOfferKind : null;
    var ok = false;
    if (isPass) {
      await _deliverPass(p, token);
      return;
    }
    if (backend.isConfigured && backend.isRegistered) {
      try {
        final until = await backend.verifyPurchase(p.productID, token, offer: offerKind ?? '');
        ok = until > DateTime.now().millisecondsSinceEpoch;
      } catch (_) {
        // Server could not check (e.g. Google not set up on the server yet):
        // trust Google Play on the phone for now.
        ok = true;
      }
    } else {
      ok = true;
    }
    if (ok) {
      await storage.setProSubscription(true);
      if (storage.proUntil.value < DateTime.now().millisecondsSinceEpoch) {
        final days = (offerKind == 'trial' && _pendingTrialDays > 0)
            ? _pendingTrialDays
            : (p.productID == kProYearlyId ? 366 : 31);
        await storage.setProUntil(DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch);
      }
      if (offerKind == 'trial' && _pendingTrialDays > 0) {
        // Reminder one day before the free trial turns into a paid plan
        final end = DateTime.now().add(Duration(days: _pendingTrialDays)).millisecondsSinceEpoch;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('trial_end_ms', end);
          await prefs.setString('trial_product', p.productID);
          await prefs.setBool('trial_reminded', false);
        } catch (_) {}
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('pro_product_id', p.productID);
        // For the "BrainPal Pro payment soon" reminder before renewal
        await prefs.setString('pro_price', product(p.productID)?.price ?? '');
        await prefs.remove('checkout_remind_at_ms');
      } catch (_) {}
      _lastBuy = null;
      abandoned.value = null;
      message.value = offerKind == 'trial' ? L('Free trial started 🎉') : L('Pro is on. Thank you! 🎉');
      AnalyticsService.instance.log('pro_purchased', {'product': p.productID, 'offer': offerKind ?? 'base'});
    } else {
      message.value = L('This purchase has ended or was refunded.');
    }
    busy.value = false;
  }

  /// The 30-day pass: checked by the server when it is set up, then Pro days are added.
  Future<void> _deliverPass(PurchaseDetails p, String token) async {
    final storage = StorageService.instance;
    final backend = BackendService.instance;
    final now = DateTime.now().millisecondsSinceEpoch;
    var until = 0;
    if (backend.isConfigured && backend.isRegistered) {
      try {
        until = await backend.verifyPass(p.productID, token);
      } catch (_) {
        until = 0;
      }
    }
    if (until <= now) {
      // No server (or it could not check): add the days on the phone, once per purchase.
      final prefs = await SharedPreferences.getInstance();
      final key = 'pass_used_${token.hashCode}';
      if (prefs.getBool(key) == true) {
        busy.value = false;
        return;
      }
      await prefs.setBool(key, true);
      final from = storage.proUntil.value > now ? storage.proUntil.value : now;
      until = from + Duration(days: kProPassDays).inMilliseconds;
    }
    await storage.setProUntil(until);
    _lastBuy = null;
    abandoned.value = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('checkout_remind_at_ms');
    } catch (_) {}
    message.value = Lf('Pro is on for {0} days. Thank you! 🎉', [kProPassDays]);
    AnalyticsService.instance.log('pro_purchased', {'product': p.productID, 'offer': 'pass'});
    busy.value = false;
  }

  /// After Google login: quietly ask Play for this account's subscription (no messages).
  Future<void> restoreSilently() async {
    try {
      await init();
      if (available.value) await _iap.restorePurchases();
    } catch (_) {}
  }

  /// When Pro days run out, switch Pro off (called at app start).
  Future<void> refreshExpiry() async {
    final storage = StorageService.instance;
    if (storage.hasProSubscription.value &&
        storage.proUntil.value > 0 &&
        storage.proUntil.value < DateTime.now().millisecondsSinceEpoch) {
      await storage.setProSubscription(false);
      // A renewed subscription comes back through restore().
      if (available.value) {
        try {
          await _iap.restorePurchases();
        } catch (_) {}
      }
    }
  }

  void dispose() => _sub?.cancel();
}

/// A payment that was started but not finished.
class AbandonedCheckout {
  final String productId;
  final String? offer;
  const AbandonedCheckout(this.productId, this.offer);
}

/// Google's choice screen result: pay with BrainPal UPI instead of Google Play.
class UpiChoice {
  final String externalTransactionToken;
  final String productId;
  const UpiChoice(this.externalTransactionToken, this.productId);
}
