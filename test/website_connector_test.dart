import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/sources/source_models.dart';
import 'package:kikoeru_flutter/src/sources/website_connector.dart';

void main() {
  test(
    'published playlist keeps every file name and accompanying documents',
    () async {
      final source = WebsiteConnector.japaneseAsmr(
        fetch: (_, __) async => '''
      <div class="entry-content">
        <script type="application/json" class="wp-playlist-script">{"tracks":[
          {"src":"https://media.example.org/01-rain.mp3","title":"01 Rain"},
          {"src":"https://media.example.org/02-wind.mp3","title":"02 Wind"}
        ]}</script>
        <a href="https://media.example.org/booklet.pdf">Booklet</a>
        <a href="https://media.example.org/lyrics.srt" download>Subtitles</a>
      </div><aside><a href="https://ads.example.org/ad.pdf">Ad</a></aside>''',
      );
      final details = await source.details(
        const SourceWork(
          identity: SourceIdentity(
            'japaneseasmr',
            'https://japaneseasmr.com',
            '/1/',
          ),
          title: 'Nature',
          pageUrl: 'https://japaneseasmr.com/1/',
          age: 'general',
        ),
      );
      expect(details.tracks.map((t) => t.title), ['01 Rain', '02 Wind']);
      expect(details.files.map((f) => f.title), ['Booklet', 'Subtitles']);
    },
  );

  test(
    'ASMR18 hostname is not an adult classification on all-ages details',
    () async {
      expect(
        WebsiteParser.rating(
          '<a href="https://asmr18.fans/allages/one/">All ages</a>',
        ),
        'general',
      );
      final source = WebsiteConnector.asmr18(
        fetch: (_, __) async => '''
      <div class="post-meta"><a href="https://asmr18.fans/allages/">All ages</a></div>
      <audio src="https://media.example.org/rain.mp3"></audio>''',
      );
      final details = await source.details(
        const SourceWork(
          identity: SourceIdentity(
            'asmr18',
            'https://asmr18.fans',
            '/allages/one/',
          ),
          title: 'Rain',
          pageUrl: 'https://asmr18.fans/allages/one/',
          age: 'general',
        ),
      );
      expect(details.work.age, 'general');
      expect(details.tracks.single.age, 'general');
      expect(WebsiteParser.rating('tag-r18'), 'r18');
      expect(WebsiteParser.rating('ASMR18'), isNull);
    },
  );

  final base = Uri.parse('https://japaneseasmr.com/');
  test(
    'catalog uses card identity, scoped rating and explicit audio language',
    () {
      final page = WebsiteParser.catalog(
        '''<article class="post tag-sfw">
      <a href="/123/"><img src="/art.jpg" alt="Rain sounds"></a>
      <h2><a href="/123/">Rain sounds</a></h2><a href="/tag/english/">English audio</a>
      </article><a rel="next" href="/page/2/">Next</a>''',
        base,
        'japaneseasmr',
      );
      expect(page.works.single.identity.id, '/123/');
      expect(page.works.single.age, 'general');
      expect(page.works.single.language, 'en');
      expect(page.nextCursor, 'https://japaneseasmr.com/page/2/');
    },
  );
  test(
    'NSFW never matches SFW and title language never sets audio language',
    () {
      final page = WebsiteParser.catalog(
        '''<article class="post tag-nsfw">
      <a href="/123/"><img src="/art.jpg" alt="English title"></a></article>''',
        base,
        'japaneseasmr',
      );
      expect(page.works.single.age, 'r18');
      expect(page.works.single.language, isNull);
    },
  );
  test('general category link is discovered from navigation', () {
    expect(
      WebsiteParser.generalCategory('<a href="/tag/sfw/">SFW / 全年齢</a>', base),
      Uri.parse('https://japaneseasmr.com/tag/sfw/'),
    );
    expect(
      WebsiteParser.generalCategory(
        '<a href="/tag/nsfw/">NSFW / R18</a>',
        base,
      ),
      isNull,
    );
  });
  test('adjacent cards and titles cannot supply a missing rating', () {
    final page = WebsiteParser.catalog(
      '''<div class="grid"><div>
      <a href="/1/"><img alt="First" src="/1.jpg"></a><a href="/tag/sfw/">SFW</a></div>
      <div><a href="/2/"><img alt="SFW is just a title" src="/2.jpg"></a></div></div>''',
      base,
      'japaneseasmr',
    );
    expect(page.works.first.age, 'general');
    expect(page.works.last.age, isNull);
    expect(
      WebsiteParser.generalCategory('<a href="/123/">SFW story</a>', base),
      isNull,
    );
  });
  test(
    'public packed player configuration is decoded as data without execution',
    () {
      final unpacked = WebsiteParser.unpackPlayer(
        "eval(function(p,a,c,k,e,d){}('0({1:[{2:\"3://4.5/6.7\"}]})',62,8,'player|sources|file|https|cdn|example|rain|m3u8'.split('|'),0,{}))",
      );
      expect(
        unpacked,
        'player({sources:[{file:"https://cdn.example/rain.m3u8"}]})',
      );
    },
  );
  test(
    'details resolve advertised media only, ignore ads and retain referer',
    () {
      const work = SourceWork(
        identity: SourceIdentity(
          'japaneseasmr',
          'https://japaneseasmr.com',
          '/123/',
        ),
        title: 'Rain',
        pageUrl: 'https://japaneseasmr.com/123/',
        age: 'general',
      );
      final tracks = WebsiteParser.tracks('''<h1>Rain</h1><audio controls>
      <source src="https://media.example.org/rain.mp3?token=abc" type="audio/mpeg"></audio>
      <a href="https://ads.example.org/advert.mp3">advert</a>''', work);
      expect(tracks.length, 1);
      expect(tracks.single.headers['Referer'], work.pageUrl);
      expect(tracks.single.url, contains('token=abc'));
      expect(tracks.single.identity.source, 'japaneseasmr');
      expect(WebsiteParser.tracks('<h1>RJ12345</h1>', work), isEmpty);
    },
  );
  test('ASMR18 parses explicit player config and all-ages paths', () {
    final page = WebsiteParser.catalog(
      '''<article><a href="/allages/rj123/">
      <img data-src="/cover.jpg" alt="Evening rain"></a></article>''',
      Uri.parse('https://asmr18.fans/'),
      'asmr18',
    );
    expect(page.works.single.age, 'general');
    final track = WebsiteParser.tracks(
      '''<video id="player1"></video>
      <script>player({sources:[{file:"https://media.example.org/rain.m3u8"}]});</script>''',
      page.works.single,
    ).single;
    expect(track.isHls, isTrue);
  });
  test(
    'failed source does not invent media or accept another source cursor',
    () async {
      final source = WebsiteConnector.japaneseAsmr(
        fetch: (uri, headers) async => '<html>challenge</html>',
      );
      expect(
        () => source.browse(
          const SourceQuery(mode: AudienceMode.general),
          cursor: 'https://other.example.org/',
        ),
        throwsA(isA<Exception>()),
      );
      await expectLater(
        source.browse(const SourceQuery(mode: AudienceMode.general)),
        throwsA(isA<Exception>()),
      );
    },
  );
}
