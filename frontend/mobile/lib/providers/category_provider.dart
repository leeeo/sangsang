import 'package:flutter/material.dart';
import '../core/api_client.dart';
import '../core/app_config.dart';
import '../data/local_store.dart';
import '../models/category.dart';

class CategoryProvider extends ChangeNotifier {
  CategoryProvider({LocalStore? store}) : _storeOverride = store;

  // 가상 장부의 분류는 fetchCategories를 재정의하므로 실제 저장소를 열지 않는다.
  final LocalStore? _storeOverride;

  List<Category> _categories = [];
  bool _isLoading = false;
  int _request = 0;

  List<Category> get categories => _categories;
  bool get isLoading => _isLoading;

  List<Category> get expenseCategories =>
      _categories.where((c) => c.type == 'expense').toList();

  List<Category> get incomeCategories =>
      _categories.where((c) => c.type == 'income').toList();

  String nameById(String id) => _categories
      .firstWhere(
        (c) => c.id == id,
        orElse: () =>
            Category(id: '', name: '분류 미지정', type: '', isSystem: false),
      )
      .displayName;

  /// A backup can add categories while the app-wide cache is already warm.
  Future<void> reloadAfterRestore() {
    _categories = [];
    return fetchCategories();
  }

  Future<void> fetchCategories() async {
    if (_categories.isNotEmpty) return; // 캐시 활용
    final request = ++_request;
    _isLoading = true;
    notifyListeners();
    try {
      final List<dynamic> raw;
      if (AppConfig.isLocal) {
        raw = await (_storeOverride ?? LocalStore.instance).listCategories();
      } else {
        final res = await apiClient.dio.get('/categories/');
        raw = res.data as List;
      }
      if (request == _request) {
        _categories = raw.map((e) => Category.fromJson(e)).toList();
      }
    } finally {
      if (request == _request) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }
}
