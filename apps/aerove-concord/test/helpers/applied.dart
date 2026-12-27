import 'package:aerove_concord/common/recipe.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/state.dart';

const ApplyKey appliedKey = (
  digest: 'd',
  recipe: Recipe(source: 'profile.yaml'),
  tailscaleInbound: TailscaleInbound(),
  host: <String, Object?>{},
  options: CoreOptions(testUrl: 'https://a.test'),
);
