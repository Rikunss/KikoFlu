import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/auth_provider.dart';
import '../utils/local_file_url.dart';
import 'privacy_blur_cover.dart';

class ListeningArtwork extends ConsumerWidget {
  const ListeningArtwork({super.key, this.url});
  final String? url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final host = auth.host ?? '';
    final server = Uri.tryParse(
      host.startsWith('http') ? host : 'https://$host',
    );
    final cookie = auth.currentUser?.serverCookie;
    final localPath = LocalFileUrl.pathFromUrl(url);
    Widget placeholder() => ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Center(
        child: Icon(
          Icons.graphic_eq_rounded,
          size: 32,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: PrivacyBlurCover(
        child: localPath != null
            ? Image.file(
                File(localPath),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => placeholder(),
              )
            : url == null || url!.isEmpty
            ? placeholder()
            : CachedNetworkImage(
                imageUrl: url!,
                fit: BoxFit.cover,
                httpHeaders:
                    cookie != null && Uri.tryParse(url!)?.host == server?.host
                    ? {'Cookie': cookie}
                    : null,
                placeholder: (_, __) => placeholder(),
                errorWidget: (_, __, ___) => placeholder(),
              ),
      ),
    );
  }
}
