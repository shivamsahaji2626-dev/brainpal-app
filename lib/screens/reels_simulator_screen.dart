import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../widgets/floating_brain_pill.dart';
import '../widgets/brain_mascot_avatar.dart';

class ReelsSimulatorScreen extends StatefulWidget {
  const ReelsSimulatorScreen({super.key});

  @override
  State<ReelsSimulatorScreen> createState() => _ReelsSimulatorScreenState();
}

class _ReelsSimulatorScreenState extends State<ReelsSimulatorScreen> {
  final PageController _pageController = PageController();
  final storage = StorageService.instance;

  final List<Map<String, dynamic>> _reelsData = [
    {
      'title': 'Wrapped in blanket like a pug 🐶🛌',
      'creator': '@sleepy_pug',
      'likes': '124.5K',
      'comments': '3,412',
      'sound': 'Original audio - cozy pug vibe',
      'image': 'assets/images/pug_blanket.jpg',
      'bgGradient': [Color(0xFF332014), Color(0xFF140D07)],
    },
    {
      'title': 'My brain after 100 reels vs 1 reel 🧠💀',
      'creator': '@brainpal_official',
      'likes': '389.2K',
      'comments': '8,190',
      'sound': 'Brainrot meme sound',
      'image': 'assets/images/mascot_tired.jpg',
      'bgGradient': [Color(0xFF281122), Color(0xFF10070E)],
    },
    {
      'title': 'Me promising myself "only 5 minutes" at 2 AM 😭',
      'creator': '@doomscroller_anon',
      'likes': '95.1K',
      'comments': '2,015',
      'sound': 'Clock ticking sound',
      'image': 'assets/images/mascot_happy.jpg',
      'bgGradient': [Color(0xFF11222E), Color(0xFF060D12)],
    },
    {
      'title': 'POV: You look up and 3 hours just vanished ⏱️',
      'creator': '@time_thief',
      'likes': '512.8K',
      'comments': '11,402',
      'sound': 'Sad violin instrumental',
      'image': 'assets/images/pug_blanket.jpg',
      'bgGradient': [Color(0xFF2E1C11), Color(0xFF120B06)],
    },
  ];


  final Set<int> _countedPages = {0};

  @override
  void initState() {
    super.initState();
    _pageController.addListener(_onPageScroll);
  }

  @override
  void dispose() {
    _pageController.removeListener(_onPageScroll);
    _pageController.dispose();
    super.dispose();
  }

  void _onPageScroll() {
    if (!_pageController.hasClients) return;
    final page = _pageController.page;
    if (page == null) return;

    // Trigger state change immediately on slide as soon as finger slides >= 12% into next reel
    final base = page.floor();
    final fraction = page - base;
    final candidateIndex = fraction >= 0.12 ? base + 1 : base;
    if (candidateIndex > 0 && !_countedPages.contains(candidateIndex)) {
      _countedPages.add(candidateIndex);
      HapticFeedback.lightImpact();
      storage.incrementReel(platform: 'Instagram Reels');

      if (storage.isBlockerActive.value &&
          storage.todayReelsCount.value >= storage.dailyLimit.value) {
        _showBlockerDialog();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Vertical Reels Swiper
          PageView.builder(
            controller: _pageController,
            scrollDirection: Axis.vertical,
            onPageChanged: (index) {
              if (!_countedPages.contains(index)) {
                _countedPages.add(index);
                HapticFeedback.mediumImpact();
                storage.incrementReel(platform: 'Instagram Reels');

                if (storage.isBlockerActive.value &&
                    storage.todayReelsCount.value >= storage.dailyLimit.value) {
                  _showBlockerDialog();
                }
              }
            },
            itemCount: 1000, // infinite reel feel
            itemBuilder: (context, index) {
              final reel = _reelsData[index % _reelsData.length];
              return _buildReelItem(reel, index);
            },
          ),

          // Top Floating Dynamic Island Pill (BrainPal Overlay simulation)
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: ValueListenableBuilder<int>(
                  valueListenable: storage.todayReelsCount,
                  builder: (context, count, _) {
                    return ValueListenableBuilder<bool>(
                      valueListenable: storage.isOverlayActive,
                      builder: (context, isOverlay, _) {
                        if (!isOverlay) return const SizedBox.shrink();
                        return FloatingBrainPill(
                          count: count,
                          onTap: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: AppTheme.pillBrown,
                                content: Text(
                                  '🧠 BrainPal Live Counter: $count Reels swiped today!',
                                  style: GoogleFonts.inter(fontWeight: FontWeight.bold),
                                ),
                                duration: const Duration(seconds: 1),
                              ),
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),

          // Back Button
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: CircleAvatar(
                  backgroundColor: Colors.black.withValues(alpha: 0.5),
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReelItem(Map<String, dynamic> reel, int index) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: reel['bgGradient'] as List<Color>,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Reel visual asset
          Center(
            child: Image.asset(
              reel['image'] as String,
              fit: BoxFit.contain,
              height: 480,
            ),
          ),

          // Bottom Vignette Gradient
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.2),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.85),
                  ],
                ),
              ),
            ),
          ),

          // Reel Info & Caption (Bottom Left)
          Positioned(
            left: 16,
            bottom: 30,
            right: 80,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppTheme.primaryPeach,
                      ),
                      child: const Center(
                        child: Text('🧠', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      reel['creator'] as String,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  reel['title'] as String,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    color: Colors.white,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.music_note, size: 14, color: Colors.white70),
                    const SizedBox(width: 4),
                    Text(
                      reel['sound'] as String,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Right Side Action Buttons (Like, Comment, Share)
          Positioned(
            right: 16,
            bottom: 40,
            child: Column(
              children: [
                _buildActionButton(Icons.favorite, reel['likes'] as String, Colors.redAccent),
                const SizedBox(height: 18),
                _buildActionButton(Icons.chat_bubble_rounded, reel['comments'] as String, Colors.white),
                const SizedBox(height: 18),
                _buildActionButton(Icons.share_rounded, 'Share', Colors.white),
                const SizedBox(height: 18),
                _buildActionButton(Icons.more_vert, '', Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton(IconData icon, String label, Color iconColor) {
    return Column(
      children: [
        Icon(icon, color: iconColor, size: 30),
        if (label.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ],
    );
  }

  void _showBlockerDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Center(
          child: Column(
            children: [
              const BrainMascotAvatar(size: 90, isTired: true),
              const SizedBox(height: 14),
              Text(
                'Daily Limit Reached! 🛑',
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.accentRed,
                ),
              ),
            ],
          ),
        ),
        content: Text(
          "You've watched ${storage.todayReelsCount.value} reels today!\nBrainPal has blocked further reels to save your focus and peace of mind.",
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 14,
            color: AppTheme.textGrey,
            height: 1.4,
          ),
        ),
        actions: [
          Center(
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryPeach,
                foregroundColor: AppTheme.primaryPeachText,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
              ),
              onPressed: () {
                Navigator.pop(context); // close dialog
                Navigator.pop(context); // back to dashboard
              },
              child: Text(
                'Take a Break',
                style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
