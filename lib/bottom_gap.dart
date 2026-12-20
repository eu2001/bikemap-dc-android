import 'package:flutter/widgets.dart';

/// Space to keep free at the bottom of a sheet or full-screen list: the
/// keyboard when it is open, otherwise the Android navigation bar (the app
/// draws behind it, and `useSafeArea` does not cover the bottom of a sheet).
double bottomGap(BuildContext context) =>
    MediaQuery.viewInsetsOf(context).bottom +
    MediaQuery.paddingOf(context).bottom;
