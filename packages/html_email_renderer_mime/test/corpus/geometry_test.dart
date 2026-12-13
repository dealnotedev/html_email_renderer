import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'geometry.dart';

Future<Map<String, int>> _measure(WidgetTester tester, Widget body) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 320,
          height: 480,
          child: SingleChildScrollView(child: body),
        ),
      ),
    ),
  );
  return inspectGeometry(
    tester.getRect(find.byType(SingleChildScrollView)),
    tester.renderObjectList<RenderParagraph>(find.byType(RichText)),
  );
}

void main() {
  testWidgets(
    'finds text gaps below the fold without treating the viewport as a crop',
    (tester) async {
      final result = await _measure(
        tester,
        const Column(
          children: [
            SizedBox(height: 150),
            Text('First row'),
            SizedBox(height: 700),
            Text('Final row'),
          ],
        ),
      );
      expect(result['words'], 4);
      expect(result['clipped'], 0);
      expect(result['largestGap'], 700);
    },
  );

  testWidgets('counts words cut by an ancestor or the horizontal screen edge', (
    tester,
  ) async {
    final result = await _measure(
      tester,
      Column(
        children: [
          const ClipRect(
            child: SizedBox(
              width: 20,
              child: Text(
                'Amount',
                softWrap: false,
                overflow: TextOverflow.visible,
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(160, 0),
            child: const Text('Price'),
          ),
          Transform.scale(
            scale: .4,
            child: const Text('Small', style: TextStyle(fontSize: 16)),
          ),
        ],
      ),
    );
    expect(result['words'], 3);
    expect(result['clipped'], 2);
    expect(result['tiny'], 1);
  });

  testWidgets(
    'separates overlapping paragraphs from tightly spaced rows and inline widgets',
    (tester) async {
      final result = await _measure(
        tester,
        const Column(
          children: [
            SizedBox(
              height: 80,
              child: Stack(
                children: [
                  Text('First', style: TextStyle(fontSize: 20)),
                  Positioned(
                    top: 4,
                    left: 8,
                    child: Text('Second', style: TextStyle(fontSize: 20)),
                  ),
                  Positioned(
                    top: 22,
                    child: Text('Next', style: TextStyle(fontSize: 20)),
                  ),
                ],
              ),
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: 'Before'),
                  WidgetSpan(child: Text('Action')),
                  TextSpan(text: 'After'),
                ],
              ),
            ),
          ],
        ),
      );
      expect(result['words'], 6);
      expect(result['overlaps'], 1);
    },
  );

  testWidgets(
    'ignores invisible preheaders and control-only runs when measuring leading space',
    (tester) async {
      final result = await _measure(
        tester,
        const Stack(
          children: [
            Opacity(opacity: 0, child: Text('Hidden preheader')),
            Text('\u200b \u2060 \ufdd0'),
            Padding(padding: EdgeInsets.only(top: 530), child: Text('Balance')),
          ],
        ),
      );
      expect(result['words'], 1);
      expect(result['largestGap'], 530);
      expect(result['clipped'], 0);
    },
  );

  testWidgets('includes clipping and line truncation by the paragraph itself', (
    tester,
  ) async {
    final result = await _measure(
      tester,
      const Column(
        children: [
          SizedBox(
            width: 60,
            child: Text(
              'Statement',
              softWrap: false,
              overflow: TextOverflow.clip,
            ),
          ),
          SizedBox(
            width: 60,
            child: Text(
              'Confirmation',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    expect(result['words'], 2);
    expect(result['clipped'], 2);
  });

  testWidgets(
    'an off-screen alternative in a 1px clip does not pollute visible word counts',
    (tester) async {
      final result = await _measure(
        tester,
        const Column(
          children: [
            ClipRect(
              child: SizedBox(
                width: 1,
                height: 1,
                child: OverflowBox(
                  minWidth: 200,
                  maxWidth: 200,
                  minHeight: 24,
                  maxHeight: 24,
                  child: Text('Desktop alternative'),
                ),
              ),
            ),
            Text('Mobile'),
          ],
        ),
      );
      expect(result['words'], 1);
      expect(result['clipped'], 0);
    },
  );
}
