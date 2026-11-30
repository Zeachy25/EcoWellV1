import 'package:ecowell/shared/widgets/offline_note.dart';
import 'package:ecowell/shared/widgets/underline_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('UnderlineTabs reports the tapped tab', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => UnderlineTabs(
              expand: true,
              tabs: const [
                UnderlineTab('Posts', icon: Icons.chat_bubble_outline),
                UnderlineTab('Photos', icon: Icons.grid_view_rounded),
              ],
              selected: selected,
              onChanged: (i) => setState(() => selected = i),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Posts'), findsOneWidget);
    expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);

    await tester.tap(find.text('Photos'));
    await tester.pump();
    expect(selected, 1);
  });

  testWidgets('OfflineNote shows its message', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: OfflineNote(message: 'You are offline.')),
      ),
    );
    expect(find.text('You are offline.'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off), findsOneWidget);
  });
}
