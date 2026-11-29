import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:kikoeru_flutter/src/sources/source_models.dart';
import 'package:kikoeru_flutter/src/sources/website_connector.dart';

void main() {
  final asmr18Base = Uri.parse('https://asmr18.fans/');
  final japaneseAsmrBase = Uri.parse('https://japaneseasmr.com/');

  test('ASMR18 details use JSON-LD and the site credit taxonomy', () {
    const work = SourceWork(
      identity: SourceIdentity(
        'asmr18',
        'https://asmr18.fans',
        '/allages/rj01402188/',
      ),
      title: '【CV.夏吉ゆうこ】高校で再会した幼馴染の距離感がおかしい',
      pageUrl: 'https://asmr18.fans/allages/rj01402188/',
      age: 'general',
    );
    const html = r'''
<html><head>
<meta property="og:image" content="https://asmr18.fans/cover.jpg">
<script type="application/ld+json" class="yoast-schema-graph">{"@context":"https://schema.org","@graph":[{"@type":"Article","headline":"Rain","datePublished":"2026-10-26T19:07:39+00:00","keywords":["ASMR","バイノーラル/ダミヘ","ほのぼの","健全","日常/生活","癒し","耳かき","萌え"],"articleSection":["全年齢向け"],"inLanguage":"ja"}]}</script>
</head><body>
<div id="post-category"><a href="https://asmr18.fans/allages/" rel="tag">全年齢向け</a></div>
<div id="post-time">2026年10月27日4時</div>
<div id="post-tag">
  <span>声優</span><a href="https://asmr18.fans/cv/natsuyoshi/">夏吉ゆうこ</a>
  <span>サークル</span><a href="https://asmr18.fans/circle/kougaryou/">工画堂スタジオ</a>
  <span>シナリオ</span><a href="https://asmr18.fans/scenario/kawa/">皮商人49</a>, <a href="https://asmr18.fans/scenario/toku/">遠久茂</a>
  <span>イラスト</span><a href="https://asmr18.fans/illustrator/omoti/">Omoti</a>
  <span>シリーズ</span><a href="https://asmr18.fans/series/zero/">ゼロ距離ガール</a>
  <span>音楽</span><a href="https://asmr18.fans/music/kitami/">北見杏歌</a>
  <span>ジャンル</span><a href="https://asmr18.fans/genre/asmr/">ASMR</a>, <a href="https://asmr18.fans/genre/ear/">耳かき</a>
</div>
<audio src="https://cdn.example.org/recording.mp3"></audio>
</body></html>''';

    final detail = WebsiteParser.detail(html, work);

    expect(detail.tags, containsAll(['ASMR', 'バイノーラル/ダミヘ', '耳かき']));
    expect(detail.credits['voice_actors'], ['夏吉ゆうこ']);
    expect(detail.credits['circle'], ['工画堂スタジオ']);
    expect(detail.credits['scenario'], ['皮商人49', '遠久茂']);
    expect(detail.credits['illustrator'], ['Omoti']);
    expect(detail.credits['series'], ['ゼロ距離ガール']);
    expect(detail.credits['music'], ['北見杏歌']);
    expect(detail.age, 'general');
    expect(detail.language, 'ja');
    expect(detail.release, '2026-10-26');
    expect(detail.catalogCode, 'RJ01402188');
    expect(detail.artworkUrl, 'https://asmr18.fans/cover.jpg');
  });

  test('JapaneseASMR details use its tag list and hidden work fields', () {
    const work = SourceWork(
      identity: SourceIdentity(
        'japaneseasmr',
        'https://japaneseasmr.com',
        '/152161/',
      ),
      title: '搾精淫魔エステ100分コース',
      pageUrl: 'https://japaneseasmr.com/152161/',
      age: 'r18',
    );
    const hidden = r'''
[eng rjcode='RJ01760149' gallery='1' multiple_parts='' omake='' omakename='' customname2='' customname2display='' customname1='' cv = 'Flan Kulumu 【来夢ふらん】' unfiltered_cv='来夢ふらん' autocv='' dynamic='1' post='152161'] RE CODE = RE01760149 RELEASE DATE = 2026 CIRCLE ID = 8747 ENG CIRCLE = Dream Factory JP CIRCLE = ドリームファクトリー ENG SERIES = JP SERIES = TAGS = 逆転無し,ローション,お姉さん,サキュバス/淫魔,女性優位,マッサージ,逆レ,逆レイプ,男性受け DLSITE EN TAGS = No Reverse,Lotion,Oneesan / Older Girl / Older Sister,Succubus / Incubus,Femdom,Massage,Reverse Rape,Submissive Man DLSITE JP TAGS = 逆転無し,ローション,お姉さん,サキュバス/淫魔,女性優位,マッサージ,逆レ,逆レイプ,男性受け DLSITE KR TAGS = 역전 없음,로션,누나/언니,서큐버스/음마,여성 우위,마사지,역간,남성 수 DB TAGS = Lotion 【ローション】, Oneesan/Older Girl/Older Sister 【お姉さん】, Submissive Man 【男性受け】 //DB TAGS//= lotion,oneesan,submissive man DB CV = 来夢ふらん DLSITE CV = 来夢ふらん AGE RATING = R18 Comments found = 1 Category: NSFW | 成人向け | 18禁 | R-18 | X-rated | maniax
''';
    final html = '''
<html><body>
<!--$hidden-->
<div class="post-meta"><a href="https://japaneseasmr.com/category/rating/maniax/">NSFW / R18</a></div>
<div class="entry-tags">
  <a href="https://japaneseasmr.com/tag/yuri/">Yuri / Girls love / 百合</a>
  <a href="https://japaneseasmr.com/tag/18kin/">18禁</a>
  <a href="https://japaneseasmr.com/tag/2026/">2026</a>
  <a href="https://japaneseasmr.com/tag/femdom/">Femdom</a>
  <a href="https://japaneseasmr.com/tag/lotion/">Lotion 【ローション】</a>
  <a href="https://japaneseasmr.com/tag/ro-syon/">ローション</a>
  <a href="https://japaneseasmr.com/tag/english/">English</a>
</div>
<audio src="https://v.weeab0o.xyz/RJ01760149/index.m3u8"></audio>
</body></html>''';

    final detail = WebsiteParser.detail(html, work);

    expect(detail.tags, containsAll(['Yuri / Girls love / 百合', 'Femdom']));
    expect(detail.tags, contains('Lotion 【ローション】'));
    expect(detail.tags, isNot(contains('2026')));
    expect(detail.tags, isNot(contains('18禁')));
    expect(detail.tags, isNot(contains('ローション')));
    expect(detail.credits['voice_actors'], ['来夢ふらん']);
    expect(
      detail.credits['circle'],
      containsAll(['Dream Factory', 'ドリームファクトリー']),
    );
    expect(detail.age, 'r18');
    expect(
      detail.language,
      isNull,
      reason: 'JapaneseASMR has no audio-language taxonomy; a generic tag '
          'must not be treated as one.',
    );
    expect(detail.release, '2026');
    expect(detail.catalogCode, 'RJ01760149');
  });

  test('ASMR18 catalog fills the work code from the URL slug', () {
    final page = WebsiteParser.catalog(
      '''<article class="post">
      <a href="/boys/rj01402188/"><img src="/cover.jpg"></a>
      <h2><a href="/boys/rj01402188/">A title without a code</a></h2>
      </article>''',
      asmr18Base,
      'asmr18',
    );

    expect(page.works.single.catalogCode, 'RJ01402188');
    expect(page.works.single.age, 'r18');
  });

  test('JapaneseASMR catalog keeps explicit audio-language tags only', () {
    final page = WebsiteParser.catalog(
      '''<article class="post">
      <a href="/123/"><img src="/cover.jpg"></a>
      <h2><a href="/123/">Rain sounds</a></h2>
      <a href="/tag/english/">English</a>
      <a href="/tag/english-audio/">English audio</a>
      </article>''',
      japaneseAsmrBase,
      'japaneseasmr',
      generalScoped: true,
    );

    expect(page.works.single.language, 'en');
  });

  test('asmr18 work page exposes stream URL and chapters', () {
    final html = File(
      'test/fixtures/asmr18_RJ01741555_page.html',
    ).readAsStringSync();
    const work = SourceWork(
      identity: SourceIdentity(
        'asmr18',
        'https://asmr18.fans',
        '/allages/rj01741555/',
      ),
      title: '【CV.夏吉ゆうこ】べたつく身体を寄せ合えば',
      pageUrl: 'https://asmr18.fans/allages/rj01741555/',
      age: 'general',
    );

    final detail = WebsiteParser.detail(html, work);

    expect(detail.catalogCode, 'RJ01741555');
    expect(
      detail.streamUrl,
      'https://cdn3.cloudintech.net/file/RJ01741555/RJ01741555.m3u8',
    );
    expect(detail.chapters, hasLength(7));
    expect(
      detail.chapters.map((chapter) => chapter.startSeconds).toList(),
      [0, 1542, 2634, 3337, 4685, 4998, 5444],
    );
    expect(detail.chapters.first.title, startsWith('01.'));
    expect(detail.chapters.last.title, 'タイトルコール');
    expect(detail.credits['voice_actors'], contains('夏吉ゆうこ'));
    expect(detail.credits['circle'], contains('Yostar'));
    expect(detail.age, 'general');
  });
}
