import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;
import 'package:html/dom.dart';
import '../models/audience_mode.dart';
import 'source_connector.dart';
import 'source_models.dart';

typedef SourceFetch =
    Future<String> Function(Uri uri, Map<String, String> headers);

class WebsiteConnector implements SourceConnector {
  WebsiteConnector._(this.id, this.name, this.base, SourceFetch? fetch) {
    _fetch = fetch ?? _http;
  }
  factory WebsiteConnector.japaneseAsmr({SourceFetch? fetch}) =>
      WebsiteConnector._(
        'japaneseasmr',
        'JapaneseASMR',
        Uri.parse('https://japaneseasmr.com/'),
        fetch,
      );
  factory WebsiteConnector.asmr18({SourceFetch? fetch}) => WebsiteConnector._(
    'asmr18',
    'ASMR18',
    Uri.parse('https://asmr18.fans/'),
    fetch,
  );
  @override
  final String id;
  @override
  final String name;
  final Uri base;
  late final SourceFetch _fetch;
  Uri? _generalCategory;
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 25),
      responseType: ResponseType.plain,
    ),
  );
  Map<String, String> _headers(Uri uri) => {
    'Referer': base.toString(),
    'User-Agent': 'KikoFlu/3.8 (+Flutter; source client)',
    'Accept': 'text/html',
  };
  Future<String> _http(Uri uri, Map<String, String> headers) async {
    final result = await _dio.get<String>(
      uri.toString(),
      options: Options(headers: headers),
    );
    if (result.realUri.host != uri.host) {
      throw const SourceException('Source redirected to a different website');
    }
    return result.data ?? '';
  }

  bool _owns(Uri uri) =>
      uri.scheme == 'https' && uri.host == base.host && uri.userInfo.isEmpty;
  @override
  Future<SourcePage> browse(SourceQuery query, {String? cursor}) async {
    Uri uri;
    var categoryScoped = false;
    if (cursor != null) {
      uri = Uri.parse(cursor);
      if (!_owns(uri)) throw const SourceException('Invalid source page');
      categoryScoped =
          _generalCategory != null &&
          uri.path.startsWith(_generalCategory!.path) &&
          !uri.queryParameters.containsKey('s');
    } else {
      uri = base;
      if (query.mode == AudienceMode.general) {
        if (_generalCategory == null) {
          final home = await _fetch(base, _headers(base));
          _generalCategory = WebsiteParser.generalCategory(home, base);
        }
        if (_generalCategory == null) {
          throw const SourceException(
            'This source does not expose a verified all-ages category',
          );
        }
        uri = _generalCategory!;
        categoryScoped = true;
      }
      if (query.text.trim().isNotEmpty) {
        uri = uri.replace(
          queryParameters: {...uri.queryParameters, 's': query.text.trim()},
        );
        // Search implementations may ignore the category. Require item ratings.
        categoryScoped = false;
      }
    }
    final text = await _fetch(uri, _headers(uri));
    final page = WebsiteParser.catalog(
      text,
      uri,
      id,
      generalScoped: categoryScoped,
    );
    if (page.works.isEmpty && !WebsiteParser.isEmptyCatalog(text)) {
      throw const SourceException(
        'The source page is unavailable or its format changed',
      );
    }
    return page;
  }

  @override
  Future<SourceDetails> details(SourceWork work) async {
    final uri = Uri.parse(work.pageUrl);
    if (work.identity.source != id || !_owns(uri)) {
      throw const SourceException('Invalid source work');
    }
    final text = await _fetch(uri, _headers(uri));
    final detail = WebsiteParser.detail(text, work);
    var tracks = WebsiteParser.tracks(text, detail);
    // Follow a regular embedded player URL, without executing remote scripts.
    final files = WebsiteParser.files(text, detail);
    if (tracks.isEmpty) {
      final document = html.parse(text);
      final embeds = document.querySelectorAll(
        '.entry-content iframe[src], .post-content iframe[src], #player iframe[src], iframe[data-player]',
      );
      for (final element in embeds.take(2)) {
        final embedded = uri.resolve(element.attributes['src'] ?? '');
        if (embedded.scheme != 'https' || embedded.userInfo.isNotEmpty) {
          continue;
        }
        final player = await _fetch(embedded, {'Referer': work.pageUrl});
        tracks = WebsiteParser.tracks(player, detail, mediaBase: embedded);
        if (tracks.isNotEmpty) break;
      }
    }
    if (tracks.isEmpty && files.isEmpty) {
      throw const SourceException(
        'No supported audio URL was advertised by this page',
      );
    }
    return SourceDetails(detail, tracks, files: files);
  }
}

