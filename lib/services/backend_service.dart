import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';
import 'native_bridge_service.dart';
import 'storage_service.dart';
import 'auto_tr.dart';

class BackendException implements Exception {
  final String code;
  final String message;
  BackendException(this.code, this.message);
  @override
  String toString() => message;
}

/// One row of the battle leaderboard (same fields as BrainPal's DuelCountResponse).
class DuelEntry {
  final String brUserId;
  final String displayName;
  final int count;
  final int rotScore;
  final String statsDate;
  final bool isMe;
  final bool isUninstalled;
  final int dailyLimit;
  final int lastSyncMs;

  DuelEntry({
    required this.brUserId,
    required this.displayName,
    required this.count,
    required this.rotScore,
    required this.statsDate,
    required this.isMe,
    required this.isUninstalled,
    required this.dailyLimit,
    required this.lastSyncMs,
  });

  factory DuelEntry.fromJson(Map<String, dynamic> j) => DuelEntry(
        brUserId: j['br_user_id'] as String? ?? '',
        displayName: j['display_name'] as String? ?? 'Your Friend',
        count: (j['count'] as num?)?.toInt() ?? 0,
        rotScore: (j['rot_score'] as num?)?.toInt() ?? 0,
        statsDate: j['stats_date'] as String? ?? '',
        isMe: j['is_me'] == true,
        isUninstalled: j['is_uninstalled'] == true,
        dailyLimit: (j['daily_limit'] as num?)?.toInt() ?? 50,
        lastSyncMs: (j['last_sync_ms'] as num?)?.toInt() ?? 0,
      );
}

class ReceivedReaction {
  final String fromName;
  final String kind;
  final int? friendReels;
  ReceivedReaction(this.fromName, this.kind, this.friendReels);
}

/// Talks to the BrainPal backend (battle, invites, reactions).
class BackendService {
  static final BackendService instance = BackendService._internal();
  BackendService._internal();

  static const MethodChannel _channel = MethodChannel('com.brainpal.app/service');

  SharedPreferences? _prefs;
  String? _token;

  final ValueNotifier<String?> myUserId = ValueNotifier<String?>(null);
  final ValueNotifier<String> myName = ValueNotifier<String>('');
  final ValueNotifier<String> googleEmail = ValueNotifier<String>('');
  /// Google profile photo link (empty = show the initial instead).
  final ValueNotifier<String> googlePhoto = ValueNotifier<String>('');

  bool get googleConfigured => kGoogleServerClientId.trim().isNotEmpty;

  bool get isConfigured => kBackendUrl.trim().isNotEmpty;

