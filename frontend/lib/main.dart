import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'models/models.dart';
import 'screens/app_shell.dart';
import 'screens/auth_screen.dart';
import 'screens/onboarding_screen.dart';
import 'state/pace_store.dart';
import 'theme/pace_theme.dart';
import 'widgets/pace_branding.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ElvyntraPaceApp(store: PaceStore()..init()));
}

class ElvyntraPaceApp extends StatelessWidget {
  const ElvyntraPaceApp({super.key, required this.store});
  final PaceStore store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => MaterialApp(
        title: 'Pace',
        debugShowCheckedModeBanner: false,
        themeMode: store.themeMode,
        theme: PaceTheme.light(),
        darkTheme: PaceTheme.dark(),
        home: store.isLocked
            ? _LockScreen(store: store)
            : (!store.onboardingDone && store.authMode == AppAuthMode.unset
                ? OnboardingScreen(store: store)
                : (store.authMode == AppAuthMode.unset
                    ? AuthScreen(store: store)
                    : AppShell(store: store))),
      ),
    );
  }
}

/// App Lock overlay supporting physical PC keyboard entry (0-9, Backspace, Escape)
/// and optional circular 3x4 keypad (hidden by default on wide/desktop screens).
class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.store});
  final PaceStore store;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final FocusNode _focusNode = FocusNode();
  String _pin = '';
  String? _error;
  bool? _showKeypadOverride;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _press(String d) {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length == 4) {
      if (!widget.store.unlockWithPin(_pin)) {
        setState(() {
          _error = 'Incorrect PIN. Try again.';
          _pin = '';
        });
      }
    }
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _pin = '');
      return KeyEventResult.handled;
    }
    final char = event.character;
    if (char != null && char.length == 1 && RegExp(r'^[0-9]$').hasMatch(char)) {
      _press(char);
      return KeyEventResult.handled;
    }
    final digit = switch (key) {
      LogicalKeyboardKey.digit0 || LogicalKeyboardKey.numpad0 => '0',
      LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => '1',
      LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => '2',
      LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => '3',
      LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => '4',
      LogicalKeyboardKey.digit5 || LogicalKeyboardKey.numpad5 => '5',
      LogicalKeyboardKey.digit6 || LogicalKeyboardKey.numpad6 => '6',
      LogicalKeyboardKey.digit7 || LogicalKeyboardKey.numpad7 => '7',
      LogicalKeyboardKey.digit8 || LogicalKeyboardKey.numpad8 => '8',
      LogicalKeyboardKey.digit9 || LogicalKeyboardKey.numpad9 => '9',
      _ => null,
    };
    if (digit != null) {
      _press(digit);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final isWide = MediaQuery.of(context).size.width >= 768;
    final showKeypad = _showKeypadOverride ?? !isWide;

    return Scaffold(
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _focusNode.requestFocus(),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PaceAppIcon(size: 56),
                  const SizedBox(height: 12),
                  Text('Pace is locked', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    _error ??
                        (isWide
                            ? 'Type your 4-digit PIN using your keyboard'
                            : 'Enter your 4-digit PIN'),
                    style: TextStyle(fontSize: 12.5, color: _error != null ? tk.danger : tk.textMuted),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(4, (i) {
                      final filled = i < _pin.length;
                      return Container(
                        width: 14,
                        height: 14,
                        margin: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled ? PaceColors.lime : Colors.transparent,
                          border: Border.all(
                            color: filled ? PaceColors.lime : tk.borderStrong,
                            width: 2,
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 20),
                  if (isWide)
                    TextButton.icon(
                      onPressed: () => setState(() => _showKeypadOverride = !showKeypad),
                      icon: Icon(showKeypad ? Icons.keyboard_hide_outlined : Icons.dialpad_outlined, size: 17),
                      label: Text(showKeypad ? 'Hide keypad' : 'Show keypad'),
                    ),
                  if (showKeypad) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: 212,
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9'])
                            _KeyBtn(label: d, onTap: () => _press(d)),
                          const SizedBox(width: 64, height: 64),
                          _KeyBtn(label: '0', onTap: () => _press('0')),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _backspace,
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: tk.surface,
                                border: Border.all(color: tk.border),
                              ),
                              child: Icon(Icons.backspace_outlined, size: 20, color: tk.textSoft),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  const PoweredByElvyntra(fontSize: 11),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyBtn extends StatelessWidget {
  const _KeyBtn({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        width: 64,
        height: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tk.surface,
          border: Border.all(color: tk.border),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: tk.text),
        ),
      ),
    );
  }
}
