import 'package:html_email_renderer/src/parsing/html_email_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' show Node;

import 'support/perf.dart';

void main() {
  test('cleans event attributes on the rendered root and its HTML ancestor', () {
    final root = HtmlEmailParser()
        .parse(
          '<html onload="ignored"><body onload="ignored"><p>Text</p></body></html>',
        )
        .root;
    expect(root.attributes.containsKey('onload'), isFalse);
    expect(root.parent!.attributes.containsKey('onload'), isFalse);
    expect(root.text, 'Text');
  });
  final parser = HtmlEmailParser();

  test('removes script elements', () {
    final result = parser.parse('<p>hi</p><script>evil()</script>');
    expect(result.root.querySelector('script'), isNull);
    expect(result.root.text, contains('hi'));
  });

  test('strips on* event handlers', () {
    final result = parser.parse('<p onclick="x()" onmouseover="y()">hi</p>');
    final p = result.root.querySelector('p')!;
    expect(p.attributes.containsKey('onclick'), isFalse);
    expect(p.attributes.containsKey('onmouseover'), isFalse);
  });

  test('neutralizes javascript: URLs but keeps http links', () {
    final result = parser.parse(
      '<a href="javascript:alert(1)">a</a><a href="https://ok.test">b</a>',
    );
    final links = result.root.querySelectorAll('a');
    expect(links[0].attributes.containsKey('href'), isFalse);
    expect(links[1].attributes['href'], 'https://ok.test');
  });

  test('collects <style> css before stripping the element', () {
    final result = parser.parse(
      '<html><head><style>.x{color:red}</style></head><body><p class="x">hi</p></body></html>',
    );
    expect(result.root.querySelector('style'), isNull);
    expect(result.stylesheet.rules, isNotEmpty);
  });

  test('keeps data: image sources on img', () {
    final result = parser.parse(
      '<img src="data:image/png;base64,AAAA"><img src="javascript:1">',
    );
    final imgs = result.root.querySelectorAll('img');
    expect(imgs[0].attributes['src'], startsWith('data:'));
    expect(imgs[1].attributes.containsKey('src'), isFalse);
  });

  test('strips javascript: obfuscated with control chars in the scheme', () {
    // Entity-decoded to `java\tscript:` / `java\nscript:` at parse time; browsers
    // strip the control char and execute, so the sanitizer must too.
    final result = parser.parse(
      '<a href="java&#9;script:alert(1)">a</a>'
      '<a href="java&#10;script:alert(1)">b</a>'
      '<a href="  javascript:alert(1)">c</a>',
    );
    for (final a in result.root.querySelectorAll('a')) {
      expect(
        a.attributes.containsKey('href'),
        isFalse,
        reason: 'obfuscated javascript: survived on ${a.outerHtml}',
      );
    }
  });

  test('keeps genuine relative and anchor URLs', () {
    final result = parser.parse(
      '<a href="/path/page">a</a><a href="#section">b</a>'
      '<a href="../x">c</a>',
    );
    final links = result.root.querySelectorAll('a');
    expect(links[0].attributes['href'], '/path/page');
    expect(links[1].attributes['href'], '#section');
    expect(links[2].attributes['href'], '../x');
  });

  test('flattens DOM nested beyond the depth limit like Blink', () {
    // Blink stops nesting at its depth limit and inserts deeper elements as
    // siblings; a legacy email with hundreds of unclosed <font> tags still
    // renders in Chrome, so it must not be rejected here either.
    final deep = HtmlEmailParser(maxDomDepth: 50);
    final html = '${'<div>' * 200}deep text${'</div>' * 200}';
    final parsed = deep.parse(html);
    expect(parsed.root.text, contains('deep text'));
    var maxDepth = 0;
    final pending = <(Node, int)>[(parsed.root, 0)];
    while (pending.isNotEmpty) {
      final (node, depth) = pending.removeLast();
      if (depth > maxDepth) maxDepth = depth;
      for (final child in node.nodes) {
        pending.add((child, depth + 1));
      }
    }
    expect(maxDepth, lessThanOrEqualTo(50));
    // The node limit still applies to the hoisted nodes.
    expect(
      () => HtmlEmailParser(
        maxDomDepth: 10,
        maxDomNodes: 100,
      ).parse('${'<div>' * 300}x${'</div>' * 300}'),
      throwsA(isA<HtmlContentLimitException>()),
    );
  });

  test('many removed or replaced children keep the order of the others', () {
    final html = StringBuffer();
    for (var i = 0; i < 100; i++) {
      html.write(
        'a$i<input><!--c--><object><b>b$i</b><script></script></object>'
        '<audio>c$i<source src="x"></audio><i>d$i</i>',
      );
    }
    final root = parser.parse('<div>$html</div>').root;
    expect(
      root.text,
      [for (var i = 0; i < 100; i++) 'a${i}b${i}c${i}d$i'].join(),
    );
    final div = root.querySelector('div')!;
    expect(div.children, hasLength(200));
    expect(div.nodes.every((node) => node.parent == div), isTrue);
  });

  test('removed and replaced elements take linear time', () {
    // Node limits do not apply here: the default one allows 50,000 nodes.
    parser.parse('<audio><p>a</p></audio><svg><a><rect/></a></svg><input>');
    for (final (label, size, make) in <(String, int, String Function(int))>[
      ('removed elements', 10000, (n) => '<input>' * n),
      ('fallback content', 8000, (n) => '<audio>${'<p>a</p>' * n}</audio>'),
      ('replaced elements', 8000, (n) => '<object><b>a</b></object>' * n),
      ('links in an SVG', 8000, (n) => '<svg>${'<a><g/></a>' * n}</svg>'),
      ('one link in an SVG', 14000, (n) => '<svg><a>${'<g/>' * n}</a></svg>'),
      ('a <noscript>', 14000, (n) => '<noscript>${'<br>' * n}</noscript>'),
    ]) {
      expectLinearTime(label, size, (n) => parser.parse(make(n)));
    }
  });
}
