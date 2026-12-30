import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../theme/pace_theme.dart';

/// Full-screen ringing Alarm Modal triggered by task reminders or Focus Timer completion.
Future<void> showRingingAlarmModal(
  BuildContext context, {
  required String title,
  required String subtitle,
  required String ringToneLabel,
  VoidCallback? onSnooze,
  VoidCallback? onMarkDone,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: PaceColors.carbon,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: PaceColors.lime.withValues(alpha: 0.16),
                  border: Border.all(color: PaceColors.lime, width: 2),
                ),
                child: const Icon(Icons.alarm_on_rounded, size: 42, color: PaceColors.lime),
              ),
              const SizedBox(height: 24),
              Text(
                'REMINDER · $ringToneLabel',
                style: const TextStyle(
                  color: PaceColors.limeSoft,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: PaceColors.slate300, fontSize: 15),
              ),
              const SizedBox(height: 40),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onMarkDone != null) ...[
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PaceColors.lime,
                          foregroundColor: PaceColors.carbon,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          onMarkDone();
                        },
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Mark Done', maxLines: 1, softWrap: false),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (onSnooze != null) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: PaceColors.slate600),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          onSnooze();
                        },
                        icon: const Icon(Icons.snooze_rounded),
                        label: const Text('Snooze 5 min', maxLines: 1, softWrap: false),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text(
                        'Stop Ringing',
                        style: TextStyle(color: PaceColors.slate300, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Compact 25-min Focus Timer card with slashed-zero tabular figures (UI Polish #7).
class FocusTimerCard extends StatefulWidget {
  const FocusTimerCard({super.key, required this.accent, required this.onComplete});
  final Color accent;
  final VoidCallback onComplete;

  @override
  State<FocusTimerCard> createState() => _FocusTimerCardState();
}

class _FocusTimerCardState extends State<FocusTimerCard> {
  static const _defaultMinutes = 25;
  int _selectedMinutes = _defaultMinutes;
  int _remainingSeconds = _defaultMinutes * 60;
  Timer? _timer;

  bool get _running => _timer != null;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    if (_running) {
      _timer?.cancel();
      setState(() => _timer = null);
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_remainingSeconds <= 1) {
        t.cancel();
        setState(() {
          _timer = null;
          _remainingSeconds = _selectedMinutes * 60;
        });
        widget.onComplete();
      } else {
        setState(() => _remainingSeconds -= 1);
      }
    });
    setState(() {});
  }

  void _reset() {
    _timer?.cancel();
    setState(() {
      _timer = null;
      _remainingSeconds = _selectedMinutes * 60;
    });
  }

  void _pickMinutes(int mins) {
    _timer?.cancel();
    setState(() {
      _timer = null;
      _selectedMinutes = mins;
      _remainingSeconds = mins * 60;
    });
  }

  Future<void> _openCustomMinutesDialog() async {
    final ctrl = TextEditingController(text: '$_selectedMinutes');
    String? errMsg;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Custom Focus Time'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Duration in minutes (1–240)',
                  suffixText: 'min',
                  errorText: errMsg,
                ),
                onSubmitted: (_) {
                  final val = int.tryParse(ctrl.text.trim());
                  if (val == null || val < 1 || val > 240) {
                    setModalState(() => errMsg = 'Enter a whole number between 1 and 240.');
                    return;
                  }
                  _pickMinutes(val);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final val = int.tryParse(ctrl.text.trim());
                if (val == null || val < 1 || val > 240) {
                  setModalState(() => errMsg = 'Enter a whole number between 1 and 240.');
                  return;
                }
                _pickMinutes(val);
                Navigator.pop(ctx);
              },
              child: const Text('Set Time', maxLines: 1, softWrap: false),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mm = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_remainingSeconds % 60).toString().padLeft(2, '0');
    final progress = 1 - (_remainingSeconds / (_selectedMinutes * 60));

    final tk = context.tk;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: tk.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _running ? PaceColors.lime : tk.border, width: _running ? 1.5 : 1),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            height: 46,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: progress.clamp(0, 1),
                  strokeWidth: 4,
                  color: PaceColors.lime,
                  backgroundColor: tk.barTrack,
                ),
                Icon(
                  _running ? Icons.pause_rounded : Icons.timer_outlined,
                  size: 19,
                  color: tk.limeText,
                ),
              ],
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$mm:$ss',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: tk.text,
                    fontFeatures: const [FontFeature.tabularFigures(), FontFeature.slashedZero()],
                  ),
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 2,
                  children: [
                    ...[15, 25, 45].map((m) {
                      final active = _selectedMinutes == m;
                      return InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _pickMinutes(m),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          child: Text(
                            '${m}m',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                              color: active ? tk.limeText : tk.textMuted,
                            ),
                          ),
                        ),
                      );
                    }),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: _openCustomMinutesDialog,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        child: Text(
                          ![15, 25, 45].contains(_selectedMinutes)
                              ? '${_selectedMinutes}m ✎'
                              : 'Custom',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: ![15, 25, 45].contains(_selectedMinutes)
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: ![15, 25, 45].contains(_selectedMinutes)
                                ? tk.limeText
                                : tk.textSoft,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_running || _remainingSeconds != _selectedMinutes * 60)
            IconButton(
              tooltip: 'Reset timer',
              onPressed: _reset,
              icon: Icon(Icons.refresh_rounded, size: 19, color: tk.textSoft),
            ),
          ElevatedButton(
            onPressed: _toggle,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            ),
            child: Text(_running ? 'Pause' : 'Focus', maxLines: 1, softWrap: false),
          ),
        ],
      ),
    );
  }
}
