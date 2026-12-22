import 'package:flutter/material.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../shared/widgets/status_bar_style.dart';

/// 账号注销协议（应用内原生阅读页）。
///
/// 入口：个人资料 → 注销账户。页面底部「我已阅读并同意」返回 true，
/// 由调用方继续执行注销确认流程。
class AccountCancellationAgreementPage extends StatelessWidget {
  const AccountCancellationAgreementPage({super.key});

  static const Color _bg = Color(0xFFF7F2ED);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _body = Color(0xFF6B5B61);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFFC96F62);

  static const String _updatedAt = '2026 年 12 月 21 日';

  static const List<_Clause> _clauses = [
    _Clause(
      title: '一、协议说明',
      paragraphs: [
        '本协议是您与只创（南京）智能科技有限公司（以下称「我们」或「运营方」）之间就注销「只创宠物」应用账号（以下称「账号」）所达成的约定。',
        '在您提交注销申请前，请仔细阅读并充分理解本协议全部内容，特别是关于注销不可逆、数据删除与无法恢复、已生效会员权益处理、法定信息留存等条款。您点击「我已阅读并同意」或提交注销申请，即视为您已阅读并同意受本协议约束。',
        '如您未满 18 周岁，应在法定监护人陪同下阅读本协议，并在取得监护人同意后申请注销。',
      ],
    ),
    _Clause(
      title: '二、注销账号的定义',
      paragraphs: [
        '账号注销是指您主动申请终止使用本应用账号，并在完成身份核验与确认后，由我们停止向该账号提供服务、解除相关绑定关系并按照法律法规及本协议约定处理账号信息及数据的行为。',
        '注销完成后，该账号将无法再登录本应用，亦无法找回账号下的个人资料、宠物档案、记录及其他数据，请您在申请前充分评估并做好必要备份。',
      ],
    ),
    _Clause(
      title: '三、申请注销的条件',
      paragraphs: [
        '为保障账号安全及您与他人的合法权益，申请注销时您的账号需满足以下条件：',
        '1. 账号为您本人注册并持有，能够通过手机短信验证码等方式完成身份核验；',
        '2. 账号处于正常使用状态，不存在被盗用、被冻结、被限制功能或存在争议处理中的情形；',
        '3. 账号内无未完成的订单、未结清的费用、未完成的退款或售后申请；',
        '4. 若您的账号为家庭主账号或家庭成员，请先完成家庭关系处理（如转让家庭主账号、移除家庭成员或退出家庭），避免影响其他家庭成员正常使用；',
        '5. 账号绑定的智能设备请提前解绑或按要求处理，避免注销后设备无法正常使用；',
        '6. 如账号涉及未结束的客服会话、投诉、举报或纠纷，请待处理完毕后再申请注销。',
      ],
    ),
    _Clause(
      title: '四、注销流程与身份核验',
      paragraphs: [
        '1. 您可在本应用「我的 → 个人资料 → 注销账户」中阅读本协议并提交注销申请；',
        '2. 为保护账号安全，我们会对您进行身份核验（如向绑定手机号发送短信验证码）；',
        '3. 核验通过并经您再次确认后，我们将启动账号注销处理；相关注销结果可通过页面提示或在线客服了解；',
        '4. 如当前账号暂不支持自助注销，您可通过本应用在线客服或投诉建议渠道提交注销申请，我们将在核验身份后按流程协助处理。',
      ],
    ),
    _Clause(
      title: '五、注销后的影响（重要）',
      paragraphs: [
        '账号注销完成后，将产生以下不可逆的影响，请您确认知悉：',
        '1. 您将无法使用该账号登录本应用，也无法通过原手机号、第三方授权等方式找回该账号；',
        '2. 账号下的个人信息（包括头像、昵称、生日、绑定手机号等）将被删除或匿名化处理；',
        '3. 宠物档案、成长记录、健康记录、家庭关系、社区内容等账号关联数据将被删除或匿名化处理，且无法恢复；',
        '4. 该账号关联的智能设备将被解除绑定，设备无法再通过该账号被控制或查看数据；',
        '5. 该账号下存储的视频、短片等云端数据将按留存规则与法律法规要求处理，超出存储期限或注销后的数据可能被删除且无法恢复，请您提前下载保存需要保留的内容；',
        '6. 如账号内有已购买但尚未到期的会员等增值服务，账号注销后相关权益自动终止，已支付的费用原则上不予退还，法律法规另有规定或我们另有承诺的除外；',
        '7. 该账号与第三方平台（如微信等）的授权登录关系将被解除；',
        '8. 注销后您可重新注册新的账号，但新账号视为全新用户，无法恢复原账号的任何历史数据与权益。',
      ],
    ),
    _Clause(
      title: '六、数据删除与法定留存',
      paragraphs: [
        '我们会按照《中华人民共和国个人信息保护法》《中华人民共和国网络安全法》等法律法规及《隐私政策》的要求，在注销完成后及时删除您的个人信息或进行匿名化处理。',
        '但根据法律法规规定或行政、司法机关依法要求，部分信息（如交易记录、日志信息等）需在法定期限内留存，我们将在必要期限内依法保存并仅限于法定目的使用，超出保存期限后予以删除或匿名化处理。',
      ],
    ),
    _Clause(
      title: '七、冷静期与撤回申请',
      paragraphs: [
        '如本应用在注销流程中设置了注销冷静期，我们会在页面中明确提示冷静期时长及起止时间；在冷静期内，您可按照页面指引登录账号申请撤回注销。',
        '冷静期届满且未撤回的，我们将按流程完成账号注销。具体是否设置冷静期及规则以页面展示为准。',
      ],
    ),
    _Clause(
      title: '八、暂停或无法注销的情形',
      paragraphs: [
        '出现以下任一情形时，我们可能暂停或无法为您办理注销：',
        '1. 账号存在被盗用、冒用风险，或身份核验未能通过；',
        '2. 账号存在未处理的交易、退款、纠纷、投诉或违法违规调查；',
        '3. 您为家庭主账号且家庭中仍有其他成员，未完成家庭关系处理；',
        '4. 账号存在未结清的费用或设备未按要求处理；',
        '5. 法律法规规定不得注销或需继续留存信息的情形。',
        '上述情形消除后，您可重新申请注销。',
      ],
    ),
    _Clause(
      title: '九、用户注意事项与责任',
      paragraphs: [
        '1. 申请注销前，请您自行备份、保存需要保留的照片、视频、成长记录等信息；',
        '2. 请妥善处理账号绑定的设备、家庭关系及家庭成员权益，避免因注销给您或他人造成损失；',
        '3. 请勿使用他人账号或以他人身份申请注销；冒用他人身份申请注销造成的法律责任由申请人自行承担；',
        '4. 因您未及时备份或未按要求处理相关事项导致的数据丢失或损失，由您自行承担，但法律法规另有规定的除外。',
      ],
    ),
    _Clause(
      title: '十、联系我们',
      paragraphs: [
        '如您对本协议或账号注销有任何疑问、意见或投诉，可通过以下方式联系我们：',
        '• 在线客服：本应用「我的 → 在线客服」\n• 投诉建议：本应用「我的 → 投诉建议」\n• 运营方：只创（南京）智能科技有限公司\n• 公司信息：详见本应用「我的 → 关于我们 → 公司信息」',
        '我们将在收到您的反馈后尽快核实并处理，法律法规另有规定处理时限的从其规定。',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        appBar: TNavBar(
          title: const Text('账号注销协议'),
          useDefaultBack: true,
          useSafeArea: true,
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 头部信息卡
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '只创宠物账号注销协议',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Wrap(
                            spacing: 16,
                            runSpacing: 4,
                            children: [
                              Text(
                                '更新日期：$_updatedAt',
                                style: TextStyle(fontSize: 11.5, color: _sub),
                              ),
                              Text(
                                '生效日期：$_updatedAt',
                                style: TextStyle(fontSize: 11.5, color: _sub),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            '账号注销是不可逆的操作。请您在提交申请前仔细阅读本协议，充分了解注销条件、流程及注销后账号数据无法恢复等影响。',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.7,
                              color: _body,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final clause in _clauses) ...[
                      _ClauseCard(clause: clause),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
            // 底部确认栏
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    top: BorderSide(color: Color(0xFFF1EAE4), width: 1),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _brand,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                    child: const Text(
                      '我已阅读并同意《账号注销协议》',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 协议章节数据
class _Clause {
  const _Clause({required this.title, required this.paragraphs});

  final String title;
  final List<String> paragraphs;
}

/// 单个章节卡片
class _ClauseCard extends StatelessWidget {
  const _ClauseCard({required this.clause});

  final _Clause clause;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 15,
                decoration: BoxDecoration(
                  color: AccountCancellationAgreementPage._brand,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  clause.title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AccountCancellationAgreementPage._ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < clause.paragraphs.length; i++)
            Padding(
              padding: EdgeInsets.only(
                bottom: i == clause.paragraphs.length - 1 ? 0 : 8,
              ),
              child: Text(
                clause.paragraphs[i],
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.72,
                  color: AccountCancellationAgreementPage._body,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
