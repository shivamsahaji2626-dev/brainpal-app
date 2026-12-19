import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n_extra.dart';
import 'l10n_ui.dart';
import 'native_bridge_service.dart';

class LocalizationService {
  static final LocalizationService instance = LocalizationService._internal();
  LocalizationService._internal();

  final ValueNotifier<String> currentLocale = ValueNotifier<String>('en');

  /// All 13 app languages: code -> name shown in the language picker.
  static const Map<String, String> supportedLanguages = {
    'en': 'English',
    'hi': 'हिंदी',
    'te': 'తెలుగు',
    'ta': 'தமிழ்',
    'kn': 'ಕನ್ನಡ',
    'ml': 'മലയാളം',
    'bn': 'বাংলা',
    'mr': 'मराठी',
    'ne': 'नेपाली',
    'id': 'Bahasa Indonesia',
    'tr': 'Türkçe',
    'ar': 'العربية',
    'pt': 'Português',
  };

  bool get isRtl => currentLocale.value == 'ar';

  void toggleLanguage() {
    setLanguage(currentLocale.value == 'en' ? 'hi' : 'en');
  }

  /// Changes the language and saves it (the native side uses it for roasts & nudges).
  void setLanguage(String code) {
    if (!supportedLanguages.containsKey(code)) return;
    currentLocale.value = code;
    SharedPreferences.getInstance().then((p) async {
      await p.setString('app_language', code);
      // Home-screen widgets show text too: redraw them in the new language.
      NativeBridgeService.instance.refreshWidget();
    });
  }

