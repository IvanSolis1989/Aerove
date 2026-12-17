import 'common/core_capabilities.dart';
import 'core/interface.dart';

export 'common/client_assets.dart';

class ProductResources {
  ProductResources({
    required this.defaultScriptAsset,
    required this.defaultScriptSha256,
    required this.defaultScriptUrl,
    required Set<String> legacyScriptUrls,
    required this.iconAsset,
    this.iconBackgroundColor = 0x00000000,
    Map<String, String> geoAssets = const {},
    this.trustedRootsAsset,
  }) : legacyScriptUrls = Set.unmodifiable(legacyScriptUrls),
       geoAssets = Map.unmodifiable(geoAssets);

  final String defaultScriptAsset;
  final String defaultScriptSha256;
  final String defaultScriptUrl;
  final Set<String> legacyScriptUrls;
  final String iconAsset;
  final int iconBackgroundColor;
  final Map<String, String> geoAssets;
  final String? trustedRootsAsset;
}

class ProductSpec {
  const ProductSpec({
    required this.id,
    required this.displayName,
    required this.expectedCoreId,
    required this.minimumAndroidApi,
    required this.resources,
    required this.releaseFeed,
    required this.releaseTagPrefix,
    required this.releaseAssetPattern,
    required this.changelogPath,
    required this.coreSourceUrl,
    this.beforeDataBootstrap,
  });

  final String id;
  final String displayName;
  final String expectedCoreId;
  final int minimumAndroidApi;
  final ProductResources resources;
  final String releaseFeed;
  final String releaseTagPrefix;
  final String releaseAssetPattern;
  final String changelogPath;
  final String coreSourceUrl;
  final Future<void> Function()? beforeDataBootstrap;

  CoreCapabilities get coreCapabilities =>
      CoreCapabilities.forCore(expectedCoreId);
}

typedef CoreBackendFactory = CoreHandlerInterface Function();

class ClientProduct {
  static ProductSpec? _spec;
  static CoreBackendFactory? _backendFactory;

  static ProductSpec get current =>
      _spec ??
      (throw StateError('Product composition has not been configured'));

  static void configure({
    required ProductSpec product,
    required String backendCoreId,
    required CoreBackendFactory backendFactory,
  }) {
    if (_spec != null) throw StateError('Product is already configured');
    if (product.expectedCoreId != backendCoreId) {
      throw StateError(
        'Product ${product.id} expects ${product.expectedCoreId}, '
        'received $backendCoreId',
      );
    }
    _spec = product;
    _backendFactory = backendFactory;
  }

  static CoreHandlerInterface createBackend() =>
      (_backendFactory ??
      (throw StateError('Core backend is not configured')))();
}

Future<void> runProductDataPrerequisite(ProductSpec product) async {
  await product.beforeDataBootstrap?.call();
}

/// Reads the configured product capability without turning an unconfigured
/// test composition into a crash. A real application configures its product
/// before any page is built.
bool usageLedgerSupported() {
  try {
    return ClientProduct.current.coreCapabilities.usageLedger;
  } on StateError {
    return false;
  }
}
