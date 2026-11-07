import '../data/local/daos/budget_repository.dart';
import '../data/local/daos/transaction_repository.dart';
import '../ui/utils/currency.dart';

/// Web has no Android home-screen widgets to push to, and `package:home_widget`
/// itself imports `dart:io` (so even an unused import of it would break
/// `flutter build web`) - see home_widget_service_io.dart for the real
/// implementation this stands in for on web, selected via
/// home_widget_service.dart's conditional export.
class HomeWidgetService {
  const HomeWidgetService();

  void listenForLaunches(void Function(Uri uri) onUri) {}

  Future<void> sync({
    required TransactionRepository transactionRepository,
    required BudgetRepository budgetRepository,
    Currency currency = defaultCurrency,
  }) async {}
}
