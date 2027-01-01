import 'package:material_ui/material_ui.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/pace_branding.dart';

/// 3-page first-time welcome guide modeled after FinTrack's clear, example-driven onboarding.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.store,
    this.isReplay = false,
  });

  final PaceStore store;
  final bool isReplay;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  static const _totalPages = 3;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onNext() {
    if (_currentPage < _totalPages - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeInOut,
      );
    } else {
      _finish();
    }
  }

  void _finish() {
    if (widget.isReplay) {
      Navigator.pop(context);
    } else {
      widget.store.completeOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          PaceAppIcon(size: 32),
                          SizedBox(width: 9),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              PaceWordmark(height: 17),
                              PoweredByElvyntra(fontSize: 9.5, centered: false),
                            ],
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: _finish,
                        child: Text(
                          widget.isReplay ? 'Close' : 'Skip',
                          style: TextStyle(color: tk.limeText, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (i) => setState(() => _currentPage = i),
                    children: const [
                      _PageOneWhatIsPace(),
                      _PageTwoExampleSyllabus(),
                      _PageThreeExampleWorkflow(),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: List.generate(
                          _totalPages,
                          (i) => AnimatedContainer(
                            duration: const Duration(milliseconds: 260),
                            margin: const EdgeInsets.only(right: 8),
                            height: 8,
                            width: _currentPage == i ? 26 : 8,
                            decoration: BoxDecoration(
                              color: _currentPage == i
                                  ? PaceColors.lime
                                  : tk.borderStrong,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _onNext,
                        icon: Icon(
                          _currentPage == _totalPages - 1
                              ? Icons.check_rounded
                              : Icons.arrow_forward_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _currentPage == _totalPages - 1 ? "Let's Go" : 'Next',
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
}

class _PageOneWhatIsPace extends StatelessWidget {
  const _PageOneWhatIsPace();

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
          decoration: BoxDecoration(
            color: tk.limeTint,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tk.doneBorder),
          ),
          child: Column(
            children: [
              const PaceAppIcon(size: 64),
              const SizedBox(height: 12),
              Text(
                'One clean workspace for everything you learn & finish',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tk.limeText),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        RichText(
          text: TextSpan(
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: tk.text, letterSpacing: -0.5),
            children: [
              const TextSpan(text: 'What is a '),
              TextSpan(text: 'Track', style: TextStyle(color: tk.limeText)),
              const TextSpan(text: ' in Pace?'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'A Track organizes any syllabus, exam, course, or personal goal into Subjects → Units → Topics — with your own custom progress stages.',
          style: TextStyle(fontSize: 14.5, height: 1.5, color: tk.textSoft),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tk.surface2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tk.border),
          ),
          child: Row(
            children: [
              Icon(Icons.lightbulb_outline_rounded, color: tk.limeText, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Create unlimited tracks — works completely offline or auto-synced across devices.',
                  style: TextStyle(fontSize: 13, color: tk.textSoft),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: const [
            'MBBS / NEET PG',
            'MBA / B.Tech',
            'GATE / UPSC',
            'Reading List',
            'Coding Roadmap',
            'Certifications',
          ]
              .map(
                (label) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: tk.surface,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: tk.border),
                  ),
                  child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tk.textSoft)),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tk.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tk.border),
          ),
          child: const Column(
            children: [
              _FeatureItem(
                icon: Icons.upload_file_outlined,
                title: 'Upload big JSON or CSV files',
                subtitle: 'Import 1,000+ topic syllabi cleanly — or build manually.',
              ),
              SizedBox(height: 12),
              _FeatureItem(
                icon: Icons.tune_rounded,
                title: 'Custom progress stages',
                subtitle: 'Use V/R/Q, L/P/B, or create your own custom badges.',
              ),
              SizedBox(height: 12),
              _FeatureItem(
                icon: Icons.download_outlined,
                title: 'Export track by track',
                subtitle: 'Download any single track as JSON or CSV anytime.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PageTwoExampleSyllabus extends StatelessWidget {
  const _PageTwoExampleSyllabus();

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
      children: [
        _ExampleBadge(label: 'Example 1'),
        const SizedBox(height: 10),
        Text(
          'Full Exam Syllabus',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: tk.text, letterSpacing: -0.5),
        ),
        const SizedBox(height: 6),
        Text(
          'Say you\'re preparing for MBBS or Semester Exams. Just upload your JSON/CSV syllabus file inside + New track.',
          style: TextStyle(fontSize: 14.5, height: 1.5, color: tk.textSoft),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tk.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tk.doneBorder),
            ),
            child: RichText(
              text: TextSpan(
                style: TextStyle(fontSize: 13.5, color: tk.textSoft),
                children: [
                  const TextSpan(text: 'Create a track named:  '),
                  TextSpan(text: 'MBBS Final Year', style: TextStyle(fontWeight: FontWeight.w700, color: tk.limeText)),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _SectionLabel(icon: Icons.menu_book_outlined, text: 'SUBJECTS → UNITS → TOPICS'),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: tk.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tk.border),
          ),
          child: Column(
            children: [
              _ExampleTopicRow(title: 'Anatomy · Head, Neck & Face', subtitle: '16 topics · 13h 3m', doneFirst: true),
              Divider(height: 1, color: tk.border),
              _ExampleTopicRow(title: 'Physiology · Cardiovascular System', subtitle: '9 topics · 7h 11m', doneFirst: true),
              Divider(height: 1, color: tk.border),
              _ExampleTopicRow(title: 'Pharmacology · Cardiovascular System', subtitle: '7 topics · 6h 39m', doneFirst: false),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tk.limeTint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tk.doneBorder),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.hub_outlined, color: tk.limeText, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Pace automatically links "Cardiovascular System" across Anatomy, Physiology & Pharmacology in the Systems tab — checking a stage updates your To-Do and progress rings instantly.',
                  style: TextStyle(fontSize: 12.8, height: 1.45, color: tk.textSoft),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PageThreeExampleWorkflow extends StatelessWidget {
  const _PageThreeExampleWorkflow();

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    const gridItems = <(String, IconData)>[
      ('MBBS / NEET', Icons.medical_services_outlined),
      ('University Sem', Icons.school_outlined),
      ('UPSC / GATE', Icons.emoji_events_outlined),
      ('Books & Notes', Icons.menu_book_outlined),
      ('Work Projects', Icons.work_outline),
      ('Coding Skills', Icons.code_rounded),
      ('Languages', Icons.translate_rounded),
      ('Certifications', Icons.verified_outlined),
      ('And More…', Icons.more_horiz_rounded),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
      children: [
        _ExampleBadge(label: 'Example 2'),
        const SizedBox(height: 10),
        Text(
          'Daily To-Do & Reminders',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: tk.text, letterSpacing: -0.5),
        ),
        const SizedBox(height: 6),
        Text(
          'Queue any topic from your syllabus or add free tasks with custom reminders, ringtone alerts, Focus Timer, and Snooze.',
          style: TextStyle(fontSize: 14.5, height: 1.5, color: tk.textSoft),
        ),
        const SizedBox(height: 16),
        _SectionLabel(icon: Icons.alarm_outlined, text: 'SMART REMINDERS & SNOOZE'),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: tk.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tk.border),
          ),
          child: Column(
            children: [
              _TaskPreviewRow(title: 'Watch ECG Lecture', meta: '10:00 AM · 5 min before · Ring'),
              Divider(height: 1, color: tk.border),
              _TaskPreviewRow(title: 'Revise Cranial Nerves', meta: '06:30 PM · 1 hour before'),
              Divider(height: 1, color: tk.border),
              _TaskPreviewRow(title: 'Solve 20 PYQs', meta: 'Snooze: 2m · 5m · 10m · Custom'),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Divider(color: tk.border),
        const SizedBox(height: 12),
        Center(
          child: Text(
            'Create tracks for anything that matters to you',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tk.text),
          ),
        ),
        const SizedBox(height: 14),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 3,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.15,
          children: gridItems
              .map(
                (item) => Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: tk.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tk.border),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(item.$2, color: tk.limeText, size: 24),
                      const SizedBox(height: 6),
                      Text(
                        item.$1,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: tk.textSoft),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        Text(
          'Your data stays private — offline-first on your device, cloud-synced when signed in.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: tk.textMuted),
        ),
      ],
    );
  }
}

class _ExampleBadge extends StatelessWidget {
  const _ExampleBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: tk.limeTint,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: tk.doneBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: 13, color: tk.limeText),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tk.limeText)),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Row(
      children: [
        Icon(icon, size: 15, color: tk.limeText),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: tk.textMuted)),
      ],
    );
  }
}

class _FeatureItem extends StatelessWidget {
  const _FeatureItem({required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: tk.limeTint, shape: BoxShape.circle),
          child: Icon(icon, color: tk.limeText, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tk.text)),
              Text(subtitle, style: TextStyle(fontSize: 12.2, color: tk.textMuted)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ExampleTopicRow extends StatelessWidget {
  const _ExampleTopicRow({required this.title, required this.subtitle, required this.doneFirst});
  final String title;
  final String subtitle;
  final bool doneFirst;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tk.text)),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
              ],
            ),
          ),
          Row(
            children: ['L', 'R', 'Q'].asMap().entries.map((e) {
              final active = doneFirst && e.key == 0;
              return Container(
                width: 24,
                height: 24,
                margin: const EdgeInsets.only(left: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? tk.doneBg : tk.surface2,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: active ? tk.doneBorder : tk.border),
                ),
                child: Text(
                  e.value,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: active ? tk.doneText : tk.textMuted),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _TaskPreviewRow extends StatelessWidget {
  const _TaskPreviewRow({required this.title, required this.meta});
  final String title;
  final String meta;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return ListTile(
      dense: true,
      leading: Icon(Icons.notifications_active_outlined, size: 19, color: tk.limeText),
      title: Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tk.text)),
      subtitle: Text(meta, style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
    );
  }
}
