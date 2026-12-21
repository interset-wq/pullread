import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:pullread/src/ui/brand_splash.dart';

void main() {
  testWidgets('brand splash falls back to the static mark while Lottie loads', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: BrandSplash()));
    expect(find.byType(SvgPicture), findsOneWidget);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(Lottie), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('brand splash keeps the static mark when animations are off', (
    tester,
  ) async {
    final data = MediaQueryData(disableAnimations: true);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(data: data, child: const BrandSplash()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.byType(Lottie), findsNothing);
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
  });
}