  /// Loads the saved language at startup.
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final code = p.getString('app_language');
    if (code != null && supportedLanguages.containsKey(code)) currentLocale.value = code;
  }

  String tr(String key) {
    final lang = currentLocale.value;
    // Texts of the main screens (all 13 languages in one place)
    final ui = kUiStrings[key];
    if (ui != null) return ui[lang] ?? ui['en'] ?? key;
    final entry = _strings[key];
    if (entry == null) return key;
    if (lang == 'en' || lang == 'hi') return entry[lang] ?? entry['en'] ?? key;
    return kExtraTranslations[lang]?[key] ?? entry['en'] ?? key;
  }

  /// tr() with values filled in: trf('at_reels', {'n': 50}) -> "At 50 reels".
  String trf(String key, Map<String, Object> values) {
    var text = tr(key);
    values.forEach((k, v) => text = text.replaceAll('{$k}', '$v'));
    return text;
  }

  static final Map<String, Map<String, String>> _strings = {
    // Welcome Screen
    'app_name': {'en': 'REELBREAK', 'hi': 'रीलब्रेक'},
    'lang_button': {'en': 'English', 'hi': 'हिंदी'},
    'see_reels_count': {'en': 'See your reels count in real-time', 'hi': 'अपनी रील्स की गिनती रियल-टाइम में देखें'},
    'get_started': {'en': 'Get Started', 'hi': 'शुरू करें'},

    // Step 1: Platforms
    'step_1_of_6': {'en': '1 of 6', 'hi': '१ में से ६'},
    'q_where_scroll': {'en': 'Where do you lose\nyourself the most?', 'hi': 'आप सबसे ज़्यादा कहाँ\nखो जाते हैं?'},
    'pick_all_apply': {'en': 'Pick all that apply', 'hi': 'जो लागू हो उन सभी को चुनें'},
    'opt_insta': {'en': 'Instagram Reels', 'hi': 'Instagram Reels'},
    'opt_snapchat': {'en': 'Snapchat Spotlight', 'hi': 'Snapchat Spotlight'},
    'opt_facebook': {'en': 'Facebook Reels', 'hi': 'Facebook Reels'},
    'opt_desi': {'en': 'Moj / Josh / ShareChat', 'hi': 'Moj / Josh / ShareChat'},
    'btn_continue': {'en': 'Continue', 'hi': 'आगे बढ़ें'},

    // Step 2: Hours
    'step_2_of_6': {'en': '2 of 6', 'hi': '२ में से ६'},
    'q_hours_scroll': {'en': 'How much time do you\nspend scrolling daily?', 'hi': 'आप हर रोज़ कितना समय\nस्क्रॉल करने में बिताते हैं?'},
    'opt_hours_1': {'en': 'Under 1 hour (Mild)', 'hi': '१ घंटे से कम (सामान्य)'},
    'opt_hours_2': {'en': '1 - 2 hours (Moderate)', 'hi': '१ - २ घंटे (मध्यम)'},
    'opt_hours_3': {'en': '2 - 4 hours (Heavy)', 'hi': '२ - ४ घंटे (काफ़ी ज़्यादा)'},
    'opt_hours_4': {'en': '4+ hours (Extreme Doomscrolling)', 'hi': '४+ घंटे (अत्यधिक स्क्रॉलिंग)'},

    // Step 3: Timing
    'step_3_of_6': {'en': '3 of 6', 'hi': '३ में से ६'},
    'q_when_scroll': {'en': 'When do you scroll\nthe most?', 'hi': 'आप सबसे ज़्यादा कब\nस्क्रॉल करते हैं?'},
    'opt_morning_bed': {'en': 'Morning, right in bed', 'hi': 'सुबह उठते ही बिस्तर पर'},
    'opt_during_work': {'en': 'During study or work breaks', 'hi': 'पढ़ाई या काम के ब्रेक में'},
    'opt_after_dinner': {'en': 'After dinner / relaxing', 'hi': 'रात को आराम करते समय'},
    'opt_late_night': {'en': 'Late at night, unable to sleep', 'hi': 'देर रात नींद न आने पर'},

    // Step 4: Feeling / Impact
    'step_4_of_6': {'en': '4 of 6', 'hi': '४ में से ६'},
    'q_how_feel': {'en': 'How does doomscrolling\nmake you feel?', 'hi': 'रील्स देखने के बाद\nकैसा महसूस होता है?'},
    'opt_feel_guilty': {'en': 'Guilty & wasted valuable time', 'hi': 'पछतावा और समय की बर्बादी'},
    'opt_feel_brainrot': {'en': 'Mental fog & brain rot', 'hi': 'दिमागी थकान और ध्यान की कमी'},
    'opt_feel_tired': {'en': 'Exhausted & ruined sleep', 'hi': 'थकावट और नींद की समस्या'},
    'opt_feel_addicted': {'en': 'Trapped in an endless loop', 'hi': 'एक कभी न ख़त्म होने वाले लूप में'},

    // Step 5: Goals
    'step_5_of_6': {'en': '5 of 6', 'hi': '५ में से ६'},
    'q_time_back': {'en': 'What would you rather\nwin this time back for?', 'hi': 'बचा हुआ समय किस चीज़\nमें लगाना चाहते हैं?'},
    'opt_studies': {'en': 'Studies & Career Growth', 'hi': 'पढ़ाई और करियर'},
    'opt_work': {'en': 'Deep Focus & Productivity', 'hi': 'काम में फोकस'},
    'opt_sleep': {'en': 'Deep Restorative Sleep', 'hi': 'गहरी सुकून भरी नींद'},
    'opt_fitness': {'en': 'Gym, Sports & Fitness', 'hi': 'जिम, खेल और सेहत'},
    'opt_family': {'en': 'Quality Family Time', 'hi': 'परिवार के साथ समय'},
    'opt_peace': {'en': 'Mental Peace & Hobbies', 'hi': 'मानसिक शांति और हॉबीज़'},

    // Step 6: Target Limit
    'step_6_of_6': {'en': '6 of 6', 'hi': '६ में से ६'},
    'q_daily_limit': {'en': 'Set your daily reel limit\nto protect your brain', 'hi': 'दिमाग को बचाने के लिए\nदैनिक रील लिमिट चुनें'},
    'opt_limit_25': {'en': '25 Reels / day (Recommended Detox)', 'hi': '२५ रील्स / दिन (सुझावित डिटॉक्स)'},
    'opt_limit_50': {'en': '50 Reels / day (Balanced)', 'hi': '५० रील्स / दिन (संतुलित)'},
    'opt_limit_15': {'en': '15 Reels / day (Hardcore Monk Mode)', 'hi': '१५ रील्स / दिन (मोंक मोड)'},

    // Report / Result Screen
    'report_title': {'en': 'Your Dopamine Analysis', 'hi': 'आपकी डोपामाइन रिपोर्ट'},
    'rot_index': {'en': 'Brain Rot Index', 'hi': 'ब्रेन रॉट इंडेक्स'},
    'days_lost_year': {'en': 'Days Lost Per Year', 'hi': 'साल में बर्बाद दिन'},
    'win_back': {'en': 'Win back', 'hi': 'वापस पाएं'},
    'study_time': {'en': 'study time', 'hi': 'पढ़ाई का समय'},
    'work_time': {'en': 'work focus', 'hi': 'काम का समय'},
    'sleep_time': {'en': 'healthy sleep', 'hi': 'अच्छी नींद'},
    'fitness_time': {'en': 'fitness time', 'hi': 'फिटनेस का समय'},
    'family_time': {'en': 'family time', 'hi': 'परिवार का समय'},
    'peace_time': {'en': 'peace of mind', 'hi': 'मानसिक सुकून'},
    'starting_today': {'en': 'Starting today.', 'hi': 'आज ही से शुरुआत करें।'},
    'see_offer': {'en': 'Unlock ReelBreak Pro', 'hi': 'रीलब्रेक प्रो अनलॉक करें'},

    // Paywall / Offer Screen
    'offer_badge': {'en': 'EXCLUSIVE LAUNCH OFFER - 80% OFF', 'hi': 'खास लॉन्च ऑफर - ८०% छूट'},
    'offer_heading': {'en': 'Break Free From Scrolling Addiction', 'hi': 'रील्स की लत से हमेशा के लिए आज़ाद हों'},
    'offer_sub': {'en': 'Take your focus back with ReelBreak Pro.', 'hi': 'ReelBreak Pro के साथ अपना फ़ोकस वापस पाएँ।'},
    'expires_in': {'en': 'Offer expires in', 'hi': 'ऑफर समाप्त होने में शेष'},
    'plan_yearly': {'en': 'Yearly VIP Access', 'hi': 'वार्षिक वीआईपी प्लान'},
    'plan_yearly_price': {'en': '₹499 / year (Just ₹41/mo)', 'hi': '₹४९९ / वर्ष (सिर्फ ₹४१/महीना)'},
    'plan_monthly': {'en': 'Monthly Pass', 'hi': 'मासिक प्लान'},
    'plan_monthly_price': {'en': '₹199 / month', 'hi': '₹१९९ / महीना'},
    'perk_blocker': {'en': 'Hard Reel Blocker (Auto-close Instagram when limit hit)', 'hi': 'हार्ड रील ब्लॉकर (लिमिट खत्म होने पर रील अपने आप बंद)'},
    'perk_overlay': {'en': 'Real-time Live Floating Brain Counter over Instagram & Shorts', 'hi': 'Instagram और Shorts पर रियल-टाइम फ्लोटिंग पिल'},
    'perk_battles': {'en': 'Unlimited Scroll Battles with friends', 'hi': 'दोस्तों के साथ असीमित स्क्रॉल बैटल'},
    'perk_shield': {'en': 'Dopamine Shield & Detailed Analytics', 'hi': 'डोपामाइन शील्ड और विस्तृत आंकड़े'},
    'btn_claim_offer': {'en': 'Claim 80% Off & Continue', 'hi': '८०% छूट पाएं और आगे बढ़ें'},
    'btn_continue_free': {'en': 'Continue with Free Version', 'hi': 'मुफ़्त वर्ज़न के साथ जारी रखें'},

    // Permissions Screen
    'perm_title': {'en': 'Setup Reel Detection', 'hi': 'रील डिटेक्शन सेटअप करें'},
    'perm_desc': {'en': 'ReelBreak runs 100% locally on your phone. To detect reel scrolls and float the counter over Instagram, enable these 2 settings:', 'hi': 'रीलब्रेक आपके फोन पर 100% सुरक्षित चलता है। रील स्वाइप पकड़ने और फ्लोटिंग काउंटर के लिए ये सेटिंग्स चालू करें:'},
    'perm_step1_title': {'en': '1. Accessibility Service', 'hi': '१. एक्सेसिबिलिटी सर्विस'},
    'perm_step1_sub': {'en': 'Enables live detection when you swipe reels in Instagram.', 'hi': 'Instagram में रील स्वाइप होते ही गिनने के लिए।'},
    'perm_step1_guide': {'en': 'Tap "Enable" ➔ Find "ReelBreak" in Downloaded/Installed Apps ➔ Turn Switch ON', 'hi': '"चालू करें" दबाएं ➔ Installed Apps में "ReelBreak" चुनें ➔ स्विच ON करें'},
    'perm_step2_title': {'en': '2. Display Over Other Apps', 'hi': '२. फ्लोटिंग पिल (Overlay)'},
    'perm_step2_sub': {'en': 'Shows the cute live brain counter directly over Instagram.', 'hi': 'Instagram के ऊपर तैरता हुआ लाइव रील काउंटर दिखाता है।'},
    'perm_step3_title': {'en': '3. Unrestricted Battery', 'hi': '३. बैकग्राउंड बैटरी ऑप्टिमाइज़ेशन'},
    'perm_step3_sub': {'en': 'Prevents phone from killing counter after 10 minutes.', 'hi': 'ताकि फोन बैकग्राउंड में काउंटर को बंद न कर दे।'},
    'btn_enable': {'en': 'Enable', 'hi': 'चालू करें'},
    'status_enabled': {'en': 'Active ✔', 'hi': 'चालू है ✔'},
    'btn_finish_setup': {'en': 'Start Tracking Reels', 'hi': 'रील्स ट्रैक करना शुरू करें'},

    // Dashboard
    'today_reels': {'en': 'Reels Watched Today', 'hi': 'आज देखी गई रील्स'},
    'brain_status': {'en': 'Brain Health', 'hi': 'दिमागी सेहत'},
    'floating_counter': {'en': 'Floating Screen Counter', 'hi': 'फ्लोटिंग स्क्रीन काउंटर'},
    'active': {'en': 'Active', 'hi': 'सक्रिय'},
    'inactive': {'en': 'Inactive', 'hi': 'बंद'},
    'daily_limit': {'en': 'Daily Limit', 'hi': 'दैनिक सीमा'},
    'reels': {'en': 'Reels', 'hi': 'रील्स'},
    'simulator_banner_title': {'en': 'Test Live Reel Swiper', 'hi': 'लाइव रील स्वाइपर टेस्ट करें'},
    'simulator_banner_sub': {'en': 'Swipe reels inside app to see live floating counter tick!', 'hi': 'ऐप में रील स्वाइप करके लाइव काउंटर को बढ़ता देखें!'},
    'streak': {'en': 'Day Streak', 'hi': 'दिनों की स्ट्रीक'},

    // Bottom Navigation
    'nav_home': {'en': 'Dashboard', 'hi': 'होम'},
    'nav_battles': {'en': 'Battles', 'hi': 'मुकाबला'},
    'nav_analytics': {'en': 'Analytics', 'hi': 'आंकड़े'},
    'nav_settings': {'en': 'Settings', 'hi': 'सेटिंग्स'},
  };
}
