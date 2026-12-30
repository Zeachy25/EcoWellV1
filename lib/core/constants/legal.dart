/// Bump this when the Terms / Privacy Policy change. It is saved with each
/// user's consent, and anyone whose saved version differs is asked to read
/// the policy and confirm their choices again (once).
const kConsentVersion = '2026-12b'; // photo locations on posts

/// TODO(before release): fill in the real date.
const kPolicyLastUpdated = '[1/12/26]';

const kPolicyTitle = 'EcoWell Terms of Use and Privacy Policy';

class LegalSection {
  const LegalSection(this.title, this.body, {this.bullets = const []});
  final String title;

  /// Paragraphs before the bullets (may be empty).
  final String body;
  final List<String> bullets;
}

/// Optional Consent A: posts, photos, comments, likes and My Day.
const kConsentATitle = 'Optional Consent A: Community Feed and MyDay';
const kConsentAText =
    'I allow my posts, photos, comments, and the locations added to my '
    'posts to be seen by other EcoWell users.';

/// Optional Consent B: the AI Wellness Assistant (stored as
/// profiles.ai_consent_at).
const kConsentBTitle = 'Optional Consent B: AI Wellness Assistant';
const kConsentBText =
    'I allow my chat messages, stress scores, visit history, and the weather '
    'conditions at my location to be sent to Google Gemini, through a '
    'Supabase Edge Function, to generate replies and summaries. No data are '
    'sent to Google Gemini unless this box is ticked.';

const kRequiredConsentText =
    'I have read and understood this Terms of Use and Privacy Policy. I '
    'voluntarily agree to the collection and processing of my personal data '
    'as described, including my location during visits and the location '
    'of photos I post.';

const kOptionalConsentsIntro =
    'The following are optional and are unticked by default. You may use '
    'EcoWell without them, and you may change your choice at any time in '
    'Profile and Settings.';

/// Sections before "Optional Consents".
const legalSectionsBeforeConsents = <LegalSection>[
  LegalSection(
    'About EcoWell',
    'EcoWell is a mobile application developed by BS Information Technology '
        'students of Davao Oriental State University (DOrSU), Mati City, as a '
        'capstone research project. It guides residents to nearby verified '
        'green spaces and records changes in self-reported stress before and '
        'after visits. EcoWell is a wellness and research tool. It is not a '
        'medical device and does not provide diagnosis, treatment, or '
        'emergency assistance.',
  ),
  LegalSection(
    'Eligibility and Voluntary Participation',
    'EcoWell is intended for residents of Mati City aged 18 to 60 years. '
        'Participation is voluntary. Visiting green spaces is requested but '
        'not required, and you may stop using the application at any time '
        'without penalty.',
  ),
  LegalSection(
    'Information We Collect',
    '',
    bullets: [
      'Account information: full name, email address, birthdate, and your '
          'consent choices.',
      'Location data: GPS location, collected only during visits, and your '
          'visit records.',
      'Photo location: when you post a photo, the location where it was '
          'taken. For a photo from your gallery, it is read from the '
          'location saved in the photo, if your phone and the photo picker '
          'allow it. For a photo taken in EcoWell’s camera, it is your '
          'phone’s location at that moment. Inside a green space the post '
          'shows that green space; elsewhere it shows the address and saves '
          'it as a place other users can also tag. You can see, change, or '
          'remove it before posting.',
      'Stress assessment data: PSS-4 scores answered before and after '
          'visits.',
      'Wellness data: dashboard records, stress trends, and visit history.',
      'Optional content: chat messages, posts, photos, and comments, only if '
          'you enable the related optional features.',
    ],
  ),
  LegalSection(
    'How We Use Your Information',
    'We use your information to operate the application, guide you to green '
        'spaces, compute your Stress Reduction Score, show your wellness '
        'dashboard, show where your posted photos were taken, and conduct '
        'the capstone research. Research reports use '
        'participant codes or group results only and do not identify you.',
  ),
  LegalSection(
    'Third-Party Service Providers',
    'EcoWell relies on the following services. They process your data under '
        'their own terms, and the researchers cannot control how long they '
        'retain or how they delete it.',
    bullets: [
      'Supabase: stores your account and app records, and runs the server '
          'functions. Its servers may be located outside the Philippines.',
      'Google Maps: shows maps and routes.',
      'Your phone’s map service (Google on Android, Apple on iOS): receives '
          'the location of a photo you post to return its address.',
      'Open-Meteo: receives your location coordinates to return weather '
          'information.',
      'Google Gemini: used only if you agree to Optional Consent B (see '
          'Optional Consents).',
    ],
  ),
];

/// Sections after "Optional Consents", before the required consent.
const legalSectionsAfterConsents = <LegalSection>[
  LegalSection(
    'Data Protection',
    'Your data are protected by encryption in transit (HTTPS) and at rest. '
        'Location data stored inside photo files is removed before the '
        'photos are uploaded. '
        'Access controls ensure that each user can view only his or her own '
        'records. The Gemini access key is stored on the server and is not '
        'included in the application. In the event of a personal data '
        'breach, the researchers will contain the incident, notify their '
        'adviser and the University’s privacy office, and notify the '
        'National Privacy Commission and affected users where required by '
        'law.',
  ),
  LegalSection(
    'Retention and Deletion',
    'Your data are retained for one (1) year after the panel approves the '
        'final manuscript. After this period, identifiable data are deleted '
        'and paper records are shredded. Combined results that do not '
        'identify you may be retained. You may export your own records as a '
        'PDF; once exported, the file is outside the researchers’ '
        'control.',
  ),
  LegalSection(
    'Your Rights',
    'Under the Data Privacy Act of 2012 (Republic Act No. 10173), you have '
        'the right to be informed, to access and correct your data, to '
        'object, to request deletion, and to withdraw your consent at any '
        'time. Withdrawing consent will not affect you in any way.',
  ),
  LegalSection(
    'Wellness Disclaimer and Support',
    'EcoWell does not replace professional care. If you feel distressed or '
        'unsafe, please contact emergency services at 911 or the National '
        'Center for Mental Health Crisis Hotline at 1553.',
  ),
  LegalSection(
    'Changes to this Policy',
    'We will notify you within the application if this policy changes in a '
        'way that affects how your data are used.',
  ),
];

/// The whole policy without the consent boxes (the read-only /legal page).
const legalSections = <LegalSection>[
  ...legalSectionsBeforeConsents,
  LegalSection(
    'Optional Consents',
    kOptionalConsentsIntro,
    bullets: [
      '$kConsentATitle. $kConsentAText',
      '$kConsentBTitle. $kConsentBText',
    ],
  ),
  ...legalSectionsAfterConsents,
];
