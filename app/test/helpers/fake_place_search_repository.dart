import 'package:rumbo/features/places/data/place_search_repository.dart';
import 'package:rumbo/features/places/domain/place_search_failure.dart';
import 'package:rumbo/features/places/domain/place_search_result.dart';

/// Searches without the network: answers every query with [results].
///
/// `implements` and not `extends`: it takes only the interface of the real
/// repository (its public members), none of its code or HTTP client.
class FakePlaceSearchRepository implements PlaceSearchRepository {
  /// What every search returns. Tests can change it between searches.
  List<PlaceSearchResult> results = const [];

  /// When set, searches throw it.
  PlaceSearchFailure? failure;

  /// Every query searched, in order.
  final queries = <String>[];

  @override
  Future<List<PlaceSearchResult>> search(String query) async {
    queries.add(query);
    if (failure case final failure?) throw failure;
    return results;
  }
}
