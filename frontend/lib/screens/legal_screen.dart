import 'package:material_ui/material_ui.dart';
import '../theme/pace_theme.dart';

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.isPrivacy});
  final bool isPrivacy;

  static const privacyUrl = 'https://elvyntra-pace.vercel.app/privacy';
  static const termsUrl = 'https://elvyntra-pace.vercel.app/terms';
  static const lastUpdated = 'January 1, 2027';

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final sections = isPrivacy ? _privacySections : _termsSections;
    final title = isPrivacy ? 'Privacy Policy' : 'Terms & Conditions';
    final url = isPrivacy ? privacyUrl : termsUrl;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tk.limeTint,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tk.doneBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Pace · $title',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tk.limeText)),
                const SizedBox(height: 2),
                Text('powered by elvyntra', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: tk.textMuted)),
                const SizedBox(height: 4),
                Text('Effective Date: $lastUpdated', style: TextStyle(fontSize: 12, color: tk.textSoft)),
                const SizedBox(height: 2),
                Text('Public URL: $url', style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...sections.map(
            (s) => Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tk.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: tk.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.$1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tk.text)),
                  const SizedBox(height: 6),
                  Text(s.$2, style: TextStyle(fontSize: 13, height: 1.5, color: tk.textSoft)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _privacySections = <(String, String)>[
  (
    '1. Overview',
    'Pace (powered by elvyntra) ("we", "our", "us") respects your privacy. This Privacy Policy explains how we collect, use, store, and protect your information when you use the Pace web app and mobile application.'
  ),
  (
    '2. Offline Mode vs. Signed-In Accounts',
    'You can use Pace completely offline without creating an account. In offline mode, all tracks, syllabus items, tasks, and preferences remain stored locally on your device only and are not sent to our servers.'
  ),
  (
    '3. Information We Collect (When Signed In)',
    '• Account details: Name, email address, and optional phone number.\n'
        '• Google Sign-In: When you choose "Continue with Google", we receive only your basic Google profile information (name, email address, profile picture URL, and Google account identifier) via a verified OAuth ID token. We do not access your Google Drive, Gmail, Contacts, or Calendar.\n'
        '• Learning data: Tracks, subjects, units, topics, stage progress, custom system rules, tasks, and notification preferences that you choose to create or import.\n'
        '• Support submissions: Bug reports or feedback you voluntarily send.'
  ),
  (
    '4. How We Use Your Data',
    'We use your information strictly to:\n'
        '• Authenticate your account and sync your learning data across your devices.\n'
        '• Send transactional verification emails (such as 6-digit password reset or email-change OTP codes) via Brevo.\n'
        '• Diagnose bugs, maintain security, and improve reliability.\n'
        'We do NOT sell, rent, or share your personal data with advertisers or data brokers.'
  ),
  (
    '5. Storage & Security',
    'Cloud data is stored in PostgreSQL (Neon) behind TLS encryption. Passwords and OTP codes are hashed with Argon2id. API traffic uses HTTPS, secure cookie flags, rate limiting, and strict cross-origin protections. No method of storage is 100% immune from risk, so please use a strong, unique password.'
  ),
  (
    '6. Third-Party Infrastructure',
    'We use the following service providers solely to operate Pace:\n'
        '• Vercel — web application hosting\n'
        '• Render — backend API hosting\n'
        '• Neon — managed PostgreSQL database\n'
        '• Brevo — transactional OTP email delivery\n'
        '• Google Identity Services — optional Google Sign-In authentication'
  ),
  (
    '7. Data Retention & Your Rights',
    'Your data is retained while your account remains active. You may update your profile details, clear local offline storage, or request full deletion of your account and cloud data at any time by emailing support@elvyntra.com.'
  ),
  (
    '8. Children\'s Privacy',
    'Pace is not intended for children under 13 without parental or guardian supervision. If you believe a child has submitted personal information without consent, please contact us for removal.'
  ),
  (
    '9. Contact & Updates',
    'We may update this Privacy Policy as the app evolves; the latest version is always published at https://elvyntra-pace.vercel.app/privacy. Questions or deletion requests: support@elvyntra.com.'
  ),
];

const _termsSections = <(String, String)>[
  (
    '1. Acceptance of Terms',
    'By accessing or using Pace (powered by elvyntra, web or mobile app), you agree to be bound by these Terms & Conditions. If you do not agree, please discontinue use.'
  ),
  (
    '2. Service Description',
    'Pace is an offline-first productivity and learning tracker for managing to-do tasks, syllabus tracks, custom progress stages, cross-cutting systems, focus timers, and CSV/JSON syllabus imports.'
  ),
  (
    '3. Accounts & Security',
    'You are responsible for maintaining the confidentiality of your account credentials and device App Lock PIN. You must provide accurate email details when creating an account or using Google Sign-In. Notify us immediately if you suspect unauthorized access.'
  ),
  (
    '4. User Content & Imports',
    'You retain full ownership of all syllabi, tasks, notes, and files you create or import into Pace. You agree that you have the right to import any syllabus content you upload and will not use the service for unlawful, abusive, or malicious content.'
  ),
  (
    '5. Acceptable Use',
    'You agree not to:\n'
        '• Attempt to disrupt, reverse-engineer, bypass authentication, or overload our API.\n'
        '• Use automated scraping or abusive traffic against the service.\n'
        '• Misuse OTP or support reporting endpoints.'
  ),
  (
    '6. Availability & Data Backup',
    'We strive to keep Pace reliable, but the service is provided "as is" and "as available" without warranties of uninterrupted uptime. Please verify important exam schedules, reminders, and deadlines independently.'
  ),
  (
    '7. Account Suspension or Termination',
    'We may suspend or terminate accounts that violate these Terms or threaten service security. You may stop using the service or request account deletion at any time via support@elvyntra.com.'
  ),
  (
    '8. Limitation of Liability',
    'To the fullest extent permitted by law, Pace (powered by elvyntra) and its creators shall not be liable for any indirect, incidental, or consequential damages resulting from missed reminders, data loss, or service interruptions.'
  ),
  (
    '9. Changes & Contact',
    'We may revise these Terms periodically. Continued use after updates constitutes acceptance. The latest version is published at https://elvyntra-pace.vercel.app/terms. Contact: support@elvyntra.com.'
  ),
];
