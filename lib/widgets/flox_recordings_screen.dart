import 'package:flutter/material.dart';
import '../flox_typography.dart';
import '../services/flox_nav_shell.dart';
import '../tv_focus.dart';

/// Clean Recordings view reachable from the IPTV navigation rail.
/// Shows an empty state when no recordings exist so the action never fails silently.
class FloxRecordingsScreen extends StatelessWidget {
  const FloxRecordingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.viewPaddingOf(context).top + 16;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0D14),
      body: FocusScope(
        autofocus: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(32, topPad, 32, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  FloxCompactBackButton(
                    autofocus: true,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Recordings',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.screenTitleSize,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Scheduled and saved IPTV recordings',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: FloxTypography.subtitleSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 440),
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111726),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: const Color(0xFF00E5FF).withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                            ),
                          ),
                          child: const Icon(
                            Icons.fiber_manual_record_outlined,
                            color: Color(0xFF00E5FF),
                            size: 28,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'No Recordings Yet',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.sectionHeaderSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Recorded live TV programs and scheduled DVR captures will appear here once saved.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: FloxTypography.bodyTitleSize,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FloxTvFocusable(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.of(context).maybePop(),
                          builder: (_, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: focused
                                  ? const Color(0xFF00E5FF)
                                  : const Color(0xFF1A2336),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: focused
                                    ? const Color(0xFF00E5FF)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              'Back',
                              style: TextStyle(
                                color: focused ? Colors.black : Colors.white,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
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
    );
  }
}
