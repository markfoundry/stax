import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import 'database_providers.dart';

/// The Add screen's "Frequent" categories for one [TransactionType]. Lives
/// only while Add is open, and re-ranks as transactions are saved.
final frequentCategoriesProvider = StreamProvider.autoDispose
    .family<List<Category>, TransactionType>(
      (ref, type) => ref
          .watch(categoryRepositoryProvider)
          .watchFrequentCategories(type, now: DateTime.now()),
    );
