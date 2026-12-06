/// `apps` 接口没有分页参数（一次返回全量，见 openapi paths/base.yaml），
/// 所以「分页」是客户端分页：列表一次只揭示 [pageSize] 条，滚到底再多揭示一页。
///
/// shortcut: 全量数据仍会一次性进内存，几千条才会明显；服务端加分页参数后换成 offset。
int nextRevealCount(int total, int shown, {int pageSize = 20}) {
  if (pageSize <= 0) return total;
  final next = shown + pageSize;
  return next > total ? total : next;
}

/// 已经揭示的那几页，按原顺序拼在一起（不重排、不重复）。
List<T> revealedPage<T>(List<T> all, int shown) =>
    all.take(shown.clamp(0, all.length)).toList(growable: false);
