import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/features/customer/screens/customer_splash_screen.dart';
import 'package:hilla_ride/features/customer/widgets/customer_app_entry.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

void main() {
  testWidgets(
    'customer startup holds the splash frame and does not restart it',
    (tester) async {
      var listens = 0;
      final rides = StreamController<Ride?>.broadcast(
        onListen: () => listens++,
      );
      addTearDown(rides.close);

      final host = GlobalKey<_HostState>();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: _Host(key: host, rides: rides.stream),
        ),
      );

      expect(find.byType(StartupSurface), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(listens, 1);

      host.currentState!.rebuild();
      await tester.pump();

      expect(find.byType(StartupSurface), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(listens, 1);
    },
  );
}

class _Host extends StatefulWidget {
  const _Host({super.key, required this.rides});

  final Stream<Ride?> rides;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) {
    return CustomerAppEntry(
      user: const AppUser(
        uid: 'customer',
        phone: '',
        role: UserRole.customer,
        name: 'Customer',
        age: 30,
      ),
      activeRideStream: widget.rides,
    );
  }
}
