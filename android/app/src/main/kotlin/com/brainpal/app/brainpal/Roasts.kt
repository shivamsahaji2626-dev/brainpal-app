package com.brainpal.app.brainpal

/**
 * Funny "roast" lines shown every 50 reels. Written for BrainPal (original text),
 * one pool per app language. Emoji are picked at random.
 */
object Roasts {
    private val EMOJI = listOf("🧟", "🫠", "🤡", "🥴", "💀", "🐌", "🙈", "😵‍💫", "🪦", "🧠🔥")

    private val POOLS: Map<String, List<String>> = mapOf(
        "en" to listOf(
            "Your thumb has run a marathon today. Your dreams haven't moved an inch.",
            "Congratulations! You've unlocked: absolutely nothing.",
            "At this point the algorithm knows you better than your mom.",
            "Even your phone is tired of you.",
            "50 more reels and you'll forget your own name.",
            "Plot twist: the reels are watching YOU."
        ),
        "hi" to listOf(
            "भाई, अंगूठा मैराथन दौड़ चुका है, सपने अभी भी वहीं खड़े हैं।",
            "बधाई हो! आपने कुछ भी हासिल नहीं किया।",
            "अब तो एल्गोरिदम तुम्हें मम्मी से ज़्यादा जानता है।",
            "फ़ोन भी अब तुमसे थक गया है।",
            "बस करो यार, दिमाग़ का दही हो गया।",
            "रील्स देखते-देखते ज़िंदगी भी रील बन जाएगी।"
        ),
        "te" to listOf(
            "నీ బొటనవేలు మారథాన్ పరిగెత్తింది, నీ కలలు మాత్రం అక్కడే ఉన్నాయి.",
            "అభినందనలు! నువ్వు ఏమీ సాధించలేదు.",
            "ఇప్పుడు అల్గారిథమ్‌కి నీ అమ్మ కంటే నువ్వే బాగా తెలుసు.",
            "నీ ఫోన్ కూడా నీతో అలసిపోయింది.",
            "ఇంకా చాలు బ్రో, మెదడు పెరుగు అయిపోయింది."
        ),
        "ta" to listOf(
            "உன் கட்டைவிரல் மராத்தான் ஓடிவிட்டது, கனவுகள் அங்கேயே நிற்கின்றன.",
            "வாழ்த்துகள்! நீ எதையும் சாதிக்கவில்லை.",
            "இப்போ அல்காரிதத்துக்கு உன் அம்மாவை விட உன்னை நல்லா தெரியும்.",
            "உன் போனுக்கே உன்மேல் சலிப்பு வந்துவிட்டது.",
            "போதும் நண்பா, மூளை தயிராகிவிட்டது."
        ),
        "kn" to listOf(
            "ನಿನ್ನ ಹೆಬ್ಬೆರಳು ಮ್ಯಾರಥಾನ್ ಓಡಿದೆ, ಕನಸುಗಳು ಅಲ್ಲೇ ನಿಂತಿವೆ.",
            "ಅಭಿನಂದನೆಗಳು! ನೀನು ಏನನ್ನೂ ಸಾಧಿಸಿಲ್ಲ.",
            "ಈಗ ಅಲ್ಗಾರಿದಮ್‌ಗೆ ನಿನ್ನ ಅಮ್ಮನಿಗಿಂತ ನೀನು ಚೆನ್ನಾಗಿ ಗೊತ್ತು.",
            "ನಿನ್ನ ಫೋನ್‌ಗೂ ನಿನ್ನಿಂದ ಸುಸ್ತಾಗಿದೆ.",
            "ಸಾಕು ಗುರು, ಮೆದುಳು ಮೊಸರಾಯ್ತು."
        ),
        "ml" to listOf(
            "നിന്റെ തള്ളവിരൽ മാരത്തൺ ഓടി, സ്വപ്നങ്ങൾ അവിടെത്തന്നെ.",
            "അഭിനന്ദനങ്ങൾ! നീ ഒന്നും നേടിയില്ല.",
            "ഇപ്പോൾ അൽഗോരിതത്തിന് നിന്റെ അമ്മയേക്കാൾ നിന്നെ അറിയാം.",
            "നിന്റെ ഫോണിനു പോലും നിന്നെ മടുത്തു.",
            "മതി മച്ചാനേ, തലച്ചോർ തൈരായി."
        ),
        "bn" to listOf(
            "তোমার বুড়ো আঙুল ম্যারাথন দৌড়ে ফেলেছে, স্বপ্নগুলো এখনও দাঁড়িয়ে।",
            "অভিনন্দন! তুমি কিছুই অর্জন করোনি।",
            "এখন অ্যালগরিদম তোমাকে মায়ের চেয়েও ভালো চেনে।",
            "তোমার ফোনও তোমার উপর ক্লান্ত।",
            "অনেক হয়েছে ভাই, মাথা দই হয়ে গেছে।"
        ),
        "mr" to listOf(
            "तुझ्या अंगठ्याने मॅरेथॉन धावली, स्वप्नं मात्र जागीच उभी आहेत.",
            "अभिनंदन! तू काहीच मिळवलं नाहीस.",
            "आता अल्गोरिदमला तुझ्या आईपेक्षा तू जास्त माहीत आहेस.",
            "तुझा फोनसुद्धा तुला कंटाळला आहे.",
            "पुरे झालं रे, डोक्याचं दही झालं."
        ),
        "id" to listOf(
            "Jempolmu sudah lari maraton, mimpimu masih di tempat.",
            "Selamat! Kamu tidak mendapatkan apa-apa.",
            "Algoritma sekarang lebih kenal kamu daripada ibumu.",
            "Bahkan HP-mu sudah capek sama kamu.",
            "Udah dong, otakmu sudah jadi bubur."
        ),
        "tr" to listOf(
            "Başparmağın maraton koştu, hayallerin yerinde sayıyor.",
            "Tebrikler! Hiçbir şeyin kilidini açmadın.",
            "Algoritma seni artık annenden daha iyi tanıyor.",
            "Telefonun bile senden yoruldu.",
            "Yeter artık, beynin yoğurt oldu."
        ),
        "ar" to listOf(
            "إبهامك ركض ماراثونًا، وأحلامك ما زالت في مكانها.",
            "مبروك! لم تحقق أي شيء.",
            "الخوارزمية تعرفك الآن أكثر من أمك.",
            "حتى هاتفك تعب منك.",
            "يكفي يا صديقي، عقلك صار زبادي."
        ),
        "ne" to listOf(
            "तिम्रो बूढी औंलाले म्याराथन दौडिसक्यो, सपनाहरू त्यहीँ उभिएका छन्।",
            "बधाई छ! तिमीले केही पनि हासिल गरेनौ।",
            "अब त एल्गोरिदमले तिमीलाई आमाभन्दा राम्रोसँग चिन्छ।",
            "तिम्रो फोन पनि तिमीसँग थाकिसक्यो।",
            "पुग्यो साथी, दिमाग दही भइसक्यो।"
        ),
        "pt" to listOf(
            "Seu polegar já correu uma maratona, seus sonhos continuam parados.",
            "Parabéns! Você não desbloqueou absolutamente nada.",
            "O algoritmo te conhece melhor que a sua mãe.",
            "Até o seu celular cansou de você.",
            "Chega, seu cérebro já virou mingau."
        )
    )

    fun pick(language: String): Pair<String, String> {
        val pool = POOLS[language] ?: POOLS.getValue("en")
        return Pair(EMOJI.random(), pool.random())
    }
}
