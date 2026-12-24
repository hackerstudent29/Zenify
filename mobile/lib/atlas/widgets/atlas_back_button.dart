import 'package:flutter/cupertino.dart';

import '../../design_system/widgets/apple_glass.dart';
import 'atlas_press.dart';

/// Apple-style red back chevron.
class AtlasBackButton extends StatelessWidget {
  const AtlasBackButton({super.key});

  @override
  Widget build(BuildContext context) => AtlasPress(
    scale: 0.88,
    onTap: () => Navigator.of(context).maybePop(),
    child: SizedBox(
      width: 44,
      height: 44,
      child: Center(
        child: SizedBox.square(
          dimension: 38,
          child: AppleGlass(
            borderRadius: BorderRadius.circular(19),
            shadow: false,
            child: Center(
              child: Icon(
                CupertinoIcons.chevron_back,
                size: 18,
                color: LiquidGlassController.instance.headerForeground,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
