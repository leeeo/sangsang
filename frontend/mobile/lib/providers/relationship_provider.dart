import 'package:flutter/material.dart';
import '../core/api_client.dart';
import '../core/app_config.dart';
import '../data/local_store.dart';
import '../models/relationship.dart';

class RelationshipProvider extends ChangeNotifier {
  RelationshipProvider({LocalStore? store})
    : _store = store ?? LocalStore.instance;

  final LocalStore _store;

  List<Relationship> _items = [];
  bool _isLoading = false;
  String? _error;

  List<Relationship> get items => _items;
  bool get isLoading => _isLoading;
  String? get error => _error;

  Future<void> fetchRelationships() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final List<dynamic> raw;
      if (AppConfig.isLocal) {
        raw = await _store.listRelationships(limit: -1);
      } else {
        raw = [];
        const pageSize = 100;
        for (var skip = 0; ; skip += pageSize) {
          final res = await apiClient.dio.get(
            '/relationships/',
            queryParameters: {'limit': pageSize, 'skip': skip},
          );
          final page = res.data as List;
          raw.addAll(page);
          if (page.length < pageSize) break;
        }
      }
      _items = raw.map((e) => Relationship.fromJson(e)).toList();
    } catch (_) {
      _error = '관계 목록을 불러오는데 실패했습니다';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createRelationship({
    required String counterpartyName,
    String? relationshipType,
    String? notes,
  }) async {
    try {
      final Map<String, dynamic> raw;
      if (AppConfig.isLocal) {
        raw = await _store.createRelationship(
          counterpartyName: counterpartyName,
          relationshipType: relationshipType,
          notes: notes,
        );
      } else {
        final res = await apiClient.dio.post('/relationships/', data: {
          'counterparty_name': counterpartyName,
          if (relationshipType != null && relationshipType.isNotEmpty)
            'relationship_type': relationshipType,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        });
        raw = res.data;
      }
      _items.insert(0, Relationship.fromJson(raw));
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateRelationship(String id, {String? relationshipType, String? notes}) async {
    try {
      final Map<String, dynamic> raw;
      if (AppConfig.isLocal) {
        raw = await _store.updateRelationship(
          id,
          relationshipType: relationshipType,
          notes: notes,
        );
      } else {
        final res = await apiClient.dio.patch('/relationships/$id', data: {
          'relationship_type': relationshipType,
          'notes': notes,
        });
        raw = res.data;
      }
      final updated = Relationship.fromJson(raw);
      final idx = _items.indexWhere((r) => r.id == id);
      if (idx != -1) {
        _items[idx] = updated;
        notifyListeners();
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
