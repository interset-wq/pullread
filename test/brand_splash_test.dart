import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:pullread/src/ui/brand_splash.dart';

void main() {
  testWidgets('brand splash falls back to the static mark while Lottie loads', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: BrandSplash()));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.textContaining('PullRead'), findsOneWidget);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(Lottie), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('brand splash plays the logo then reveals the app name', (
    tester,
  ) async {
    var completed = 0;
    await tester.pumpWidget(
      MaterialApp(home: BrandSplash(onCompleted: () => completed++)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final lottie = tester.widget<Lottie>(find.byType(Lottie));
    final controller = lottie.controller;
    expect(controller, isNotNull);
    final before = controller!.value;
    FadeTransition nameFade() => tester.widget<FadeTransition>(
      find.descendant(
        of: find.byType(BrandSplash),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(nameFade().opacity.value, 0);

    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.value, greaterThan(before));
    expect(nameFade().opacity.value, 0);
    expect(completed, 0);

    // Finish the logo animation; the wordmark starts hidden.
    await tester.pump(
      BrandSplash.animationDuration - const Duration(milliseconds: 450),
    );
    expect(controller.value, 1.0);
    expect(nameFade().opacity.value, 0);
    expect(completed, 0);

    // Wordmark fades/slides in below the mark, then holds briefly before the
    // startup gate is released.
    // Let the logo controller report completion and start the wordmark ticker.
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(nameFade().opacity.value, lessThan(0.05));
    expect(completed, 0);

    await tester.pump(BrandSplash.nameRevealDuration);
    expect(nameFade().opacity.value, 1.0);
    expect(completed, 0);

    await tester.pump(BrandSplash.nameHoldDuration);
    expect(completed, 1);
    await tester.pump(const Duration(milliseconds: 500));
    expect(completed, 1);
  });

  testWidgets('brand splash wordmark keeps one font outside and inside '
      'MaterialApp', (tester) async {
    await tester.pumpWidget(const BrandSplash(animate: false));
    final outside = tester.widget<Text>(find.textContaining('PullRead')).style;
    await tester.pumpWidget(
      const MaterialApp(home: BrandSplash(animate: false)),
    );
    final inside = tester.widget<Text>(find.textContaining('PullRead')).style;

    expect(outside, isNotNull);
    expect(inside, isNotNull);
    expect(outside!.inherit, isFalse);
    expect(inside!.inherit, isFalse);
    expect(outside.fontFamily, isNotNull);
    expect(outside.fontFamily, isNot('monospace'));
    expect(outside.fontFamily, inside.fontFamily);
  });

  testWidgets('brand splash animation duration matches bundled Lottie', (
    tester,
  ) async {
    final raw = await rootBundle.loadString('assets/lottie/splash.json');
    final json = jsonDecode(raw) as Map<String, Object?>;
    final fps = (json['fr'] as num).toDouble();
    final frames =
        (json['op'] as num).toDouble() - (json['ip'] as num).toDouble();
    final durationMs = (frames / fps * 1000).round();
    expect(durationMs, BrandSplash.animationDuration.inMilliseconds);
    expect(
      BrandSplash.totalDuration,
      BrandSplash.animationDuration +
          BrandSplash.nameRevealDuration +
          BrandSplash.nameHoldDuration,
    );
  });

  testWidgets('brand splash keeps the static mark and name when animations '
      'are off', (tester) async {
    final data = MediaQueryData(disableAnimations: true);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(data: data, child: const BrandSplash()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.byType(Lottie), findsNothing);
    expect(find.textContaining('PullRead'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BrandSplash),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
  });

  testWidgets('brand splash can opt out of the entrance animation', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: BrandSplash(animate: false)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.byType(Lottie), findsNothing);
    expect(find.textContaining('PullRead'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BrandSplash),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
  });
}
