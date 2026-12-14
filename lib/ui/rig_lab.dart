import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'rig_chibi.dart';
import 'strings.dart';

/// Preview of the jointed chibis: they look at your finger, blink, talk,
/// show emotions and react to where you touch them.
class RigLab extends StatefulWidget {
  const RigLab({super.key});
  @override
  State<RigLab> createState() => _RigLabState();
}

class _RigLabState extends State<RigLab> {
  final _an = RigController();
  final _minh = RigController();

  @override
  void dispose() {
    _an.dispose();
    _minh.dispose();
    super.dispose();
  }

  void _both(void Function(RigController c) f) {
    f(_an);
    f(_minh);
  }

  @override
  Widget build(BuildContext context) {
    final emotion = _an.emotion;
    return PointerFocus(
      builder: (context, point) => Frame(
        title: 'Living chibi (preview)',
        localizeTitle: true,
        children: [
          Panel(
            tone: CandyTone.lavender,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    RigChibi(
                      longHair: false,
                      size: 150,
                      controller: _an,
                      lookAt: point,
                      fallback: Chibi.of(const {'hair': 0}, full: true),
                    ),
                    RigChibi(
                      longHair: true,
                      size: 150,
                      controller: _minh,
                      lookAt: point,
                      fallback: Chibi.of(const {'hair': 2}, full: true),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  context.miyoriLabel(
                    'Tap a head, a cheek or a tummy. They watch your finger.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const Section('Feelings', localize: true),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in RigEmotion.values)
                ChoiceChip(
                  label: Text(e.name),
                  selected: emotion == e,
                  onSelected: (_) =>
                      setState(() => _both((c) => c.emotion = e)),
                ),
            ],
          ),
          const Section('Moves', localize: true),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in RigAction.values)
                OutlinedButton(
                  onPressed: () => _both((c) => c.play(a)),
                  child: Text(a.name),
                ),
              FilterChip(
                label: const LocalizedText('Talk'),
                selected: _an.talking,
                onSelected: (on) =>
                    setState(() => _both((c) => c.talking = on)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
