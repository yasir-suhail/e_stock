
import 'package:e_stock/core/firebaseServices/stock_services.dart';
import 'package:e_stock/core/firebaseServices/transaction_services.dart';
import 'package:e_stock/model/stock_model.dart';
import 'package:e_stock/model/transaction_model.dart';
import 'package:flutter/material.dart';

class UnloadVanViewModel extends ChangeNotifier {
  // Service objects
  final StockServices stockServices = StockServices();
  final TransactionServices transactionServices = TransactionServices();

  // All products that currently have stock in the van
  List<StockModel> allStocks = [];

  // Stores the selected unload quantity for each product.
  // Key = productId, Value = quantity to unload.
  Map<String, int> unloadQuantities = {};

  bool isLoading = false;
  bool isUnloading = false;
  String? errorMessage;

  // 1. Load products that have van stock.
  Future<void> loadVanStocks() async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      final stocks = await stockServices.getStocks();

      // Only show products that have stock in the van.
      allStocks = stocks
          .where((stock) => stock.vanStock > 0)
          .toList();

      // Reset selected quantities when loading the list.
      unloadQuantities.clear();
    } catch (e) {
      errorMessage = 'Failed to load van stock: $e';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  // 2. Select or unselect one product.
  void toggleProduct(StockModel stock) {
    if (unloadQuantities.containsKey(stock.productId)) {
      unloadQuantities.remove(stock.productId);
    } else {
      // Initially select one unit
      unloadQuantities[stock.productId] = 1;
    }

    notifyListeners();
  }

  // 3. Select all products or clear all selections.
  void toggleSelectAll(bool selectAll) {
    if (selectAll) {
      for (final stock in allStocks) {
        if(stock.vanStock>0)
        unloadQuantities[stock.productId] =stock.vanStock;
      }
    } else {
      unloadQuantities.clear();
    }

    notifyListeners();
  }

  // 4. Increase selected unload quantity.
  void increaseQuantity(StockModel stock) {
    final currentQuantity = unloadQuantities[stock.productId] ?? 0;

    if (currentQuantity < stock.vanStock) {
      unloadQuantities[stock.productId] = currentQuantity + 1;
      notifyListeners();
    }
  }

  // 5. Decrease selected unload quantity.
  void decreaseQuantity(StockModel stock) {
    final currentQuantity = unloadQuantities[stock.productId] ?? 0;

    if (currentQuantity > 1) {
      unloadQuantities[stock.productId] = currentQuantity - 1;
    } else {
      // Remove product from selection when quantity reaches zero.
      unloadQuantities.remove(stock.productId);
    }

    notifyListeners();
  }

  // 6. Get selected quantity for a product.
  int getQuantity(String productId) {
    return unloadQuantities[productId] ?? 0;
  }

  // 7. Check whether all products are selected.
  bool get isAllSelected {
    return allStocks.isNotEmpty &&
        allStocks.every(
          (stock) =>
              unloadQuantities[stock.productId] == stock.vanStock,
        );
  }

  // 8. Total quantity available in the van.
  int get totalVanStock {
    return allStocks.fold(
      0,
      (total, stock) => total + stock.vanStock,
    );
  }

  // 9. Total quantity selected for unloading.
  int get totalUnloadQuantity {
    return unloadQuantities.values.fold(
      0,
      (total, quantity) => total + quantity,
    );
  }

  // 10. Unload all selected products.
  Future<bool> unloadSelected() async {
    if (unloadQuantities.isEmpty) {
      errorMessage = 'Please select at least one product.';
      notifyListeners();
      return false;
    }

    isUnloading = true;
    errorMessage = null;
    notifyListeners();

    try {
      // Work with a copy because the original map is screen state.
      final selectedItems = Map<String, int>.from(unloadQuantities);

      for (final entry in selectedItems.entries) {
        final productId = entry.key;
        final quantity = entry.value;

        // Get the latest stock record from Firebase.
        final currentStock =
            await stockServices.getStockByProductId(productId);
        print('Product: ${currentStock?.productName}');
        print('Packaging: ${currentStock?.packaging}');
        print('Product ID: ${currentStock?.productId}');

        if (currentStock == null) {
          throw Exception('Stock record not found for $productId');
        }

        // Make sure the requested quantity is still available.
        if (quantity <= 0 || quantity > currentStock.vanStock) {
          throw Exception(
            'Insufficient van stock for ${currentStock.productName}.',
          );
        }

        // Return quantity from van to factory.
        final updatedStock = StockModel(
          productId: currentStock.productId,
          productName: currentStock.productName,
          packaging: currentStock.packaging,
          factoryStock: currentStock.factoryStock + quantity,
          vanStock: currentStock.vanStock - quantity,
        );

        await stockServices.updateStock(updatedStock);

        // Record the unload transaction.
        final transaction = TransactionModel(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          productId: currentStock.productId,
          productName: currentStock.productName,
          packaging: currentStock.packaging,
          quantity: quantity,
          type: 'Unload Van',
          date: DateTime.now().toString(),
        );

        await transactionServices.addTransaction(transaction);
      }

      // Reload the list after unloading.
      await loadVanStocks();

      return true;
    } catch (e) {
      errorMessage = 'Failed to unload stock: $e';
      return false;
    } finally {
      isUnloading = false;
      notifyListeners();
    }
  }
}
