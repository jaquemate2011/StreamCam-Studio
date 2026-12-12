import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

/// Servicio oficial de suscripción anual (USD 25/año) conectado a
/// Google Play Billing (Android) y StoreKit (iOS/iPhone).
class SubscriptionService {
  static const String proYearlyProductId = 'streamcam_pro_yearly';

  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  bool storeAvailable = false;
  bool isPro = false;
  String priceLabel = 'USD 25/año';
  ProductDetails? _yearlyProduct;

  final void Function(bool isPro, String? statusMessage) onProChanged;

  SubscriptionService({required this.onProChanged});

  Future<void> initialize() async {
    try {
      storeAvailable = await _iap.isAvailable();
      if (!storeAvailable) return;

      _subscription = _iap.purchaseStream.listen(
        _handlePurchaseUpdates,
        onError: (Object err) {
          debugPrint('[IAP] Error en stream de compras: $err');
        },
      );

      final response = await _iap.queryProductDetails({proYearlyProductId});
      if (response.productDetails.isNotEmpty) {
        _yearlyProduct = response.productDetails.first;
        priceLabel = '${_yearlyProduct!.price}/año';
      }

      // Restaurar suscripciones activas automáticamente al abrir la app
      await _iap.restorePurchases();
    } catch (e) {
      debugPrint('[IAP] Inicialización omitida en entorno local: $e');
    }
  }

  Future<String?> buyYearlyPro() async {
    if (!storeAvailable) {
      return 'La tienda (Google Play / App Store) no está disponible en este dispositivo.';
    }
    if (_yearlyProduct == null) {
      final response = await _iap.queryProductDetails({proYearlyProductId});
      if (response.productDetails.isNotEmpty) {
        _yearlyProduct = response.productDetails.first;
        priceLabel = '${_yearlyProduct!.price}/año';
      }
    }
    final product = _yearlyProduct;
    if (product == null) {
      return 'El plan Pro (streamcam_pro_yearly) estará activo en cuanto se publique la ficha en Google Play Console.';
    }

    final param = PurchaseParam(productDetails: product);
    await _iap.buyNonConsumable(purchaseParam: param);
    return null;
  }

  Future<void> restore() async {
    if (!storeAvailable) return;
    await _iap.restorePurchases();
  }

  Future<void> _handlePurchaseUpdates(
      List<PurchaseDetails> purchaseDetailsList) async {
    for (final details in purchaseDetailsList) {
      if (details.productID != proYearlyProductId) continue;

      if (details.status == PurchaseStatus.purchased ||
          details.status == PurchaseStatus.restored) {
        isPro = true;
        onProChanged(
          true,
          '¡StreamCam Studio Pro activo! Publicidad y marca de agua eliminadas.',
        );
      } else if (details.status == PurchaseStatus.error) {
        onProChanged(isPro, details.error?.message ?? 'No se pudo completar la compra.');
      }

      if (details.pendingCompletePurchase) {
        await _iap.completePurchase(details);
      }
    }
  }

  void dispose() {
    _subscription?.cancel();
  }
}
