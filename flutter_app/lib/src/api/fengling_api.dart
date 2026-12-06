import '../models/app_detail.dart';
import '../models/app_item.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../models/contributor.dart';
import '../models/link_target.dart';
import '../models/parsers.dart';
import '../models/user.dart';
import '../models/version_info.dart';
import '../network/api_client.dart';

/// 本批（M1/M3）用到的接口。后续 action 按同样三行式加，不预先写 135 个。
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

  /// 详情：`data` 是对象（不是数组），见 openapi paths/base.yaml app_detail。
  Future<AppDetail> appDetail(int id) =>
      _client.object('app_detail', parseAppDetail, params: {'id': id});

  /// 记录点击并换回真实地址 + 提取码；`data` 是 `{url,password}`。
  Future<LinkTarget> linkClick(int id) =>
      _client.object('link_click', parseLinkTarget, params: {'id': id});

  /// “反馈和谐”匿名提交，成功 `data = null`。
  Future<void> harmReport({
    required String content,
    int appId = 0,
    String appName = '',
    String contact = '',
  }) =>
      _client.none('harm_report', params: {
        'content': content,
        'app_id': appId,
        if (appName.isNotEmpty) 'app_name': appName,
        if (contact.isNotEmpty) 'contact': contact,
      });
}
