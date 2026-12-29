import 'package:material_ui/material_ui.dart';

import '../core/cloud_love.dart';

/// The painting that stands for each Love Ping.
const _paintings = {
  LoveSignal.hug: 'chibi-an-teddy',
  LoveSignal.kiss: 'chibi-an-default-blow-kiss-2',
  LoveSignal.miss: 'chibi-minh-letter',
  LoveSignal.thinking: 'chibi-minh-tincan',
  LoveSignal.love: 'chibi-minh-heart-1',
  LoveSignal.morning: 'chibi-an-morning',
  LoveSignal.night: 'chibi-minh-sleepy',
  LoveSignal.proud: 'chibi-an-cheer-1',
  LoveSignal.call: 'chibi-an-tincan',
  LoveSignal.coming: 'pet/pet-heart',
};

String loveSignalPainting(LoveSignal signal) =>
    'assets/illustrations/keobong/${_paintings[signal]}.webp';

/// A Love Ping as a small painting; its sign when the picture cannot be read.
class LoveSignalArt extends StatelessWidget {
  const LoveSignalArt(this.signal, {super.key, this.size = 64});
  final LoveSignal signal;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: Image.asset(
        loveSignalPainting(signal),
        cacheHeight: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Center(
          child: Text(signal.symbol, style: TextStyle(fontSize: size * .42)),
        ),
      ),
    ),
  );
}
