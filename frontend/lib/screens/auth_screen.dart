import 'package:material_ui/material_ui.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/pace_branding.dart';

/// Refined first-launch Auth card matching prototype `.auth-screen` / `.auth-card` 1:1.
/// Email-only auth (zero Elvyntra ID anywhere) + Continue offline without signing up.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.store});
  final PaceStore store;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isSignup = false;
  bool _hidePw = true;
  bool _busy = false;
  String? _error;

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  double get _pwStrength {
    final p = _passwordCtrl.text;
    if (p.isEmpty) return 0;
    double s = 0;
    if (p.length >= 6) s += 0.3;
    if (p.length >= 8) s += 0.25;
    if (RegExp(r'[A-Z]').hasMatch(p)) s += 0.15;
    if (RegExp(r'\d').hasMatch(p)) s += 0.15;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(p)) s += 0.15;
    return s.clamp(0, 1);
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final pass = _passwordCtrl.text;
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Enter your password (at least 6 characters).');
      return;
    }
    if (_isSignup && _nameCtrl.text.trim().length < 2) {
      setState(() => _error = 'Enter your full name to create an account.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isSignup) {
        await widget.store.registerWithEmail(
          name: _nameCtrl.text,
          email: email,
          phone: _phoneCtrl.text,
          password: pass,
        );
      } else {
        await widget.store.signInWithEmail(email, pass);
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openForgotPassword() {
    final emailCtrl = TextEditingController(text: _emailCtrl.text.trim());
    final otpCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? statusMsg;
    String? errMsg;
    bool sent = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Reset password with OTP'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Account email'),
                ),
                if (sent) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: otpCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(labelText: '6-digit verification code'),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'New password (8+ chars)'),
                  ),
                ],
                if (statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(statusMsg!, style: TextStyle(fontSize: 12, color: context.tk.limeText)),
                ],
                if (errMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(errMsg!, style: TextStyle(color: context.tk.danger, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            if (!sent)
              ElevatedButton(
                onPressed: () async {
                  try {
                    final devOtp = await widget.store.requestOtp(
                      target: emailCtrl.text,
                      purpose: 'RESET_PW',
                    );
                    setModalState(() {
                      sent = true;
                      errMsg = null;
                      statusMsg = devOtp != null
                          ? 'OTP sent (dev code: $devOtp)'
                          : '6-digit OTP sent to your email.';
                    });
                  } catch (e) {
                    setModalState(() => errMsg = e.toString());
                  }
                },
                child: const Text('Send OTP', maxLines: 1, softWrap: false),
              )
            else
              ElevatedButton(
                onPressed: () async {
                  try {
                    await widget.store.resetPasswordWithOtp(
                      email: emailCtrl.text,
                      otp: otpCtrl.text,
                      newPassword: passCtrl.text,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Password updated. You can now sign in.')),
                      );
                    }
                  } catch (e) {
                    setModalState(() => errMsg = e.toString());
                  }
                },
                child: const Text('Reset', maxLines: 1, softWrap: false),
              ),
          ],
        ),
      ),
    ).whenComplete(() {
      emailCtrl.dispose();
      otpCtrl.dispose();
      passCtrl.dispose();
    });
  }

  Future<void> _openGoogleSignIn() async {
    // If GOOGLE_WEB_CLIENT_ID is configured, launch the phone's REAL native Google account picker first!
    if (widget.store.isGoogleNativeConfigured) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await widget.store.signInWithNativeGoogle();
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }

    final emailCtrl = TextEditingController(
      text: _emailCtrl.text.trim().isNotEmpty ? _emailCtrl.text.trim() : '',
    );
    final nameCtrl = TextEditingController();
    String? errMsg;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Row(
            children: [
              const _GoogleGIcon(size: 18),
              const SizedBox(width: 9),
              const Flexible(
                child: Text('Continue with Google', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'To open your phone\'s real Google account picker (like FinTrack), pass --dart-define=GOOGLE_WEB_CLIENT_ID=<id> with your Android SHA-1 added in Google Cloud Console.\n\nFor local dev right now, enter any Google email to test:',
                  style: TextStyle(fontSize: 12, color: context.tk.textMuted, height: 1.4),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Google email',
                    hintText: 'you@gmail.com',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Display name (optional)',
                    hintText: 'e.g. Aarav Sharma',
                  ),
                ),
                if (errMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(errMsg!, style: TextStyle(color: context.tk.danger, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      final email = emailCtrl.text.trim();
                      if (!email.contains('@') || !email.contains('.')) {
                        setModalState(() => errMsg = 'Enter a valid Google email address.');
                        return;
                      }
                      final name = nameCtrl.text.trim().isNotEmpty
                          ? nameCtrl.text.trim()
                          : email.split('@').first;
                      setModalState(() {
                        busy = true;
                        errMsg = null;
                      });
                      try {
                        await widget.store.signInWithGoogle(email: email, name: name);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setModalState(() {
                          busy = false;
                          errMsg = e.toString();
                        });
                      }
                    },
              child: Text(busy ? 'Signing in...' : 'Continue', maxLines: 1, softWrap: false),
            ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
    nameCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final strength = _pwStrength;
    final strengthColor = strength < 0.45 ? tk.danger : (strength < 0.75 ? PaceColors.systemsLight : PaceColors.lime);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                decoration: BoxDecoration(
                  color: tk.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: tk.border),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF111827).withValues(alpha: 0.08),
                      blurRadius: 40,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: PaceAppIcon(size: 48)),
                    const SizedBox(height: 10),
                    Text(
                      _isSignup ? 'Create your account' : 'Welcome to Elvyntra Pace',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.02, color: tk.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Offline-first To-Do, Syllabus & Systems tracker',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: tk.textMuted),
                    ),
                    const SizedBox(height: 18),
                    if (_isSignup) ...[
                      Text('Full name', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.textSoft)),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(hintText: 'e.g. Priya Verma'),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text('Email address', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.textSoft)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(hintText: 'you@example.com'),
                      textInputAction: TextInputAction.next,
                    ),
                    if (_isSignup) ...[
                      const SizedBox(height: 10),
                      Text('Phone (optional)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.textSoft)),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(hintText: '+91 ...'),
                        textInputAction: TextInputAction.next,
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Password', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.textSoft)),
                        if (!_isSignup)
                          InkWell(
                            onTap: _openForgotPassword,
                            child: Text(
                              'Forgot password?',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.limeText),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _passwordCtrl,
                      obscureText: _hidePw,
                      onChanged: (_) {
                        if (_isSignup) setState(() {});
                      },
                      decoration: InputDecoration(
                        hintText: 'Enter password',
                        suffixIcon: IconButton(
                          icon: Icon(_hidePw ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                          onPressed: () => setState(() => _hidePw = !_hidePw),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    if (_isSignup) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: strength,
                          minHeight: 3.5,
                          backgroundColor: tk.barTrack,
                          color: strengthColor,
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: tk.dangerBg, borderRadius: BorderRadius.circular(9)),
                        child: Text(_error!, style: TextStyle(color: tk.danger, fontSize: 12.5, fontWeight: FontWeight.w500)),
                      ),
                    ],
                    const SizedBox(height: 14),
                    ElevatedButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(
                        _busy ? 'Please wait...' : (_isSignup ? 'Create Account' : 'Sign In'),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: Divider(color: tk.border)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text('OR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: tk.textMuted)),
                        ),
                        Expanded(child: Divider(color: tk.border)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: _openGoogleSignIn,
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: tk.surface2,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: tk.borderStrong),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _GoogleGIcon(size: 17),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Continue with Google',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tk.text),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: widget.store.continueOffline,
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: tk.borderStrong),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.offline_bolt_outlined, size: 17, color: tk.textSoft),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                'Continue offline without signing up',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tk.textSoft),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!_isSignup) ...[
                      const SizedBox(height: 12),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          _emailCtrl.text = 'mrityunjay@elvyntra.com';
                          _passwordCtrl.text = 'Pace@123';
                          setState(() => _error = null);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(color: tk.limeTint, borderRadius: BorderRadius.circular(8)),
                          child: Text(
                            'Demo: mrityunjay@elvyntra.com / Pace@123 (tap to fill)',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.limeText),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Center(
                      child: InkWell(
                        onTap: () => setState(() {
                          _isSignup = !_isSignup;
                          _error = null;
                        }),
                        child: RichText(
                          text: TextSpan(
                            style: TextStyle(fontSize: 12.5, color: tk.textMuted),
                            children: [
                              TextSpan(text: _isSignup ? 'Already have an account? ' : 'New here? '),
                              TextSpan(
                                text: _isSignup ? 'Sign in' : 'Create account',
                                style: TextStyle(color: tk.limeText, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp multi-color Google "G" vector icon (zero external asset dependency).
class _GoogleGIcon extends StatelessWidget {
  const _GoogleGIcon({this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleGPainter()),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.21;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, s - stroke, s - stroke);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    paint.color = const Color(0xFFEA4335); // Red top
    canvas.drawArc(rect, -2.35, 1.55, false, paint);
    paint.color = const Color(0xFFFBBC05); // Yellow left
    canvas.drawArc(rect, 2.35, 1.60, false, paint);
    paint.color = const Color(0xFF34A853); // Green bottom
    canvas.drawArc(rect, 0.72, 1.65, false, paint);
    paint.color = const Color(0xFF4285F4); // Blue right arc + bar
    canvas.drawArc(rect, -0.05, 0.80, false, paint);

    final barPaint = Paint()..color = const Color(0xFF4285F4);
    canvas.drawRect(Rect.fromLTWH(s * 0.50, s * 0.40, s * 0.48, stroke * 0.92), barPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
