import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../providers/audience_provider.dart';
import '../services/audience_policy.dart';
import 'audience_mode_control.dart';

/// Installed above the application navigator, including dialogs and new routes.
/// Standalone reusable widgets outside the listening app retain their own policy.
class AudienceScope extends InheritedWidget {
  const AudienceScope({super.key, required this.state, required super.child});
  final AudienceState state;

  static AudienceState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AudienceScope>()?.state;

  @override
  bool updateShouldNotify(AudienceScope oldWidget) => oldWidget.state != state;
}

class ContentAccessGate extends StatelessWidget {
  const ContentAccessGate({
    super.key,
    required this.age,
    required this.builder,
  });
  final String? age;
  final WidgetBuilder builder;

  static bool permits(BuildContext context, String? age) {
    final audience = AudienceScope.maybeOf(context);
    return audience == null ||
        (audience.ready &&
            !audience.switching &&
            AudiencePolicy.allows(age, audience.mode));
  }

  @override
  Widget build(BuildContext context) =>
      permits(context, age) ? builder(context) : const SizedBox.shrink();
}

class ContentUnavailableScreen extends StatelessWidget {
  const ContentUnavailableScreen({super.key, this.onRetry});
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: const [AudienceModeControl(), SizedBox(width: 16)]),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              S.of(context).audienceUnavailable,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              children: [
                TextButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back),
                  label: Text(S.of(context).back),
                ),
                if (onRetry != null)
                  OutlinedButton(
                    onPressed: onRetry,
                    child: Text(S.of(context).retry),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
