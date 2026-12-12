import 'package:flutter/material.dart';

/// Root navigator for platform flows that must show UI outside a local [BuildContext].
final GlobalKey<NavigatorState> appRootNavigatorKey = GlobalKey<NavigatorState>();