class WebsiteParser {
  static List<SourceFile> files(String text, SourceWork work) {
    final base = Uri.parse(work.pageUrl);
    final files = <String, SourceFile>{};
    for (final link
        in html
            .parse(text)
            .querySelectorAll(
              '.entry-content a[href], .post-content a[href], .wp-block-file a[href], audio track[src], video track[src]',
            )) {
      final uri = _webUrl(
        base,
        link.attributes['href'] ?? link.attributes['src'],
      );
      if (uri == null ||
          !RegExp(
            r'\.(pdf|txt|srt|lrc|vtt|ass|ssa|jpg|jpeg|png|webp|zip|rar|7z)$',
            caseSensitive: false,
          ).hasMatch(uri.path)) {
        continue;
      }
      final label = link.text.trim();
      files[uri.toString()] = SourceFile(
        title: label.isNotEmpty ? label : uri.pathSegments.last,
        url: uri.toString(),
      );
    }
    return files.values.toList();
  }

  static Uri? _webUrl(Uri base, String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final uri = base.resolve(value.trim().replaceAll(r'\/', '/'));
    return uri.scheme == 'https' && uri.userInfo.isEmpty ? uri : null;
  }

  static const _creditFields = <String, (String, String)>{
    '声優': ('voice_actors', '/cv/'),
    'サークル': ('circle', '/circle/'),
    'シナリオ': ('scenario', '/scenario/'),
    'イラスト': ('illustrator', '/illustrator/'),
    'シリーズ': ('series', '/series/'),
    '音楽': ('music', '/music/'),
    'ジャンル': ('genre', '/genre/'),
  };

  static const _hiddenFields = [
    'eng rjcode',
    'rjcode',
    'gallery',
    'multiple_parts',
    'omake',
    'omakename',
    'customname2display',
    'customname2',
    'customname1',
    'unfiltered_cv',
    'autocv',
    'dynamic',
    'post',
    're code',
    'release date',
    'circle id',
    'eng circle',
    'jp circle',
    'eng series',
    'jp series',
    'dlsite en tags',
    'dlsite jp tags',
    'dlsite kr tags',
    '//db tags//',
    'db tags',
    'dlsite cv',
    'db cv',
    'age rating',
    'comments found',
    'cv',
    'tags',
  ];

  static String? _workCode(String? text) => RegExp(
    r'\b(?:RJ|BJ|VJ)\d+\b',
    caseSensitive: false,
  ).firstMatch(text ?? '')?.group(0)?.toUpperCase();

