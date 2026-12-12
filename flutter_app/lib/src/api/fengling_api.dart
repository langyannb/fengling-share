import 'dart:io';

import '../models/app_detail.dart';
import '../models/app_item.dart';
import '../models/auth.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../models/comment.dart';
import '../models/contributor.dart';
import '../models/link_target.dart';
import '../models/lottery.dart';
import '../models/notification.dart';
import '../models/parsers.dart';
import '../models/pm.dart';
import '../models/points.dart';
import '../models/rewards.dart';
import '../models/social.dart';
import '../models/user.dart';
import '../models/version_info.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';
import '../network/json_convert.dart';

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
  }) => _client.none(
    'harm_report',
    params: {
      'content': content,
      'app_id': appId,
      if (appName.isNotEmpty) 'app_name': appName,
      if (contact.isNotEmpty) 'contact': contact,
    },
  );

  // ---------------- 软件评论（公开读 / 登录写） ----------------

  /// 评论分页（公开）：`data = {list, total, avg_rating, my_comment}`。
  Future<AppCommentPage> comments({
    required int appId,
    int page = 1,
    int pageSize = 20,
  }) => _client.object(
    'comments',
    parseAppCommentPage,
    params: {'app_id': appId, 'page': page, 'page_size': pageSize},
  );

  /// 发表/更新自己的评论（UPSERT）；返回该评论 id。rating 为空表示不评分。
  Future<int> commentAdd({
    required int appId,
    required String content,
    int? rating,
  }) async {
    final data = await _client.call(
      'comment_add',
      params: {
        'app_id': appId,
        'content': content,
        if (rating != null) 'rating': rating,
      },
    );
    return JsonConvert.intOr(JsonConvert.asMap(data)?['id']);
  }

  /// 删除自己的评论（软删除；管理员也能删，权限由服务端判断）。
  Future<void> commentDelete(int id) =>
      _client.none('comment_delete', params: {'id': id});

  // ---------------- 认证账号（M3b） ----------------

  /// 账号/邮箱 + 密码登录。
  Future<AuthResult> login({
    required String username,
    required String password,
  }) async {
    final result = await _client.object(
      'login',
      parseAuthResult,
      params: {'username': username, 'password': password},
    );
    if (result.token.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '登录响应缺少 token',
      );
    }
    return result;
  }

  /// 图形验证码；image 为 `data:image/png;base64,...`。
  Future<Captcha> captcha() => _client.object('captcha', parseCaptcha);

  /// 发送邮箱验证码（注册 / 找回密码），必须带图形验证码。
  Future<void> sendCode({
    required String email,
    required String captchaToken,
    required String captchaCode,
    String purpose = 'register',
  }) => _client.none(
    'send_code',
    params: {
      'email': email,
      'purpose': purpose,
      'captcha_token': captchaToken,
      'captcha_code': captchaCode,
    },
  );

  /// 邮箱验证码注册（注册即登录）。
  Future<AuthResult> register({
    required String username,
    required String password,
    required String email,
    required String code,
    String nickname = '',
    String inviteCode = '',
  }) async {
    final result = await _client.object(
      'register',
      parseAuthResult,
      params: {
        'username': username,
        'password': password,
        'email': email,
        'code': code,
        if (nickname.trim().isNotEmpty) 'nickname': nickname.trim(),
        if (inviteCode.trim().isNotEmpty) 'invite_code': inviteCode.trim(),
      },
    );
    if (result.token.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '注册响应缺少 token',
      );
    }
    return result;
  }

  /// 给当前账号发送邮箱验证码（登录态）。
  Future<void> emailVerifySend({
    required String captchaToken,
    required String captchaCode,
    String email = '',
  }) => _client.none(
    'email_verify_send',
    params: {
      if (email.trim().isNotEmpty) 'email': email.trim(),
      'captcha_token': captchaToken,
      'captcha_code': captchaCode,
    },
  );

  /// 提交邮箱验证码，绑定/验证邮箱。
  Future<User> emailVerify({required String email, required String code}) =>
      _client.object(
        'email_verify',
        parseWrappedUser,
        params: {'email': email, 'code': code},
      );

  /// 只更新显式提交的字段；返回更新后的 User。
  Future<User> updateUser({String? nickname, String? bio, String? avatar}) =>
      _client.object(
        'user_update',
        parseUser,
        params: _updateParams(nickname: nickname, bio: bio, avatar: avatar),
      );

  /// 上传头像（multipart，字段名 `file`）；返回新头像 URL。
  Future<String> uploadAvatar(File file) async {
    final data = await _client.upload('user_avatar', file: file);
    final map = data is Map ? data : const <String, Object?>{};
    final url = map['url']?.toString() ?? '';
    if (url.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '头像上传响应缺少 url',
      );
    }
    return url;
  }

  /// 邮箱验证码找回密码（无需登录）：先 `sendCode(purpose: 'reset')`。
  /// 成功后服务端删掉该用户全部会话（所有设备重新登录），data 为 null。
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) => _client.none(
    'reset_password',
    params: {
      'email': email.trim(),
      'code': code.trim(),
      'new_password': newPassword,
    },
  );

  /// 修改密码（校验原密码）；成功 data 为 null。
  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) => _client.none(
    'user_password',
    params: {'old_password': oldPassword, 'new_password': newPassword},
  );

  /// 退出登录。契约要求 token 放 body/query，Authorization 头对这个接口无效。
  Future<void> logout(String token) =>
      _client.none('logout', params: {'token': token});
  Future<NoticeConfig> notice() =>
      _client.object('notice_get', parseNoticeConfig);

  Future<AboutConfig> aboutConfig() =>
      _client.object('about_config_get', parseAboutConfig);

  // ---------------- 群组 / 群消息（M3c） ----------------

  /// 群列表；`data = {list}`，没有分页。游客未读为 0。
  Future<List<SocialGroup>> socialGroups() async {
    final data = await _client.call('social_groups');
    final list = JsonConvert.asMap(data)?['list'];
    if (list is! List) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '响应 data.list 不是数组',
      );
    }
    return [
      for (final item in list)
        parseSocialGroup(JsonConvert.asMap(item) ?? const {}),
    ];
  }

  /// 单个群详情；`data = {group, notice, admins}`。
  Future<SocialGroup> socialGroup(int id) => _client.object(
    'social_group',
    (json) => parseSocialGroup(JsonConvert.asMap(json['group']) ?? const {}),
    params: {'id': id},
  );

  /// 群消息游标分页：`before_id` 更早、`after_id` 更新、`around_id` 前后各半，
  /// 都不传就是最新 limit 条（按 id ASC 返回）。
  Future<SocialMessagesPage> socialMessages({
    required int groupId,
    int beforeId = 0,
    int afterId = 0,
    int aroundId = 0,
    int limit = 30,
  }) => _client.object(
    'social_messages',
    parseSocialMessagesPage,
    params: {
      'group_id': groupId,
      if (beforeId > 0) 'before_id': beforeId,
      if (afterId > 0) 'after_id': afterId,
      if (aroundId > 0) 'around_id': aroundId,
      'limit': limit,
    },
  );

  /// 标记群已读；`last_id <= 0` 时服务端取该群最新消息 id。只前进不回退。
  Future<int> socialRead({required int groupId, int lastId = 0}) async {
    final data = await _client.call(
      'social_read',
      params: {'group_id': groupId, 'last_id': lastId},
    );
    return JsonConvert.intOr(JsonConvert.asMap(data)?['last_read_id']);
  }

  /// 发群消息。`client_msg_id` 让服务端幂等，重试不会重复入库。
  Future<SentMessage> socialSend({
    required int groupId,
    required String clientMsgId,
    String content = '',
    String image = '',
    int imageW = 0,
    int imageH = 0,
  }) => _client.object(
    'social_send',
    parseSentMessage,
    params: {
      'group_id': groupId,
      'client_msg_id': clientMsgId,
      if (content.isNotEmpty) 'content': content,
      if (image.isNotEmpty) 'image': image,
      if (image.isNotEmpty) 'image_w': imageW,
      if (image.isNotEmpty) 'image_h': imageH,
    },
  );

  /// 撤回自己 5 分钟内的消息（管理员不受限）。
  Future<void> socialRecall(int id) =>
      _client.none('social_recall', params: {'id': id});

  /// 上传群聊图片（multipart，字段名 `file`），返回原图尺寸与地址。
  Future<UploadedImage> socialImageUpload(File file) async {
    final data = await _client.upload('social_image_upload', file: file);
    final map = JsonConvert.asMap(data);
    if (map == null) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '图片上传响应不是对象',
      );
    }
    final image = parseUploadedImage(map);
    if (image.url.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '图片上传响应缺少 url',
      );
    }
    return image;
  }

  /// 群成员分页（游客也能看）；`role` 是群角色，全站角色在 `global_role`。
  Future<SocialGroupMembersPage> socialGroupMembers({
    required int groupId,
    int page = 1,
    int pageSize = 30,
    String keyword = '',
  }) => _client.object(
    'social_group_members',
    parseSocialGroupMembersPage,
    params: {
      'group_id': groupId,
      'page': page,
      'page_size': pageSize,
      if (keyword.trim().isNotEmpty) 'keyword': keyword.trim(),
    },
  );

  /// 群相册分页：未撤回且有图的群消息，id DESC。
  Future<GroupImagesPage> socialGroupImages({
    required int groupId,
    int page = 1,
    int pageSize = 30,
  }) => _client.object(
    'social_group_images',
    parseGroupImagesPage,
    params: {'group_id': groupId, 'page': page, 'page_size': pageSize},
  );

  /// 加入群聊（幂等）；返回最新成员数。
  Future<int> socialGroupJoin(int groupId) async {
    final data = await _client.call(
      'social_group_join',
      params: {'group_id': groupId},
    );
    return JsonConvert.intOr(JsonConvert.asMap(data)?['member_count']);
  }

  /// 退出群聊；返回最新成员数。
  Future<int> socialGroupLeave(int groupId) async {
    final data = await _client.call(
      'social_group_leave',
      params: {'group_id': groupId},
    );
    return JsonConvert.intOr(JsonConvert.asMap(data)?['member_count']);
  }

  /// 群公告（仅全站管理员）；<=500 字。
  Future<void> socialGroupNoticeSet({
    required int groupId,
    required String notice,
  }) => _client.none(
    'social_group_notice_set',
    params: {'group_id': groupId, 'notice': notice},
  );

  /// 群全体禁言开关（仅全站管理员）；返回服务端确认后的状态。
  Future<bool> socialGroupAllMuteSet({
    required int groupId,
    required bool muted,
  }) async {
    final data = await _client.call(
      'social_group_allmute_set',
      params: {'group_id': groupId, 'muted': muted ? 1 : 0},
    );
    return JsonConvert.intOr(JsonConvert.asMap(data)?['all_muted']) == 1;
  }

  /// 当前用户的群消息免打扰开关。
  Future<void> socialMuteSet({required int groupId, required bool muted}) =>
      _client.none(
        'social_mute_set',
        params: {'group_id': groupId, 'muted': muted ? 1 : 0},
      );

  /// 群内禁言（仅全站管理员）。minutes=0 为永久；返回「剩余时间」文案。
  Future<String> adminUserMute({
    required int userId,
    required int groupId,
    int minutes = 60,
    String reason = '',
  }) async {
    final data = await _client.call(
      'admin_user_mute',
      params: {
        'user_id': userId,
        'group_id': groupId,
        'minutes': minutes,
        if (reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return JsonConvert.asString(JsonConvert.asMap(data)?['left_text']);
  }

  /// 解除群内禁言（仅全站管理员）。
  Future<void> adminUserUnmute({required int userId, required int groupId}) =>
      _client.none(
        'admin_user_unmute',
        params: {'user_id': userId, 'group_id': groupId},
      );

  /// 移除群成员（仅全站管理员；后台接口，不写系统消息）。
  Future<void> adminGroupMemberRemove({
    required int groupId,
    required int userId,
  }) => _client.none(
    'admin_group_member_remove',
    params: {'group_id': groupId, 'user_id': userId},
  );

  /// 视频开关与大小上限（公开）。
  Future<VideoConfig> videoConfig() =>
      _client.object('video_config', parseVideoConfig);

  /// 上传群聊视频（multipart，字段名 `file`），返回地址与尺寸/时长。
  Future<UploadedVideo> socialVideoUpload(File file) async {
    final data = await _client.upload('social_video_upload', file: file);
    final map = JsonConvert.asMap(data);
    if (map == null) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '视频上传响应不是对象',
      );
    }
    final video = parseUploadedVideo(map);
    if (video.url.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '视频上传响应缺少 url',
      );
    }
    return video;
  }

  // ---------------- 私聊（M3d-1） ----------------

  /// 私聊会话列表：对方信息 + 最新一条 + 每会话未读，以及全部会话未读总数。
  ///
  /// 第一页不带分页参数（与旧客户端一致，GET）；服务端支持分页时第 2 页起带
  /// `page`/`page_size`，不支持时返回重复数据，列表按 conv_id 去重后停止翻页。
  Future<PmConversationPage> pmConversations({
    int page = 1,
    int pageSize = 30,
  }) => _client.object(
    'pm_conversations',
    parsePmConversationPage,
    params: {if (page > 1) 'page': page, if (page > 1) 'page_size': pageSize},
  );

  /// 私聊消息：`conv_id` / `user_id` 二选一；`before_id` 取更早一页。
  /// 返回按 id 正序；首次私聊（conv_id = 0）会在响应里补回真实 conv_id。
  Future<PmMessagesPage> pmMessages({
    int convId = 0,
    int userId = 0,
    int beforeId = 0,
    int limit = 30,
  }) => _client.object(
    'pm_messages',
    parsePmMessagesPage,
    params: {
      if (convId > 0) 'conv_id': convId,
      if (convId <= 0 && userId > 0) 'user_id': userId,
      if (beforeId > 0) 'before_id': beforeId,
      'limit': limit,
    },
  );

  /// 标记私聊会话已读；`lastId <= 0` 时服务端取最新一条。只前进不回退。
  Future<void> pmRead({required int convId, int lastId = 0}) => _client.none(
    'pm_read',
    params: {'conv_id': convId, if (lastId > 0) 'last_id': lastId},
  );

  /// 撤回私聊消息（普通用户只能撤自己 5 分钟内的）。
  Future<void> pmRecall(int id) =>
      _client.none('pm_recall', params: {'id': id});

  // ---------------- 通知 / 抽奖（M3d-2） ----------------

  /// 我的通知分页；`unread` 始终是全站未读总数。
  Future<NotificationPage> notifications({
    int page = 1,
    int pageSize = 20,
    bool unreadOnly = false,
  }) => _client.object(
    'notifications',
    parseNotificationPage,
    params: {
      'page': page,
      'page_size': pageSize,
      if (unreadOnly) 'unread_only': 1,
    },
  );

  /// 标记已读：`all=true` 清空全部，否则按 [id]；返回剩余未读数。
  Future<int> notificationRead({int id = 0, bool all = false}) async {
    final data = await _client.call(
      'notification_read',
      params: all ? {'all': 1} : {'id': id},
    );
    return JsonConvert.intOr(JsonConvert.asMap(data)?['unread']);
  }

  /// 删除一条通知（不存在也返回成功）。
  Future<void> notificationDelete(int id) =>
      _client.none('notification_delete', params: {'id': id});

  /// 抽奖页全量信息（剩余次数、开关、时段、奖项）。
  Future<LotteryInfo> lotteryInfo() =>
      _client.object('lottery_info', parseLotteryInfo);

  /// 抽一次奖。没有参数也必须 POST，不能走 GET。
  Future<LotteryResult> lotteryDraw() =>
      _client.object('lottery_draw', parseLotteryResult, forcePost: true);

  /// 我的中奖记录（id DESC）。
  Future<LotteryRecordPage> lotteryRecords({int page = 1, int pageSize = 20}) =>
      _client.object(
        'lottery_records',
        parseLotteryRecordPage,
        params: {'page': page, 'page_size': pageSize},
      );

  // ---------------- 积分中心（REST /api/points） ----------------

  /// 当前余额、今日积分、签到状态与连续天数。
  Future<PointsSummary> pointsSummary() async {
    final data = await _client.getPath('/api/points');
    return parsePointsSummary(_pointsMap(data));
  }

  /// 签到；重复签到由服务端返回 code=1「今天已经签到过了」。
  Future<PointsCheckin> pointsCheckin() async {
    final data = await _client.postPath('/api/points/checkin');
    return parsePointsCheckin(_pointsMap(data));
  }

  /// 积分明细分页（`page` / `pageSize`）。
  Future<PointsLogPage> pointsLogs({int page = 1, int pageSize = 20}) async {
    final data = await _client.getPath(
      '/api/points/logs',
      query: {'page': page, 'pageSize': pageSize},
    );
    return parsePointsLogPage(_pointsMap(data));
  }

  /// 积分商品（兑换次数 / 充值包）。
  Future<List<PointsProduct>> pointsProducts() async {
    final data = await _client.getPath('/api/products');
    return parsePointsProducts(_pointsMap(data));
  }

  /// 兑换抽奖次数；积分不足由服务端返回 code=1。
  Future<void> pointsExchange(int productId) => _client.postPath(
    '/api/exchange',
    body: {'product_id': productId},
  );

  /// 创建充值订单，返回服务端签好的支付表单参数。
  Future<PayOrder> pointsCreateOrder({
    int? productId,
    int? amountCents,
    required String payType,
  }) async {
    final data = await _client.postPath(
      '/api/orders',
      body: {
        if (productId != null) 'product_id': productId,
        if (amountCents != null) 'amount_cents': amountCents,
        'pay_type': payType,
      },
    );
    return parsePayOrder(_pointsMap(data));
  }

  /// 订单状态：pending / paid。
  Future<PointsOrder> pointsOrder(String orderNo) async {
    final data = await _client.getPath(
      '/api/orders/${Uri.encodeComponent(orderNo)}',
    );
    return parsePointsOrder(_pointsMap(data));
  }

  /// 我的订单分页。
  Future<PointsOrderPage> pointsOrders({
    int page = 1,
    int pageSize = 20,
  }) async {
    final data = await _client.getPath(
      '/api/orders',
      query: {'page': page, 'pageSize': pageSize},
    );
    return parsePointsOrderPage(_pointsMap(data));
  }

  Future<InviteInfo> inviteInfo() async {
    final data = await _client.getPath('/api/invite');
    return parseInviteInfo(_pointsMap(data));
  }

  Future<InviteBindResult> inviteBind(String code) async {
    final data = await _client.postPath(
      '/api/invite/bind',
      body: {'code': code.trim()},
    );
    return parseInviteBindResult(_pointsMap(data));
  }

  Future<TasksData> tasks() async {
    final data = await _client.getPath('/api/tasks');
    return parseTasksData(_pointsMap(data));
  }

  Future<TaskClaimResult> taskClaim(String key) async {
    final data = await _client.postPath(
      '/api/tasks/${Uri.encodeComponent(key)}/claim',
    );
    return parseTaskClaimResult(_pointsMap(data));
  }

  Map<String, dynamic> _pointsMap(Object? data) {
    final map = JsonConvert.asMap(data);
    if (map == null) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '积分响应不是对象',
      );
    }
    return map;
  }

  Map<String, Object?> _updateParams({
    String? nickname,
    String? bio,
    String? avatar,
  }) {
    final params = <String, Object?>{};
    if (nickname != null) params['nickname'] = nickname;
    if (bio != null) params['bio'] = bio;
    if (avatar != null) params['avatar'] = avatar;
    return params;
  }
}
