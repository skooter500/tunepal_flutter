import 'package:material_ui/material_ui.dart';

/// The Tunepal name over a flute.
class TunepalLogo extends StatelessWidget {
  const TunepalLogo({super.key, this.width = 260});
  final double width;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/logo.png',
    width: width,
    // Its shape, so that nothing moves when it loads
    height: width * 322 / 1000,
    filterQuality: FilterQuality.medium,
    semanticLabel: 'Tunepal',
  );
}
