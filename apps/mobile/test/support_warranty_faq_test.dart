import 'package:enertech_customer/screens/faq_article_screen.dart';
import 'package:enertech_customer/screens/support_screen.dart';
import 'package:enertech_customer/screens/warranty_amc_screen.dart';
import 'package:enertech_customer/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'SupportScreen renders Warranty & AMC card and FAQs below Service resources',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SupportScreen(
              appContent: Future.value({
                'contacts': {
                  'support_phone': '+91 90000 00000',
                  'support_email': 'support@enertechups.test',
                },
              }),
              knowledge: Future.value([
                {
                  'id': 'faq-1',
                  'slug': 'ups-battery-care',
                  'title': 'How to maintain UPS batteries?',
                  'category': 'Maintenance',
                  'answer': '# Battery care\n- Keep terminals clean and **dry**.\nMore info: https://enertechups.com/support-guide',
                  'image_urls': <String>[],
                  'video_urls': ['https://youtu.be/example123'],
                },
              ]),
              onNavigate: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Warranty & AMC'),
        200,
        scrollable: listScroll,
      );
      expect(find.text('Warranty & AMC'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Service resources'),
        200,
        scrollable: listScroll,
      );
      await tester.scrollUntilVisible(
        find.text('How to maintain UPS batteries?'),
        200,
        scrollable: listScroll,
      );
      final serviceResourcesPos = tester.getTopLeft(
        find.text('Service resources'),
      );
      final faqsPos = tester.getTopLeft(find.text('FAQs'));
      expect(faqsPos.dy, greaterThan(serviceResourcesPos.dy));

      await tester.tap(find.text('How to maintain UPS batteries?'));
      await tester.pumpAndSettle();
      expect(find.byType(FaqArticleScreen), findsOneWidget);
      expect(find.text('Open video'), findsOneWidget);
      expect(find.text('youtu.be'), findsOneWidget);
    },
  );

  testWidgets('FaqArticleScreen hides blank answer box for media-only FAQ', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const FaqArticleScreen(
          article: {
            'title': 'Back Panel Sticker',
            'category': 'General',
            'answer': '',
            'image_urls': <String>[],
            'video_urls': ['https://youtu.be/demo'],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Back Panel Sticker'), findsOneWidget);
    expect(find.text('Open video'), findsOneWidget);
    expect(find.byType(Card), findsOneWidget);
  });

  testWidgets('WarrantyAmcScreen opens Register warranty and AMC forms', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const WarrantyAmcScreen()),
    );

    expect(find.text('Register warranty'), findsOneWidget);
    expect(find.text('Request an AMC'), findsOneWidget);

    await tester.tap(find.text('Register warranty'));
    await tester.pumpAndSettle();
    expect(find.text('Full name *'), findsOneWidget);
    expect(find.text('Email *'), findsOneWidget);
    expect(find.text('Phone number *'), findsOneWidget);
    expect(find.text('Product type *'), findsOneWidget);
    expect(find.text('Model / product name *'), findsOneWidget);
    expect(find.text('Serial number *'), findsOneWidget);
    expect(find.text('Date of purchase *'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Product photo *'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Product photo *'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('accept the warranty terms'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('accept the warranty terms'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Request an AMC'));
    await tester.tap(find.text('Request an AMC'));
    await tester.pumpAndSettle();
    expect(find.text('Serial number *'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Installed at (address) *'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Installed at (address) *'), findsOneWidget);
    expect(find.text('Date of purchase *'), findsOneWidget);
    expect(find.text('Full name *'), findsOneWidget);
    expect(find.text('Model / product name *'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('contact me about this AMC request'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('contact me about this AMC request'),
      findsOneWidget,
    );
  });

  testWidgets('Warranty form adapts to phone, landscape and tablet sizes', (
    tester,
  ) async {
    final view = tester.view;
    addTearDown(() {
      view.resetPhysicalSize();
      view.resetDevicePixelRatio();
    });

    final layouts = [
      (const Size(375, 667), 1.0),
      (const Size(812, 375), 1.0),
      (const Size(1024, 768), 1.5),
    ];
    for (final (size, textScale) in layouts) {
      view.physicalSize = size;
      view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: const WarrantyAmcScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Register warranty').first);
      await tester.pumpAndSettle();
      final formList = find.byType(ListView).last;
      for (var i = 0; i < 6; i++) {
        await tester.drag(formList, const Offset(0, -280));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Warranty form layout at $size with text scale $textScale',
        );
      }
      expect(find.byType(Form), findsOneWidget);
    }
  });
}