  static List<String> _stringList(dynamic value) {
    if (value is List) {
      return value
          .whereType<String>()
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    if (value is String) {
      return value
          .split(',')
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static String? _language(dynamic value) {
    String? raw;
    if (value is List) {
      for (final item in value) {
        if (item is String) {
          raw = item;
          break;
        }
      }
    } else if (value is String) {
      raw = value;
    }
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    return normalized.split(RegExp(r'[-_]')).first;
  }

  static String? _isoDate(String? value) => RegExp(
    r'^\d{4}-\d{2}-\d{2}',
  ).firstMatch(value?.trim() ?? '')?.group(0);

  static String? _japaneseDate(String text) {
    final match = RegExp(
      r'(\d{4})年(\d{1,2})月(\d{1,2})日',
    ).firstMatch(text);
    if (match == null) return null;
    return '${match.group(1)}-${match.group(2)!.padLeft(2, '0')}-${match.group(3)!.padLeft(2, '0')}';
  }

  static Map<String, dynamic>? _articleJsonLd(Document document) {
    Map<String, dynamic>? article;
    void visit(dynamic value) {
      if (article != null) return;
      if (value is List) {
        for (final entry in value) {
          visit(entry);
        }
      } else if (value is Map) {
        final type = value['@type'];
        final types = type is List ? type : [type];
        if (types.any(
          (item) =>
              item == 'Article' ||
              item == 'BlogPosting' ||
              item == 'WebPage' ||
              item == 'CreativeWork',
        )) {
          article = value.cast<String, dynamic>();
          return;
        }
        visit(value['@graph']);
      }
    }

    for (final script in document.querySelectorAll(
      'script[type="application/ld+json"]',
    )) {
      if (script.text.length > 1024 * 1024) continue;
      try {
        visit(jsonDecode(script.text));
      } on FormatException {
        continue;
      }
      if (article != null) break;
    }
    return article;
  }

  static String _hiddenText(String text) =>
      RegExp(r'<!--(.*?)-->', dotAll: true)
          .allMatches(text)
          .map((match) => match.group(1) ?? '')
          .join('\n');

  static String? _hiddenField(String hidden, String name) {
    final quoted = RegExp(
      '\\b${RegExp.escape(name)}\\s*=\\s*\'([^\']*)\'',
      caseSensitive: false,
    ).firstMatch(hidden);
    if (quoted != null) return quoted.group(1)?.trim();
    final boundaries = _hiddenFields
        .map(RegExp.escape)
        .join('|');
    final value = RegExp(
      '\\b${RegExp.escape(name)}\\s*=\\s*(.*?)'
      '(?=\\s+(?:$boundaries)\\s*=|--|\$)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(hidden);
    return value?.group(1)?.trim();
  }

  static List<String> _splitNames(String? value) => value == null
      ? const []
      : value
            .split(RegExp(r'[,、]'))
            .map((name) => name.trim())
            .where((name) => name.isNotEmpty)
            .toList();

  static void _addCredits(
    Map<String, List<String>> credits,
    String key,
    Iterable<String> values,
  ) {
    final list = credits.putIfAbsent(key, () => <String>[]);
    for (final value in values) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty && !list.contains(trimmed)) list.add(trimmed);
    }
  }

  static List<String> _visibleTags(Document document) {
    final raw = <String>[];
    final translated = <String>{};
    for (final anchor in document.querySelectorAll('a[href*="/tag/"]')) {
      final label = anchor.text.trim();
      if (label.isEmpty) continue;
      raw.add(label);
      for (final match in RegExp(r'【([^】]+)】').allMatches(label)) {
        final inner = match.group(1)?.trim();
        if (inner != null && inner.isNotEmpty) translated.add(inner);
      }
    }
    final tags = <String>[];
    for (final tag in raw) {
      if (translated.contains(tag)) continue;
      if (RegExp(r'^\d{4}$').hasMatch(tag)) continue;
      final age = rating(tag);
      if (age == 'r18' || age == 'r15') continue;
      if (!tags.contains(tag)) tags.add(tag);
    }
    return tags;
  }

  /// Parses the source-specific metadata on a work page. Language values are
  /// only taken from explicit language fields or explicit audio-language tags;
  /// generic tags are never treated as a language.
  static SourceWork detail(String text, SourceWork work) {
    final document = html.parse(text);
    final jsonLd = _articleJsonLd(document);
    final hidden = _hiddenText(text);
    final tags = <String>[];
    final credits = <String, List<String>>{};

    if (work.identity.source == 'asmr18') {
      tags.addAll(_stringList(jsonLd?['keywords']));
      final block = document.querySelector('#post-tag');
      if (block != null) {
        String? key;
        String? segment;
        for (final node in block.nodes) {
          if (node is Element && node.localName == 'span') {
            final field = _creditFields[node.text.trim()];
            key = field?.$1;
            segment = field?.$2;
          } else if (node is Element &&
              node.localName == 'a' &&
              key != null &&
              segment != null) {
            final href = node.attributes['href'] ?? '';
            if (href.contains(segment)) {
              _addCredits(credits, key, [node.text]);
            }
          }
        }
      }
      if (tags.isEmpty) tags.addAll(credits['genre'] ?? const []);
      for (final tag in credits['genre'] ?? const <String>[]) {
        if (!tags.contains(tag)) tags.add(tag);
      }
    } else if (work.identity.source == 'japaneseasmr') {
      final hiddenTags = _hiddenField(hidden, 'DB TAGS');
      if (hiddenTags != null && hiddenTags.isNotEmpty) {
        // Visible labels are preferred; the hidden list only fills gaps in
        // older pages that omit the tag links.
        if (_visibleTags(document).isEmpty) {
          for (final tag in hiddenTags.split(',')) {
            final value = tag.trim();
            if (value.isNotEmpty && !tags.contains(value)) tags.add(value);
          }
        }
      }
      tags.addAll(_visibleTags(document));
      _addCredits(
        credits,
        'voice_actors',
        _splitNames(
          _hiddenField(hidden, 'DB CV') ??
              _hiddenField(hidden, 'DLSITE CV') ??
              _hiddenField(hidden, 'unfiltered_cv') ??
              _hiddenField(hidden, 'cv'),
        ),
      );
      _addCredits(credits, 'circle', [
        _hiddenField(hidden, 'ENG CIRCLE'),
        _hiddenField(hidden, 'JP CIRCLE'),
      ].whereType<String>());
      _addCredits(credits, 'series', [
        _hiddenField(hidden, 'ENG SERIES'),
        _hiddenField(hidden, 'JP SERIES'),
      ].whereType<String>());
    }

    final metaText =
        document
            .querySelector('#post-category, .post-meta, .entry-meta')
            ?.outerHtml ??
        '';
    final detailAge =
        rating(metaText) ??
        rating(_stringList(jsonLd?['articleSection']).join(' ')) ??
        rating(hidden);
    final age = detailAge == 'r18' || detailAge == 'r15'
        ? detailAge
        : work.age ?? detailAge;
    final language = work.identity.source == 'asmr18'
        ? _language(jsonLd?['inLanguage']) ?? work.language
        : work.language;
    final release = work.identity.source == 'asmr18'
        ? _isoDate(jsonLd?['datePublished'] as String?) ??
              _japaneseDate(
                document.querySelector('#post-time')?.text ?? '',
              ) ??
              work.release
        : _hiddenField(hidden, 'RELEASE DATE') ?? work.release;
    final catalogCode =
        work.catalogCode ??
        _workCode(_hiddenField(hidden, 'rjcode')) ??
        _workCode(_hiddenField(hidden, 'eng rjcode')) ??
        _workCode(work.identity.id) ??
        _workCode(work.pageUrl);
    final circle = credits['circle'] ?? const <String>[];

    return SourceWork(
      identity: work.identity,
      title: work.title,
      pageUrl: work.pageUrl,
      creator: work.creator ?? (circle.isEmpty ? null : circle.first),
      artworkUrl:
          work.artworkUrl ??
          document
              .querySelector('meta[property="og:image"]')
              ?.attributes['content'],
      age: age,
      language: language,
      release: release,
      catalogCode: catalogCode,
      tags: tags,
      credits: credits,
      streamUrl: work.streamUrl ?? _streamUrl(text),
      chapters: work.chapters.isNotEmpty ? work.chapters : _chapters(document),
    );
  }

  static final _m3u8 = RegExp(r'''https?://[^\s'"`<>\\]+\.m3u8''');

  static String? _streamUrl(String text) {
    final direct = _m3u8.firstMatch(text)?.group(0);
    if (direct != null) return direct;
    for (final script in html.parse(text).querySelectorAll('script')) {
      final unpacked = unpackPlayer(script.text);
      final url = unpacked == null ? null : _m3u8.firstMatch(unpacked)?.group(0);
      if (url != null) return url;
    }
    return null;
  }

  static List<SourceChapter> _chapters(Document document) => [
    for (final link in document.querySelectorAll('#chapter a[data-value]'))
      if (int.tryParse(link.attributes['data-value']!.trim()) case final start?)
        SourceChapter(
          title: link.nodes
              .whereType<Text>()
              .map((node) => node.text)
              .join()
              .trim(),
          startSeconds: start,
        ),
  ];

  static Uri? generalCategory(String text, Uri base) {
    for (final link in html.parse(text).querySelectorAll('a[href]')) {
      final uri = _webUrl(base, link.attributes['href']);
      if (uri?.host == base.host &&
          (RegExp(r'^/(tag|category|rating)/').hasMatch(uri!.path) ||
              RegExp(r'^/allages/?$').hasMatch(uri.path)) &&
          rating('${link.text} ${uri.path}') == 'general') {
        return uri;
      }
    }
    return null;
  }

  static String? rating(String text) {
    final value = text.toLowerCase();
    if (RegExp(
      r'(^|[^a-z0-9])(nsfw|r[\s_-]?18g?)(?=$|[^a-z0-9])|成人|18禁',
    ).hasMatch(value)) {
      return 'r18';
    }
    if (RegExp(r'(^|[^a-z0-9])r[\s_-]?15(?=$|[^a-z0-9])').hasMatch(value)) {
      return 'r15';
    }
    if (RegExp(r'(^|[^a-z])sfw([^a-z]|$)|all[\s_-]?ages|全年齢').hasMatch(value)) {
      return 'general';
    }
    return null;
  }

  static bool isEmptyCatalog(String text) => RegExp(
    r'no results|nothing found|見つかりません|該当する',
    caseSensitive: false,
  ).hasMatch(html.parse(text).body?.text ?? '');
  static SourcePage catalog(
    String text,
    Uri page,
    String source, {
    bool generalScoped = false,
  }) {
    final document = html.parse(text);
    final works = <String, SourceWork>{};
    bool isWorkPath(String path) => source == 'japaneseasmr'
        ? RegExp(r'^/\d+/?$').hasMatch(path)
        : RegExp(
            r'^/(?:boys|girls|otome|allages)/[^/]+/?$',
            caseSensitive: false,
          ).hasMatch(path);
    for (final anchor in document.querySelectorAll('a[href]')) {
      final uri = _webUrl(page, anchor.attributes['href']);
      if (uri == null || uri.host != page.host) continue;
      if (!isWorkPath(uri.path)) continue;
      final image = anchor.querySelector('img');
      Element card = anchor;
      for (var level = 0; level < 4 && card.parent != null; level++) {
        if (card.localName == 'article' ||
            RegExp(
              r'(^|\s)(post|post-item|video-item|thumb-block)(\s|$)',
            ).hasMatch(card.className)) {
          break;
        }
        if (card.parent!.localName == 'body') break;
        final siblingWorks = card.parent!
            .querySelectorAll('a[href]')
            .map((a) => _webUrl(page, a.attributes['href']))
            .whereType<Uri>()
            .where((u) => u.host == page.host && isWorkPath(u.path))
            .map((u) => u.path)
            .toSet();
        if (siblingWorks.length > 1) break;
        card = card.parent!;
      }
      final cover = image ?? card.querySelector('img');
      if (cover == null) continue;
      final title =
          card
              .querySelector('h2, h3, .post-title, .entry-title')
              ?.text
              .trim() ??
          anchor.attributes['title'] ??
          cover.attributes['alt'] ??
          anchor.text.trim();
      if (title.isEmpty) continue;
      final classifications = card.querySelectorAll('a[href]').where((a) {
        final path = _webUrl(page, a.attributes['href'])?.path ?? '';
        return RegExp(r'^/(tag|category|rating)/').hasMatch(path);
      });
      final metadata =
          '${card.className} ${classifications.map((a) => "${a.attributes['href']} ${a.text}").join(' ')}';
      final explicitAge = rating(metadata);
      // ASMR18 categorises works by path: only `/allages/` is general, so the
      // remaining work paths carry an explicit adult rating.
      final age =
          explicitAge ??
          (uri.path.startsWith('/allages/') || generalScoped
              ? 'general'
              : source == 'japaneseasmr'
              ? null
              : 'r18');
      String? language;
      for (final tag in card.querySelectorAll(
        'a[href*="/tag/"], a[href*="/language/"]',
      )) {
        final tagValue = tag.text.trim().toLowerCase();
        // Only explicit audio-language labels identify the recording
        // language. A generic "English" or "Japanese" tag may describe the
        // page or the subtitles instead, so it is deliberately ignored.
        if (['english audio', '英語'].contains(tagValue)) {
          language = 'en';
        }
        if (['japanese audio', '日本語'].contains(tagValue)) {
          language = 'ja';
        }
      }
      works[uri.path] = SourceWork(
        identity: SourceIdentity(
          source,
          '${page.scheme}://${page.host}',
          uri.path,
        ),
        title: title,
        pageUrl: uri.replace(query: '', fragment: '').toString(),
        age: age,
        language: language,
        artworkUrl: _webUrl(
          page,
          cover.attributes['data-src'] ??
              cover.attributes['data-lazy-src'] ??
              cover.attributes['src'],
        )?.toString(),
        // A work URL ends in a trailing slash, so `pathSegments.last` is
        // empty for those pages; scan the whole path instead.
        catalogCode: _workCode(title) ?? _workCode(uri.path),
      );
    }
    final next = document.querySelector(
      'a[rel="next"], a.next, .next.page-numbers',
    );
    final nextUri = _webUrl(page, next?.attributes['href']);
    return SourcePage(
      works.values.toList(),
      nextCursor: nextUri?.host == page.host ? nextUri?.toString() : null,
    );
  }

  static List<SourceTrack> tracks(
    String text,
    SourceWork work, {
    Uri? mediaBase,
  }) {
    final base = mediaBase ?? Uri.parse(work.pageUrl);
    final document = html.parse(text);
    final urls = <String, String?>{};
    void add(String? raw, String? label) {
      final uri = _webUrl(base, raw);
      if (uri == null ||
          !RegExp(
            r'\.(mp3|m4a|aac|wav|flac|ogg|opus|m3u8|mp4)$',
            caseSensitive: false,
          ).hasMatch(uri.path)) {
        return;
      }
      urls.putIfAbsent(
        uri.toString(),
        () => label?.trim().isNotEmpty == true ? label!.trim() : null,
      );
    }

    for (final element in document.querySelectorAll(
      'audio[src], video[src], audio source[src], video source[src], [data-audio], [data-mp3]',
    )) {
      add(
        element.attributes['src'] ??
            element.attributes['data-audio'] ??
            element.attributes['data-mp3'],
        element.attributes['title'] ?? element.attributes['data-title'],
      );
    }
    for (final script in document.querySelectorAll('script')) {
      if (script.attributes['type'] == 'application/json' &&
          script.text.length <= 1024 * 1024) {
        void playlist(dynamic value, int depth) {
          if (depth > 16) return;
          if (value is List) {
            for (final entry in value.take(2000)) {
              playlist(entry, depth + 1);
            }
          } else if (value is Map) {
            final url =
                value['src'] ??
                value['file'] ??
                value['url'] ??
                value['contentUrl'];
            final title = value['title'] ?? value['name'];
            if (url is String) add(url, title is String ? title : null);
            for (final entry in value.values) {
              if (entry is Map || entry is List) playlist(entry, depth + 1);
            }
          }
        }

        try {
          playlist(jsonDecode(script.text), 0);
        } on FormatException {
          /* Other page data is not a playlist. */
        }
      }
      var code = script.text;
      final unpacked = unpackPlayer(code);
      if (unpacked != null) code = '$code\n$unpacked';
      // Parse media literals only. Arbitrary downloaded JavaScript is never run.
      for (final match in RegExp(
        r'''(?:file|src|url|mp3|audio|hls)\s*["']?\s*:\s*["']([^"']+)["']''',
        caseSensitive: false,
      ).allMatches(code)) {
        add(match.group(1), null);
      }
      for (final match in RegExp(
        r'''["'](https?:(?:\\/|/){2}[^"']+\.(?:m3u8|mp3|m4a|flac|wav)(?:\?[^"']*)?)["']''',
        caseSensitive: false,
      ).allMatches(code)) {
        add(match.group(1), null);
      }
    }
    return [
      for (final entry in urls.entries)
        SourceTrack(
          identity: SourceIdentity(
            work.identity.source,
            work.identity.scope,
            '${work.identity.id}#${Uri.parse(entry.key).replace(query: '', fragment: '')}',
          ),
          title:
              entry.value ??
              (urls.length == 1
                  ? work.title
                  : Uri.parse(entry.key).pathSegments.last),
          url: entry.key,
          age: work.age,
          language: work.language,
          artworkUrl: work.artworkUrl,
          album: work.title,
          artist: work.creator,
          codec:
              Uri.parse(entry.key).path.split('.').last.toLowerCase() == 'mp3'
              ? 'mp3'
              : null,
          headers: {
            'Referer': work.pageUrl,
            'Origin': '${base.scheme}://${base.host}',
          },
        ),
    ];
  }

  static String? unpackPlayer(String script) {
    // Decode the data table in the common public packed-player format; do not
    // evaluate the function or any other page code.
    final match = RegExp(
      r'''\}\s*\(\s*'((?:\\.|[^'\\])*)'\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*'((?:\\.|[^'\\])*)'\.split\('\|'\)''',
      dotAll: true,
    ).firstMatch(script);
    if (match == null) return null;
    final radix = int.tryParse(match.group(2)!);
    final count = int.tryParse(match.group(3)!);
    if (radix == null ||
        radix < 2 ||
        radix > 62 ||
        count == null ||
        count > 10000) {
      return null;
    }
    String literal(String value) => value
        .replaceAll(r"\'", "'")
        .replaceAll(r'\/', '/')
        .replaceAll(r'\\', r'\');
    final data = literal(match.group(1)!);
    final dictionary = literal(match.group(4)!).split('|');
    return data.replaceAllMapped(RegExp(r'\b[0-9a-zA-Z]+\b'), (token) {
      int? index = 0;
      for (final code in token.group(0)!.codeUnits) {
        final digit = code >= 48 && code <= 57
            ? code - 48
            : code >= 97 && code <= 122
            ? code - 97 + 10
            : code - 65 + 36;
        if (digit < 0 || digit >= radix || index! > 10000) {
          index = null;
          break;
        }
        index = index * radix + digit;
      }
      return index != null &&
              index < dictionary.length &&
              dictionary[index].isNotEmpty
          ? dictionary[index]
          : token.group(0)!;
    });
  }
}
