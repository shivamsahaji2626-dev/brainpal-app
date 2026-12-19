import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../config.dart';
import '../theme/app_theme.dart';
import '../services/backend_service.dart';
import '../services/native_bridge_service.dart';
import '../services/auto_tr.dart';

/// "Hey, how can we help you?" — report an issue, share an idea, appreciate the team,
/// or tell us why you're uninstalling.
class FeedbackScreen extends StatefulWidget {
  /// 'issue' | 'idea' | 'review' | 'uninstall'
  final String initialKind;
  const FeedbackScreen({super.key, this.initialKind = 'issue'});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  late String _kind = widget.initialKind;
  String _category = '';
  final _text = TextEditingController();
  bool _busy = false;

  static const _issueTypes = [
    'App crashing',
    'Reels not counted',
    'Block / feature not working',
    'Permission issue',
    'Battle / friends',
    'Other',
  ];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final message = _text.text.trim();
    if (message.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('Describe it in a few words.'))));
      return;
    }
    setState(() => _busy = true);
    var sent = false;
    try {
      await BackendService.instance.sendFeedback(kind: _kind, message: message, category: _category);
      sent = true;
    } catch (_) {}
    if (!sent) {
      // No server: share by email / any app
      sent = await BackendService.instance.shareText(
          'ReelBreak feedback ($_kind${_category.isEmpty ? '' : ' · $_category'}) for $kSupportEmail:\n\n$message');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (_kind == 'uninstall') {
      await NativeBridgeService.instance.openUninstall();
      if (mounted) Navigator.pop(context);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(sent ? L('Thanks! We read every message 💛') : L('Could not send. Try again.'))),
    );
    if (sent) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final uninstall = _kind == 'uninstall';
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        title: Text(uninstall ? L('Before you go') : L('Help & feedback'),
            style: GoogleFonts.outfit(fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(uninstall ? L('Can you please share why you\'re uninstalling?') : L('Hey,\nHow can we help you?'),
              style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 16),
          if (!uninstall)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _kindChip('issue', L('🐞 Report an issue')),
                _kindChip('idea', L('💡 Share an idea')),
                _kindChip('review', L('💛 Appreciate the team')),
              ],
            ),
          if (_kind == 'issue') ...[
            const SizedBox(height: 16),
            Text(L('What issue are you facing?'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _issueTypes
                  .map((t) => ChoiceChip(
                        label: Text(L(t)),
                        selected: _category == t,
                        onSelected: (_) => setState(() => _category = t),
                      ))
                  .toList(),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            maxLength: 2000,
            maxLines: 6,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: uninstall ? L('I am uninstalling the app because…') : L('Describe it…'),
              hintStyle: const TextStyle(color: AppTheme.textSubtle),
              filled: true,
              fillColor: AppTheme.surface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: _busy ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryPeach,
              foregroundColor: AppTheme.primaryPeachText,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            ),
            child: Text(uninstall ? L('Submit & Uninstall') : (_kind == 'idea' ? L('Submit idea') : L('Submit')),
                style: GoogleFonts.inter(fontWeight: FontWeight.w800)),
          ),
          if (uninstall)
            TextButton(
              onPressed: () async {
                await NativeBridgeService.instance.openUninstall();
              },
              child: Text(L('Uninstall')),
            ),
          if (!uninstall) ...[
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => NativeBridgeService.instance.openPlayStore(),
              icon: const Icon(Icons.star_rounded),
              label: Text(L('Leave us a review')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kindChip(String kind, String label) => ChoiceChip(
        label: Text(label),
        selected: _kind == kind,
        onSelected: (_) => setState(() {
          _kind = kind;
          _category = '';
        }),
      );
}
