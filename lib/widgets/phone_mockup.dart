import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'floating_brain_pill.dart';

class PhoneMockupWidget extends StatefulWidget {
  final int count;
  final VoidCallback? onPillTap;
  final ValueChanged<int>? onCountChanged;

  const PhoneMockupWidget({
    super.key,
    this.count = 1,
    this.onPillTap,
    this.onCountChanged,
  });

  @override
  State<PhoneMockupWidget> createState() => _PhoneMockupWidgetState();
}

class _PhoneMockupWidgetState extends State<PhoneMockupWidget>
    with SingleTickerProviderStateMixin {
  late PageController _pageController;
  Timer? _autoScrollTimer;
  int _currentReelIndex = 0;
  late int _displayCount;

  final List<_MockReelData> _reels = [
    _MockReelData(
      creator: '@fitness_beast',
      title: 'POV: 5 AM routine 🔥 #gym #grind',
      sound: 'Original Sound - Phonk Beat',
      gradientColors: [Color(0xFF833AB4), Color(0xFFFD1D1D), Color(0xFFFCB045)],
      icon: Icons.fitness_center_rounded,
      likes: '245K',
      comments: '1,420',
    ),
    _MockReelData(
      creator: '@cooking_secrets',
      title: 'Crispy Korean Fried Chicken in 10 mins 🍗✨',
      sound: 'Trending Foodie Audio',
      gradientColors: [Color(0xFF2C3E50), Color(0xFFFD746C), Color(0xFFFF9068)],
      icon: Icons.restaurant_menu_rounded,
      likes: '890K',
      comments: '4,512',
    ),
    _MockReelData(
      creator: '@travel_escape',
      title: 'Switzerland never feels real... 🏔️🌲',
      sound: 'Ludovico Einaudi - Experience',
      gradientColors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
      icon: Icons.landscape_rounded,
      likes: '1.2M',
      comments: '6,890',
    ),
    _MockReelData(
      creator: '@comedy_central',
      title: 'When your alarm goes off at 6 AM 😴💀',
      sound: 'Funny Laughter Sound',
      gradientColors: [Color(0xFF4A00E0), Color(0xFF8E2DE2)],
      icon: Icons.sentiment_very_satisfied_rounded,
      likes: '430K',
      comments: '3,100',
    ),
    _MockReelData(
      creator: '@tech_future',
      title: 'New AI humanoid robot unveiled in Tokyo! 🤖',
      sound: 'Cyberpunk Synthwave',
      gradientColors: [Color(0xFF000428), Color(0xFF004E92)],
      icon: Icons.smart_toy_rounded,
      likes: '670K',
      comments: '2,900',
    ),
  ];

  final Set<int> _countedPages = {0};

  @override
  void initState() {
    super.initState();
    _displayCount = widget.count;
    _pageController = PageController(initialPage: 0);
    _pageController.addListener(_onScroll);

    // Auto-scroll simulated reels every 2.8 seconds
    _startAutoScroll();
  }

  void _onScroll() {
    if (!_pageController.hasClients) return;
    final page = _pageController.page;
    if (page == null) return;

    final base = page.floor();
    final fraction = page - base;
    final candidateIndex = fraction >= 0.12 ? base + 1 : base;
    if (candidateIndex > 0 && !_countedPages.contains(candidateIndex)) {
      _countedPages.add(candidateIndex);
      setState(() {
        _currentReelIndex = candidateIndex;
        _displayCount = widget.count + candidateIndex;
      });
      widget.onCountChanged?.call(_displayCount);
    }
  }

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!mounted) return;
      final nextIndex = _currentReelIndex + 1;
      _pageController.animateToPage(
        nextIndex,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _pageController.removeListener(_onScroll);
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 250,
      height: 380,
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E22),
        borderRadius: BorderRadius.circular(44),
        border: Border.all(
          color: const Color(0xFF38383E),
          width: 5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 30,
            offset: const Offset(0, 15),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(39),
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            // ── Auto-Scrolling Simulated Reels Video Feed ──
            PageView.builder(
              controller: _pageController,
              scrollDirection: Axis.vertical,
              onPageChanged: (index) {
                if (!_countedPages.contains(index)) {
                  _countedPages.add(index);
                  setState(() {
                    _currentReelIndex = index;
                    _displayCount = widget.count + index;
                  });
                  widget.onCountChanged?.call(_displayCount);
                }
              },
              itemBuilder: (context, index) {
                final reel = _reels[index % _reels.length];
                return _buildReelItem(reel);
              },
            ),

            // Top Status Bar / Dynamic Island Notch
            Positioned(
              top: 10,
              child: Container(
                width: 60,
                height: 18,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),

            // Floating Dynamic Brain Pill (with count live incrementing!)
            Positioned(
              top: 40,
              child: FloatingBrainPill(
                count: _displayCount,
                scale: 0.95,
                onTap: () {
                  setState(() => _displayCount++);
                  widget.onPillTap?.call();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReelItem(_MockReelData reel) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: reel.gradientColors,
        ),
      ),
      child: Stack(
        children: [
          // Subtle animated background pulse or texture
          Center(
            child: Icon(
              reel.icon,
              size: 88,
              color: Colors.white.withValues(alpha: 0.2),
            ),
          ),

          // Bottom vignette for text readability
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.3),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.75),
                  ],
                ),
              ),
            ),
          ),

          // Right Sidebar Actions (Like, Comment, Share, Audio Disc)
          Positioned(
            right: 12,
            bottom: 30,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _reelActionIcon(Icons.favorite, reel.likes),
                const SizedBox(height: 12),
                _reelActionIcon(Icons.chat_bubble_rounded, reel.comments),
                const SizedBox(height: 12),
                _reelActionIcon(Icons.send_rounded, 'Share'),
                const SizedBox(height: 14),
                // Audio rotating vinyl
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.8),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 2),
                  ),
                  child: const Center(
                    child: Icon(Icons.music_note, size: 14, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),

          // Bottom Left Reel Metadata
          Positioned(
            left: 14,
            right: 60,
            bottom: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                      ),
                      child: const Center(
                        child: Icon(Icons.person, size: 16, color: Colors.black87),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      reel.creator,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  reel.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.9),
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.music_note, size: 11, color: Colors.white70),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        reel.sound,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reelActionIcon(IconData icon, String label) {
    return Column(
      children: [
        Icon(icon, size: 22, color: Colors.white),
        const SizedBox(height: 2),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _MockReelData {
  final String creator;
  final String title;
  final String sound;
  final List<Color> gradientColors;
  final IconData icon;
  final String likes;
  final String comments;

  _MockReelData({
    required this.creator,
    required this.title,
    required this.sound,
    required this.gradientColors,
    required this.icon,
    required this.likes,
    required this.comments,
  });
}
