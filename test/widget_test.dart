// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fffemotes/app_theme.dart';
import 'package:fffemotes/screens/home_screen.dart';
import 'package:fffemotes/screens/language_selection_screen.dart';
import 'package:fffemotes/screens/onboarding_screen.dart';

import 'package:fffemotes/screens/how_to_use_screen.dart';

void main() {
  testWidgets('HomeScreen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const HomeScreen(),
      ),
    );

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('SYSTEM ONLINE'), findsOneWidget);
  });

  testWidgets('LanguageSelectionScreen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const LanguageSelectionScreen(isInitialLaunch: true),
      ),
    );

    expect(find.byType(LanguageSelectionScreen), findsOneWidget);
    expect(find.text('SELECT LANGUAGE'), findsOneWidget);
    expect(find.text('English'), findsWidgets);
    expect(find.text('हिंदी'), findsOneWidget);
    expect(find.text('ગુજરાતી'), findsOneWidget);
  });

  testWidgets('OnboardingScreen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const OnboardingScreen(),
      ),
    );

    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('CYBER ONBOARDING'), findsOneWidget);
    expect(find.text('SKIP'), findsOneWidget);
  });

  testWidgets('HowToUseScreen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const HowToUseScreen(isFirstTime: true),
      ),
    );

    expect(find.byType(HowToUseScreen), findsOneWidget);
    expect(find.text('HOW TO USE GUIDE'), findsOneWidget);
    expect(find.text('BROWSE & SELECT EMOTES'), findsOneWidget);
    expect(find.text('NEXT STEP'), findsOneWidget);
  });
}