  /// Called after register / Google login (main.dart uses it to send the push token).
  static void Function()? onAccountReady;
  bool get isRegistered => _token != null && myUserId.value != null;
  String get _base => kBackendUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    // The native accessibility service reads these to upload counts in the background.
    await _prefs?.setString('backend_url', isConfigured ? _base : '');
    _token = _prefs?.getString('backend_token');
    myUserId.value = _prefs?.getString('backend_user_id');
    myName.value = _prefs?.getString('backend_display_name') ?? StorageService.instance.userName.value;
    googleEmail.value = _prefs?.getString('backend_google_email') ?? '';
    googlePhoto.value = _prefs?.getString('backend_google_photo') ?? '';
    if (isRegistered) syncNow();
  }

  // ── HTTP helpers ──────────────────────────────────────────────────────────
  Future<dynamic> _request(String method, String path,
      {Map<String, String>? query, Object? body, bool auth = true}) async {
    if (!isConfigured) throw BackendException('not_configured', 'Server is not set up yet.');
    if (auth && _token == null) throw BackendException('not_registered', 'Please create your battle profile first.');
    final uri = Uri.parse('$_base$path').replace(queryParameters: query);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (auth && _token != null) 'Authorization': 'Bearer $_token',
    };
    http.Response res;
    try {
      final encoded = body == null ? null : jsonEncode(body);
      final future = method == 'GET'
          ? http.get(uri, headers: headers)
          : http.post(uri, headers: headers, body: encoded);
      res = await future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw BackendException('timeout', 'Server is taking too long. Try again.');
    } catch (_) {
      throw BackendException('network', 'No internet connection. Check your network and try again.');
    }

    dynamic data;
    try {
      data = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      data = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;

    final code = (data is Map && data['error'] is String) ? data['error'] as String : 'http_${res.statusCode}';
    if (code == 'invalid_token') {
      // Account was deleted on the server: start over
      await _clearAccount();
    }
    throw BackendException(code, _messageFor(code));
  }

  String _messageFor(String code) {
    switch (code) {
      case 'user_not_found':
        return L('No ReelBreak user with this code. Check the code and try again.');
      case 'invalid_code':
        return L('That code doesn\'t look right.');
      case 'cannot_invite_self':
        return L('That\'s your own code! Share it with a friend.');
      case 'friend_limit_reached':
        return L('Friend limit reached (50).');
      case 'not_friends':
        return L('You are not friends anymore.');
      case 'too_many_reactions':
        return L('Easy! You sent enough reactions today.');
      case 'too_many_requests':
        return L('Too many tries. Please wait a bit.');
      case 'google_not_configured':
        return L('Google login is not set up on the server yet.');
      case 'invalid_google_token':
        return L('Google sign-in could not be verified. Try again.');
      case 'backup_too_large':
        return L('Backup is too large.');
      case 'invalid_token':
        return L('Your battle profile was reset. Please create it again.');
      default:
        return Lf('Something went wrong ({0}). Try again.', [code]);
    }
  }

  Future<void> _clearAccount() async {
    _token = null;
    myUserId.value = null;
    await _prefs?.remove('backend_token');
    await _prefs?.remove('backend_user_id');
  }

  String _today() => StorageService.instance.formatDate(StorageService.instance.dayNow());

  // ── Account ───────────────────────────────────────────────────────────────
  Future<void> register(String displayName) async {
    String deviceId = '';
    try {
      deviceId = await _channel.invokeMethod<String>('getDeviceId') ?? '';
    } catch (_) {}
    final data = await _request('POST', '/auth/register',
        auth: false, body: {'display_name': displayName.trim(), 'android_device_id': deviceId});
    _token = data['token'] as String;
    myUserId.value = data['br_user_id'] as String;
    myName.value = displayName.trim();
    await _prefs?.setString('backend_token', _token!);
    await _prefs?.setString('backend_user_id', myUserId.value!);
    await _prefs?.setString('backend_display_name', myName.value);
    await syncNow();
    await flushFoundVia();
    onAccountReady?.call();
  }

  Future<void> updateName(String displayName) async {
    await _request('POST', '/auth/profile', body: {'display_name': displayName.trim()});
    myName.value = displayName.trim();
    await _prefs?.setString('backend_display_name', myName.value);
  }

  /// Ask the native side to upload today's counts right now.
  Future<void> syncNow() async {
    if (!isRegistered) return;
    try {
      await _channel.invokeMethod('syncNow');
    } catch (_) {}
  }

  Future<void> _saveSession(Map<String, dynamic> data) async {
    _token = data['token'] as String;
    myUserId.value = data['br_user_id'] as String;
    myName.value = (data['display_name'] as String?) ?? myName.value;
    await _prefs?.setString('backend_token', _token!);
    await _prefs?.setString('backend_user_id', myUserId.value!);
    await _prefs?.setString('backend_display_name', myName.value);
    onAccountReady?.call();
  }

  /// Google login. Links Google to this phone's account, or (new phone / reinstall)
  /// switches to the account that already uses this Google login. Returns true if an
  /// existing account was restored.
  Future<bool> signInWithGoogle() async {
    if (!googleConfigured) {
      throw BackendException('google_not_configured', 'Google login is not set up yet (lib/config.dart).');
    }
    Map<String, String> g;
    try {
      g = await NativeBridgeService.instance.googleSignIn(kGoogleServerClientId);
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') throw BackendException('cancelled', 'Sign-in cancelled.');
      if (e.code == 'NO_ACCOUNT') {
        throw BackendException('no_account', 'There is no Google account on this phone yet. Add one in Settings → Accounts.');
      }
      throw BackendException('google_failed', 'Sign-in failed. Please try again.');
    }
    String deviceId = '';
    try {
      deviceId = await _channel.invokeMethod<String>('getDeviceId') ?? '';
    } catch (_) {}
    final data = await _request('POST', '/auth/google',
        auth: _token != null, body: {'id_token': g['idToken'], 'android_device_id': deviceId});
    await _saveSession(data as Map<String, dynamic>);
    googleEmail.value = (data['email'] as String?) ?? g['email'] ?? '';
    await _prefs?.setString('backend_google_email', googleEmail.value);
    googlePhoto.value = _bigPhoto(g['photo'] ?? '');
    await _prefs?.setString('backend_google_photo', googlePhoto.value);
    await syncNow();
    return data['restored'] == true;
  }

  /// Google gives a small 96px photo; ask for a sharper one.
  String _bigPhoto(String url) {
    if (url.isEmpty) return url;
    return url.replaceFirst(RegExp(r'=s\d+(-c)?$'), '=s256-c');
  }

  Future<void> logout() async {
    try {
      await _request('POST', '/auth/logout');
    } catch (_) {}
    await _clearAccount();
    googleEmail.value = '';
    await _prefs?.remove('backend_google_email');
    googlePhoto.value = '';
    await _prefs?.remove('backend_google_photo');
  }

  /// Deletes the account and all its data on the server.
  Future<void> deleteAccount() async {
    if (isRegistered) await _request('POST', '/account/delete');
    await _clearAccount();
    googleEmail.value = '';
    await _prefs?.remove('backend_google_email');
    googlePhoto.value = '';
    await _prefs?.remove('backend_google_photo');
  }

  /// Backs up quietly when signed in with Google: at most every 15 min (or [force]).
  /// Called when the app goes to the background and when it opens, so a reinstall
  /// brings back up-to-date counts after Google sign-in.
  Future<void> autoBackup({bool force = false}) async {
    if (!isConfigured || !isRegistered || googleEmail.value.isEmpty) return;
    final last = _prefs?.getInt('last_cloud_backup_ms') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - last < 15 * 60 * 1000) return;
    try {
      await uploadBackup();
      await _prefs?.setInt('last_cloud_backup_ms', now);
    } catch (_) {}
  }

  Future<int> uploadBackup() async {
    final data = StorageService.instance.exportBackup();
    await _request('POST', '/backup/upload', body: {'data': data});
    return data.length;
  }

  /// Restores settings + history from the cloud. Returns number of values restored (0 = no backup).
  /// Brings back the day-by-day counts the server has (battle sync).
  /// Returns days merged, or -1 when the server could not be reached.
  Future<int> restoreHistoryFromServer() async {
    if (!isConfigured || !isRegistered) return -1;
    try {
      final r = await _request('GET', '/stats/my_history');
      final days = (r is Map ? r['days'] : null);
      if (days is! List) return -1;
      return StorageService.instance.mergeServerHistory(days.whereType<Map>().toList());
    } catch (_) {
      return -1;
    }
  }

  /// Everything after Google sign-in on a new phone / reinstall: backup + server history.
  Future<int> restoreEverything() async {
    var n = 0;
    try {
      n += await restoreBackup();
    } catch (_) {}
    final h = await restoreHistoryFromServer();
    if (h > 0) n += h;
    return n;
  }

  Future<int> restoreBackup() async {
    final res = await _request('GET', '/backup/download');
    final data = res['data'];
    if (data is! Map<String, dynamic>) return 0;
    return StorageService.instance.importBackup(data);
  }

  Future<void> sendFeedback({required String kind, required String message, String category = ''}) async {
    final (_, versionName) = await NativeBridgeService.instance.getAppVersion();
    await _request('POST', '/feedback',
        auth: _token != null,
        body: {'kind': kind, 'message': message, 'category': category, 'app_version': versionName});
  }

  Future<void> setFoundVia(String via, String creatorCode) async {
    await _prefs?.setString('found_via', via);
    await _prefs?.setString('creator_code', creatorCode);
    if (isRegistered) {
      await _request('POST', '/auth/profile', body: {'found_via': via, 'creator_code': creatorCode});
    }
  }

  /// Sends saved "where did you find us" once the account exists.
  Future<void> flushFoundVia() async {
    final via = _prefs?.getString('found_via') ?? '';
    if (via.isEmpty || !isRegistered || (_prefs?.getBool('found_via_sent') ?? false)) return;
    try {
      await _request('POST', '/auth/profile',
          body: {'found_via': via, 'creator_code': _prefs?.getString('creator_code') ?? ''});
      await _prefs?.setBool('found_via_sent', true);
    } catch (_) {}
  }

  /// "You vs everyone on BrainPal" for a date range (Weekly Wrapped). null = no server / not enough data.
  Future<Map<String, dynamic>?> compareStats(String from, String to) async {
    if (!isConfigured || !isRegistered) return null;
    try {
      final r = await _request('GET', '/stats/compare', query: {'from': from, 'to': to});
      if (r is Map<String, dynamic> && r['enough'] == true) return r;
    } catch (_) {}
    return null;
  }

  /// Razorpay UPI: starts a payment. method "qr" -> url is the QR image; "link" -> url is
  /// the payment page (UPI apps) that can also be shared with a parent.
  /// Returns {ref, method, url, rupees, days, expires_ms}.
  Future<Map<String, dynamic>> upiStart(String plan, String method, {String externalToken = ''}) async {
    final r = await _request('POST', '/pay/upi/start',
        body: {'plan': plan, 'method': method, 'external_transaction_token': externalToken});
    return Map<String, dynamic>.from(r as Map);
  }

  /// {paid, pro_until}
  Future<Map<String, dynamic>> upiStatus(String ref) async {
    final r = await _request('GET', '/pay/upi/status', query: {'ref': ref});
    return Map<String, dynamic>.from(r as Map);
  }

  /// {latest_version_code, min_version_code, play_store_url, update_message}
  Future<Map<String, dynamic>?> appConfig() async {
    if (!isConfigured) return null;
    try {
      return (await _request('GET', '/app/config', auth: false)) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Sends a Google Play purchase to the server, which checks it with Google.
  /// Returns pro_until (ms since epoch). Throws BackendException on errors.
  Future<int> verifyPurchase(String productId, String purchaseToken, {String offer = ''}) async {
    final data = await _request('POST', '/billing/verify',
        body: {'product_id': productId, 'purchase_token': purchaseToken, 'offer': offer});
    final until = (data['pro_until'] as num?)?.toInt() ?? 0;
    await _prefs?.setInt('pro_until', until);
    StorageService.instance.proUntil.value = until;
    return until;
  }

  /// "Pay once" 30-day pass: the server checks it with Google and adds the days once.
  /// Returns pro_until (ms since epoch).
  Future<int> verifyPass(String productId, String purchaseToken) async {
    final data = await _request('POST', '/billing/verify_pass',
        body: {'product_id': productId, 'purchase_token': purchaseToken});
    final until = (data['pro_until'] as num?)?.toInt() ?? 0;
    await _prefs?.setInt('pro_until', until);
    StorageService.instance.proUntil.value = until;
    return until;
  }

  /// Play Integrity: the server asks Google about this token. Returns {action: 'none'|'block', ...}.
  Future<Map<String, dynamic>?> checkIntegrity(String token, String nonce) async {
    final data = await _request('POST', '/integrity/check', body: {'token': token, 'nonce': nonce});
    return data is Map<String, dynamic> ? data : null;
  }

  /// Saves this phone's Firebase push token on the server.
  Future<void> sendPushToken(String token) async {
    if (!isRegistered) return;
    try {
      await _request('POST', '/push/token', body: {'token': token});
    } catch (_) {}
  }

  /// Pro days from Give & Get (ms since epoch, 0 = none).
  Future<int> fetchProUntil() async {
    if (!isRegistered) return 0;
    try {
      final me = await _request('GET', '/auth/me');
      final until = (me['pro_until'] as num?)?.toInt() ?? 0;
      await _prefs?.setInt('pro_until', until);
      StorageService.instance.proUntil.value = until;
      return until;
    } catch (_) {
      return 0;
    }
  }

  // ── "Ask friends which app I scroll" ─────────────────────────────────────
  Future<void> castVote(String friendId, String appKey) async {
    await _request('POST', '/vote/cast', body: {'target_br_user_id': friendId, 'app_key': appKey});
  }

  /// (total, {app_key: votes})
  Future<(int, Map<String, int>)> voteSummary() async {
    final data = await _request('GET', '/invite/get_vote_summary');
    final votes = <String, int>{};
    (data['votes'] as Map<String, dynamic>? ?? {}).forEach((k, v) => votes[k] = (v as num).toInt());
    return ((data['total'] as num?)?.toInt() ?? 0, votes);
  }

  /// Weekly battle stats: total reels per person for the 7 days ending [day].
  Future<List<DuelEntry>> fetchWeek(DateTime day) async {
    final data = await _request('GET', '/stats/api/v1/duel/friends_history',
        query: {'stats_date': StorageService.instance.formatDate(day)});
    final byUser = <String, DuelEntry>{};
    final totals = <String, int>{};
    for (final e in (data as List).cast<Map<String, dynamic>>()) {
      final d = DuelEntry.fromJson(e);
      byUser[d.brUserId] = d;
      totals[d.brUserId] = (totals[d.brUserId] ?? 0) + d.count;
    }
    final list = byUser.values
        .map((d) => DuelEntry(
              brUserId: d.brUserId,
              displayName: d.displayName,
              count: totals[d.brUserId] ?? 0,
              rotScore: d.rotScore,
              statsDate: d.statsDate,
              isMe: d.isMe,
              isUninstalled: d.isUninstalled,
              dailyLimit: d.dailyLimit,
              lastSyncMs: d.lastSyncMs,
            ))
        .toList()
      ..sort((a, b) => a.count.compareTo(b.count));
    return list;
  }

  // ── Invites ───────────────────────────────────────────────────────────────
  /// Returns (code, link)
  Future<(String, String)> createInviteLink() async {
    final data = await _request('POST', '/invite/create_link');
    return (data['invite_code'] as String, data['short_link'] as String);
  }

  /// Name of the person who owns [code].
  Future<String> getInviteDetails(String code) async {
    final data = await _request('GET', '/invite/get_invite_details',
        query: {'invited_by_br_user_id': normalizeCode(code)});
    if (data['is_self'] == true) throw BackendException('cannot_invite_self', _messageFor('cannot_invite_self'));
    return data['display_name'] as String? ?? 'Your Friend';
  }

  Future<String> acceptInvite(String code) async {
    final data = await _request('POST', '/invite/accept', query: {'invited_by_br_user_id': normalizeCode(code)});
    final friend = data['friend'] as Map<String, dynamic>?;
    return friend?['display_name'] as String? ?? 'Your Friend';
  }

  Future<void> removeFriend(String brUserId) async {
    await _request('POST', '/invite/remove_friend', query: {'friend_br_user_id': brUserId});
  }

  static String normalizeCode(String code) =>
      code.trim().toUpperCase().replaceAll(RegExp(r'^BP-'), '').replaceAll(RegExp(r'[^A-Z0-9]'), '');

  // ── Battle ────────────────────────────────────────────────────────────────
  Future<List<DuelEntry>> fetchBoard(DateTime day) async {
    final data = await _request('GET', '/stats/api/v1/duel/friends',
        query: {'stats_date': StorageService.instance.formatDate(day)});
    return (data as List).map((e) => DuelEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> sendReaction(String toUserId, String kind, int friendReels) async {
    await _request('POST', '/stats/api/v1/friend/reaction', body: {
      'to_br_user_id': toUserId,
      'kind': kind,
      'stats_date': _today(),
      'friend_reels': friendReels,
    });
  }

  /// New reactions since the last check.
  Future<List<ReceivedReaction>> fetchNewReactions() async {
    if (!isRegistered) return [];
    final since = _prefs?.getInt('last_reaction_ms') ?? 0;
    final data = await _request('GET', '/stats/api/v1/friend/reactions', query: {'since_ms': '$since'});
    final list = (data['reactions'] as List? ?? []).cast<Map<String, dynamic>>();
    if (list.isNotEmpty) {
      final last = (list.last['created_ms'] as num).toInt();
      await _prefs?.setInt('last_reaction_ms', last);
    } else if (since == 0) {
      await _prefs?.setInt('last_reaction_ms', (data['server_time_ms'] as num?)?.toInt() ?? 0);
    }
    // First check ever: don't flood with old reactions
    if (since == 0) return [];
    return list
        .map((r) => ReceivedReaction(
              r['from_display_name'] as String? ?? 'Your Friend',
              r['kind'] as String? ?? '',
              (r['friend_reels'] as num?)?.toInt(),
            ))
        .toList();
  }

  Future<bool> shareText(String text, {bool whatsapp = false}) async {
    try {
      return await _channel.invokeMethod<bool>('shareText', {'text': text, 'whatsapp': whatsapp}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
