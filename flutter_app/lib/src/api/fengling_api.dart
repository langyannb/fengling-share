import '../models/app_item.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../models/contributor.dart';
import '../models/parsers.dart';
import '../models/user.dart';
import '../models/version_info.dart';
import '../network/api_client.dart';

/// 本批（M1）用到的只读接口。后续 action 按同样三行式加，不预先写 135 个。
class FenglingApi {
  const FenglingApi(this._client);

  final ApiClient _client;

  Future<List<Category>> categories() =>
      _client.list('categories', parseCategory);

  Future<List<AppItem>> apps({Map<String, Object?>? params}) =>
      _client.list('apps', parseAppItem, params: params);

  Future<List<Banner>> banners() => _client.list('banners', parseBanner);

  Future<List<Contributor>> contributors() =>
      _client.list('contributors', parseContributor);

  Future<VersionInfo> version() => _client.object('version', parseVersionInfo);

  Future<User> me() => _client.object('user_me', parseUser);
}
