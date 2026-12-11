import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../../../shared/widgets/glow_badge.dart';
import '../data/onboarding_storage.dart';

/// One step of the "how EcoWell works" guide.
class _OnboardingPage {
  const _OnboardingPage({
    required this.image,
    required this.glow,
    required this.title,
    required this.description,
    required this.steps,
  });

  /// Round 3D badge in assets/onboarding/.
  final String image;

  /// Colour of the badge's glow and pulsing rings.
  final Color glow;
  final String title;
  final String description;

  /// Short lines shown as a numbered list.
  final List<String> steps;
}

const _pages = [
  _OnboardingPage(
    image: 'assets/onboarding/badge_welcome.png',
    glow: Color(0xFF38B289),
    title: 'Welcome to EcoWell',
    description:
        'Feel calmer by spending time in nature. EcoWell helps you:',
    steps: [
      'Find calm green spaces near you',
      'See how much your stress goes down',
      'Get gentle help anytime from EcoWell AI',
    ],
  ),
  _OnboardingPage(
    image: 'assets/onboarding/badge_visit.png',
    glow: Color(0xFF52B788),
    title: 'How a visit works',
    description: 'Every visit has three simple parts:',
    steps: [
      'Pick a green space on the Map',
      'Answer 4 quick questions when you arrive',
      'Answer them again when you leave',
    ],
  ),
  _OnboardingPage(
    image: 'assets/onboarding/badge_progress.png',
    glow: Color(0xFFFF7A29),
    title: 'See what changed',
    description:
        'EcoWell compares your answers and gives you a Stress Reduction '
        'Score.',
    steps: [
      'See your score after every visit',
      'Build a streak by visiting often',
      'Track your progress over time',
    ],
  ),
];

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  bool get _isLast => _page == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Marks onboarding as seen, then goes to the given route.
  Future<void> _finish(String route) async {
    await OnboardingStorage.markSeen();
    if (!mounted) return;
    context.go(route);
  }

  void _next() {
    _controller.nextPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Capped by height too, so the text fits on short phones.
    final badgeSize = math.min(size.width * 0.46, size.height * 0.21);

    return Scaffold(
      backgroundColor: context.eco.surface,
      body: OrganicBackgroundCircles(
        child: SafeArea(
          child: Column(
            children: [
              // Skip button (hidden on the last page but keeps its space)
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Visibility(
                    visible: !_isLast,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: TextButton(
                      onPressed: () => _finish('/login'),
                      child: Text(
                        'Skip',
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 15),
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF2E8B57),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Brand title
              Text(
                'EcoWell',
                style: TextStyle(
                  fontSize: Responsive.fontSize(context, 34),
                  fontWeight: FontWeight.w700,
                  fontFamily: 'serif',
                  color: context.eco.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),

              const Spacer(),

              // 3D badge with a pulsing glow (changes with the page)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: GlowBadge(
                  key: ValueKey(_page),
                  image: _pages[_page].image,
                  color: _pages[_page].glow,
                  size: badgeSize,
                ),
              ),

              const Spacer(),

              // Bottom wave card
              ClipPath(
                clipper: _OnboardingWaveClipper(),
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF65BA97), Color(0xFF1E503F)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    Responsive.size(context, 28),
                    Responsive.size(context, 48),
                    Responsive.size(context, 28),
                    Responsive.size(context, 20),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: Responsive.size(context, 186),
                        child: PageView.builder(
                          controller: _controller,
                          itemCount: _pages.length,
                          onPageChanged: (i) => setState(() => _page = i),
                          itemBuilder: (context, i) =>
                              _GuideStep(page: _pages[i], index: i),
                        ),
                      ),
                      SizedBox(height: Responsive.size(context, 12)),

                      // Pill indicator + Next arrow
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: List.generate(_pages.length, (i) {
                              final active = i == _page;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                margin: const EdgeInsets.only(right: 6),
                                width: active
                                    ? Responsive.size(context, 40)
                                    : Responsive.size(context, 20),
                                height: Responsive.size(context, 6),
                                decoration: BoxDecoration(
                                  color: active
                                      ? Colors.black
                                      : Colors.white.withValues(alpha: 0.8),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              );
                            }),
                          ),

                          // Next arrow (hidden on the last page, keeps space)
                          Visibility(
                            visible: !_isLast,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: GestureDetector(
                              onTap: _next,
                              child: Container(
                                width: Responsive.size(context, 48),
                                height: Responsive.size(context, 48),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white,
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.16),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  Icons.arrow_forward_rounded,
                                  color: const Color(0xFF164837),
                                  size: Responsive.size(context, 24),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      // Last page: Get started / I already have an account
                      AnimatedSize(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeInOut,
                        alignment: Alignment.topCenter,
                        child: _isLast
                            ? Column(
                                children: [
                                  SizedBox(
                                      height: Responsive.size(context, 16)),
                                  Container(
                                    width: double.infinity,
                                    height: Responsive.size(context, 54),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(
                                          Responsive.radius(context, 14)),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.16),
                                          blurRadius: 10,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        onTap: () => _finish('/register'),
                                        borderRadius: BorderRadius.circular(
                                            Responsive.radius(context, 14)),
                                        child: Center(
                                          child: Text(
                                            'Get started',
                                            style: TextStyle(
                                              fontSize: Responsive.fontSize(
                                                  context, 18),
                                              fontWeight: FontWeight.w700,
                                              color: const Color(0xFF164837),
                                              letterSpacing: 0.2,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                      height: Responsive.size(context, 4)),
                                  Center(
                                    child: TextButton(
                                      onPressed: () => _finish('/login'),
                                      child: Text(
                                        'I already have an account',
                                        style: TextStyle(
                                          fontSize:
                                              Responsive.fontSize(context, 14),
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    'EcoWell is a wellness tool and not a substitute '
                                    'for professional care.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize:
                                          Responsive.fontSize(context, 11),
                                      color:
                                          Colors.white.withValues(alpha: 0.85),
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The text of one page: step label, title, description and the
/// numbered lines.
class _GuideStep extends StatelessWidget {
  const _GuideStep({required this.page, required this.index});

  final _OnboardingPage page;
  final int index;

  @override
  Widget build(BuildContext context) {
    final bodySize = Responsive.fontSize(context, 13);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'STEP ${index + 1} OF ${_pages.length}',
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 11),
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: Colors.white.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            page.title,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 23),
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: 1.22,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            page.description,
            style: TextStyle(
              fontSize: bodySize,
              color: Colors.white.withValues(alpha: 0.9),
              height: 1.35,
            ),
          ),
          for (var n = 0; n < page.steps.length; n++)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: Responsive.size(context, 20),
                    height: Responsive.size(context, 20),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                    child: Text(
                      '${n + 1}',
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 11),
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      page.steps[n],
                      style: TextStyle(
                        fontSize: bodySize,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Asymmetric curved wave clipper for the bottom card (from the old design)
class _OnboardingWaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final Path path = Path();
    path.moveTo(0, 36);
    path.cubicTo(
      size.width * 0.25, 0,
      size.width * 0.65, 44,
      size.width, 24,
    );
    path.lineTo(size.width, size.height);
    path.lineTo(0, size.height);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}