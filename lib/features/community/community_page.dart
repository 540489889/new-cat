import 'package:flutter/material.dart';

import '../../shared/widgets/app_page.dart';
import '../../shared/widgets/empty_view.dart';

/// 猫圈：占位页，可替换为社区/动态信息流。
class CommunityPage extends StatelessWidget {
  const CommunityPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppPage(
      title: '猫圈',
      body: SizedBox(
        height: 360,
        child: Center(
          child: EmptyView(text: '猫圈建设中，敬请期待'),
        ),
      ),
    );
  }
}
