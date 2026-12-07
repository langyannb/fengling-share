import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/app_card.dart';
import '../design/components/content_list_row.dart';
import '../design/components/states.dart';
import '../models/social.dart';
import '../social/group_rules.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 查找聊天记录：服务端没有消息搜索接口，只搜客户端已加载的消息。
///
/// 选中一条后把消息 id 返回给群资料页，再由聊天页定位并高亮。
class GroupChatSearchPage extends StatefulWidget {
  const GroupChatSearchPage({
    super.key,
    required this.groupName,
    required this.messages,
  });

  final String groupName;

  /// 已加载的服务端消息，按 id 升序。
  final List<SocialMessage> messages;

  @override
  State<GroupChatSearchPage> createState() => _GroupChatSearchPageState();
}

class _GroupChatSearchPageState extends State<GroupChatSearchPage> {
  final _query = TextEditingController();
  String _keyword = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<SocialMessage> get _results =>
      searchGroupMessages(widget.messages, _keyword);

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(
        title: widget.groupName.isEmpty
            ? '查找聊天记录'
            : '${widget.groupName} · 聊天记录',
        leading: PageBar.back(context),
      ),
      body: PageBody(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.xs,
                AppSpacing.page,
                AppSpacing.xs,
              ),
              child: prism.SearchField(
                controller: _query,
                autofocus: true,
                hintText: '搜索聊天记录',
                onChanged: (value) => setState(() => _keyword = value),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                0,
                AppSpacing.page,
                AppSpacing.sm,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '只搜索已加载的 ${widget.messages.length} 条消息',
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_keyword.trim().isEmpty) {
      return const EmptyState(
        label: '查找聊天记录',
        description: '输入关键词，匹配的已加载消息会显示在这里。',
      );
    }
    final results = _results;
    if (results.isEmpty) {
      return const EmptyState(
        label: '没有找到',
        description: '换个关键词再试试。',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        AppSpacing.xxl,
      ),
      itemCount: results.length,
      separatorBuilder: (context, _) => const SizedBox(height: AppSpacing.xs),
      itemBuilder: (context, index) {
        final message = results[index];
        return AppCard(
          onTap: () => Navigator.of(context).pop(message.id),
          padding: EdgeInsets.zero,
          child: ContentListRow(
            title: message.content,
            subtitle: '${message.nickname} · ${message.displayTime}',
            showChevron: true,
          ),
        );
      },
    );
  }
}
