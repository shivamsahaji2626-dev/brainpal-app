import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/backend_service.dart';
import '../services/storage_service.dart';
import 'welcome_screen.dart';
import '../services/auto_tr.dart';

/// Account: name, Google login, cloud backup/restore, logout, delete my data.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final backend = BackendService.instance;
  final storage = StorageService.instance;
  bool _busy = false;

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } on BackendException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack(L('Something went wrong. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() => _run(() async {
        final restored = await backend.signInWithGoogle();
        if (restored) {
          final n = await backend.restoreEverything();
          _snack(n > 0 ? L('Welcome back! Your progress was restored.') : L('Signed in. No backup found yet.'));
        } else {
          await backend.uploadBackup();
          _snack(L('You have successfully logged in. Progress is now saved.'));
        }
        setState(() {});
      });

  Future<void> _editName() async {
    final c = TextEditingController(text: backend.myName.value);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: Text(L('Your name'), style: TextStyle(color: Colors.white)),
        content: TextField(controller: c, maxLength: 30, style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(L('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: Text(L('Save'))),
        ],
      ),
    );
    if (name == null || name.length < 2) return;
    await _run(() async {
      if (backend.isRegistered) await backend.updateName(name);
      await storage.saveUserProfile(name: name, email: storage.userEmail.value);
      setState(() {});
    });
  }

  Future<void> _logout() async {
    final ok = await _confirm(
      L('Are you sure you want to logout?'),
      backend.googleEmail.value.isEmpty
          ? L('You are not signed in with Google. Logging out means your battle account can\'t be recovered.')
          : L('You can log in again with the same Google account.'),
      L('Logout'),
    );
    if (!ok) return;
    await _run(() async {
      try {
        await backend.uploadBackup();
      } catch (_) {}
      await backend.logout();
      _snack(L('Logged out.'));
      setState(() {});
    });
  }

  Future<void> _delete() async {
    final ok = await _confirm(
      L('Delete all data?'),
      L('This will permanently delete all your data from the server and clear it from this phone. This can\'t be undone.'),
      L('Delete'),
    );
    if (!ok) return;
    await _run(() async {
      try {
        await backend.deleteAccount();
      } catch (_) {}
      await storage.wipeAll();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const WelcomeScreen()),
        (route) => false,
      );
    });
  }

  Future<bool> _confirm(String title, String body, String cta) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(body, style: const TextStyle(color: AppTheme.textGrey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(cta)),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final configured = backend.isConfigured;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        title: Text(L('Account'), style: GoogleFonts.outfit(fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_busy) const LinearProgressIndicator(color: AppTheme.primaryPeach),
            _tile(Icons.person_rounded, L('Name'), backend.myName.value.isEmpty ? storage.userName.value : backend.myName.value,
                onTap: _editName),
            _tile(Icons.tag_rounded, L('Your ReelBreak code'), backend.myUserId.value ?? L('Not created yet')),
            const SizedBox(height: 12),
            if (!configured)
              _note('Server is not set up yet, so login and backup are off. See backend/DEPLOY.md.')
            else ...[
              ValueListenableBuilder<String>(
                valueListenable: backend.googleEmail,
                builder: (context, email, _) => email.isNotEmpty
                    ? _tile(Icons.verified_user_rounded, L('Signed in with Google'), email)
                    : backend.googleConfigured
                        ? _button(L('Continue with Google'), Icons.login_rounded, _google)
                        : _note('Google login: add your Web client ID in lib/config.dart (see backend/DEPLOY.md).'),
              ),
              const SizedBox(height: 8),
              if (backend.isRegistered) ...[
                _button(L('Back up now'), Icons.cloud_upload_rounded, () => _run(() async {
                      final n = await backend.uploadBackup();
                      _snack(Lf('Backed up {0} items ☁️', [n]));
                    })),
                _button(L('Restore from backup'), Icons.cloud_download_rounded, () => _run(() async {
                      final n = await backend.restoreEverything();
                      _snack(n > 0 ? Lf('Restored {0} items.', [n]) : L('No backup found.'));
                    })),
                _button(L('Logout'), Icons.logout_rounded, _logout),
              ],
            ],
            const SizedBox(height: 24),
            TextButton.icon(
              onPressed: _delete,
              icon: const Icon(Icons.delete_forever_rounded, color: AppTheme.accentRed),
              label: Text(L('Delete all my data'),
                  style: GoogleFonts.inter(color: AppTheme.accentRed, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(IconData icon, String title, String value, {VoidCallback? onTap}) => Card(
        color: AppTheme.surface,
        child: ListTile(
          leading: Icon(icon, color: AppTheme.primaryPeach),
          title: Text(title, style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 13)),
          subtitle: Text(value, style: GoogleFonts.inter(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
          trailing: onTap != null ? const Icon(Icons.edit_rounded, color: AppTheme.textGrey) : null,
          onTap: onTap,
        ),
      );

  Widget _button(String label, IconData icon, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.primaryPeach,
            side: const BorderSide(color: AppTheme.surfaceBorder),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      );

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(text, style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 13)),
      );
}
