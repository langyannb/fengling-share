/// 一条软件评论（`comments.list[]`）。`rating` 为 null 表示只评论未评分。
class AppComment {
  const AppComment({
    required this.id,
    required this.userId,
    required this.nickname,
    required this.avatar,
    required this.rating,
    required this.content,
    required this.createdAt,
  });

  final int id;
  final int userId;

  /// users.nickname；空时服务端回退 username，用户已删除时为空串。
  final String nickname;
  final String avatar;

  /// 1-5；null = 未评分。
  final int? rating;
  final String content;

  /// `YYYY-MM-DD HH:MM:SS`；编辑评论刷新为最后一次提交时间。
  final String createdAt;

  bool isMine(int? myId) => myId != null && myId > 0 && userId == myId;
}

/// `comments` 的 data：一页评论 + 总数 + 平均分 + 自己的评论。
class AppCommentPage {
  const AppCommentPage({
    required this.list,
    required this.total,
    required this.avgRating,
    required this.myComment,
  });

  final List<AppComment> list;
  final int total;

  /// 只统计有评分的评论，保留一位小数；没有评分时为 0。
  final double avgRating;

  /// 未登录固定 null；登录时是自己对该软件的未删除评论。
  final AppComment? myComment;
}
