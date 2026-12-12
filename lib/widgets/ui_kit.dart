import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/storage_service.dart';
import '../services/backend_service.dart';
import '../services/localization_service.dart';
import '../theme/app_theme.dart';

/// Shared building blocks for the clean dark + peach look.

/// Text in the user's language (see services/l10n_ui.dart).
String t(String key) => LocalizationService.instance.tr(key);

/// Text in the user's language with values: tf('at_reels', {'n': 50}).
String tf(String key, Map<String, Object> values) => LocalizationService.instance.trf(key, values);

/// Big page title ("Blocks", "PROGRESS").
class PageTitle extends StatelessWidget {
  final String text;
  final bool loud;
  const PageTitle(this.text, {super.key, this.loud = false});

  @override
  Widget build(BuildContext context) => Text(
        loud ? text.toUpperCase() : text,
        style: loud
            ? GoogleFonts.fredoka(fontSize: 28, fontWeight: FontWeight.w700, color: AppTheme.primaryPeach, letterSpacing: 0.5)
            : GoogleFonts.outfit(fontSize: 34, fontWeight: FontWeight.w800, color: AppTheme.textWhite, letterSpacing: -0.5),
      );
}

/// Rounded dark card.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.onTap});

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(22)),
      child: child,
    );
    if (onTap == null) return box;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: box);
  }
}

/// Wide peach gradient button (main action of a screen).
class PeachButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  const PeachButton({super.key, required this.label, this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 62,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(31),
          gradient: const LinearGradient(
            colors: [Color(0xFFFFE3C2), Color(0xFFFFB774)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, color: AppTheme.primaryPeachText, size: 22),
              const SizedBox(width: 8),
            ],
            Text(label,
                style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: const Color(0xFF5A2E0A))),
          ],
        ),
      ),
    );
  }
}

/// Outlined full-width button ("+ Add schedule").
class OutlineWideButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  const OutlineWideButton({super.key, required this.label, this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(29),
          border: Border.all(color: const Color(0xFF8A8172), width: 2),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, color: AppTheme.textWhite, size: 20),
              const SizedBox(width: 8),
            ],
            Text(label, style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
          ],
        ),
      ),
    );
  }
}

/// Pill-shaped on/off switch like the reference design (dark track, outlined).
class PillSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const PillSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 60,
        height: 36,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: value ? AppTheme.primaryPeach : const Color(0xFF2A2721),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: value ? AppTheme.primaryPeach : const Color(0xFF8A8172), width: 2),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value ? const Color(0xFF5A2E0A) : const Color(0xFF0E0D0A),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round avatar: Google profile photo when signed in, otherwise the user's initial.
class ProfileAvatar extends StatelessWidget {
  final double size;
  final VoidCallback? onTap;
  const ProfileAvatar({super.key, this.size = 52, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ValueListenableBuilder<String>(
        valueListenable: BackendService.instance.googlePhoto,
        builder: (context, photo, _) => ValueListenableBuilder<String>(
          valueListenable: StorageService.instance.userName,
          builder: (context, name, _) {
            final initial = name.trim().isEmpty ? '' : name.trim().characters.first.toUpperCase();
            final fallback = Center(
              child: initial.isEmpty
                  ? Icon(Icons.person_rounded, color: AppTheme.cream, size: size * 0.55)
                  : Text(initial,
                      style: GoogleFonts.outfit(
                          fontSize: size * 0.42, fontWeight: FontWeight.w800, color: AppTheme.cream)),
            );
            return Container(
              width: size,
              height: size,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFF7A4A1E), Color(0xFF3A2210)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: const Color(0xFF4A3A28), width: 1.5),
              ),
              child: photo.isEmpty
                  ? fallback
                  : Image.network(
                      photo,
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                      // No internet / bad link: keep showing the initial.
                      errorBuilder: (_, __, ___) => fallback,
                      loadingBuilder: (_, child, progress) => progress == null ? child : fallback,
                    ),
            );
          },
        ),
      ),
    );
  }
}

/// Chevron date switcher: ‹ Today ›
class DateSwitcher extends StatelessWidget {
  final String label;
  final VoidCallback onBack;
  final VoidCallback? onForward;
  const DateSwitcher({super.key, required this.label, required this.onBack, this.onForward});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: onBack,
          icon: const Icon(Icons.chevron_left_rounded, color: Color(0xFF8A8172), size: 30),
        ),
        SizedBox(
          width: 150,
          child: Text(label,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
        ),
        IconButton(
          onPressed: onForward,
          icon: Icon(Icons.chevron_right_rounded,
              color: onForward == null ? const Color(0xFF3A362C) : const Color(0xFF8A8172), size: 30),
        ),
      ],
    );
  }
}

/// Bottom sheet with a title and a list of choices. Returns the picked value.
Future<T?> showChoiceSheet<T>(BuildContext context, String title, List<(String, T)> options) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: AppTheme.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(title,
                  style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
            ),
            const SizedBox(height: 8),
            ...options.map((o) => ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  title: Text(o.$1, style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textWhite)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textGrey),
                  onTap: () => Navigator.pop(context, o.$2),
                )),
          ],
        ),
      ),
    ),
  );
}
