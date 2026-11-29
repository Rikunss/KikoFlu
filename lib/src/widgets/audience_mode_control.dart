import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../models/audience_mode.dart';
import '../providers/audience_provider.dart';

class AudienceModeControl extends ConsumerWidget {
  const AudienceModeControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audience = ref.watch(audienceProvider);
    final s = S.of(context);
    return Semantics(
      label: s.audienceModeLabel,
      child: OutlinedButton(
        onPressed: audience.switching
            ? null
            : () => ref
                  .read(audienceProvider.notifier)
                  .setMode(
                    audience.mode == AudienceMode.general
                        ? AudienceMode.r18
                        : AudienceMode.general,
                  ),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: Theme.of(context).colorScheme.primary),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          minimumSize: const Size(64, 44),
          shape: const StadiumBorder(),
        ),
        child: Text(
          audience.mode == AudienceMode.general
              ? s.audienceGeneral
              : s.audienceRestricted,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
