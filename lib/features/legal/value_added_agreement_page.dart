import 'package:flutter/material.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../shared/widgets/status_bar_style.dart';

/// 增值服务协议（应用内原生阅读页）。
///
/// 与项目根目录 `docs/增值服务协议.md` 保持一致，离线可读，不依赖 H5。
class ValueAddedAgreementPage extends StatelessWidget {
  const ValueAddedAgreementPage({super.key});

  static const Color _bg = Color(0xFFF7F2ED);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _body = Color(0xFF6B5B61);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFFC96F62);

  static const String _updatedAt = '2026 年 12 月 21 日';

  static const List<_Clause> _clauses = [
    _Clause(
      title: '一、定义',
      paragraphs: [
        '1. 增值服务：指在本应用基础功能（宠物档案、设备绑定与管理、健康记录、家庭共享、社区等）之外，由用户付费购买并由我们提供的数字化服务，包括但不限于会员（VIP）权益及配套的云端存储、视频回看、短视频生成等能力，具体以购买页面及权益说明页面展示为准。',
        '2. 会员（VIP）：指用户按所选套餐完成付费后，在有效期内享有相应增值权益的账号状态。',
        '3. 订阅套餐：指本应用不时上架的会员套餐（包括不同服务期限、价格及优惠方案），套餐名称、权益内容、价格、原价及优惠说明以购买页面实时展示为准。',
        '4. 服务有效期：指自增值服务开通成功之时起，至您账户页面显示的有效期届满之日止的期间。',
        '5. 云存储空间：指我们通过云端服务器为您的账号 / 设备视频、短片等提供存储、加密传输与回看能力所使用的虚拟存储资源，非实体存储介质。',
      ],
    ),
    _Clause(
      title: '二、服务内容与权益说明',
      paragraphs: [
        '在遵守本协议的前提下，已开通增值服务的用户可在有效期内按套餐约定使用以下功能（具体以您购买时页面展示及实际开通的权益为准）：',
        '1. 完整视频回看：配合指定智能设备使用，智能识别萌宠后自动录像并上传云端，提供视频回看能力；云端留存时效（如 3 天 / 7 天等）以所选套餐及页面说明为准。视频支持加密传输与存储。',
        '2. 每日精彩短片：自动汇总前一自然日与爱宠相关的记录素材，生成约 30 秒的趣味短片，支持分享与下载。短片由系统自动剪辑生成，生成结果、时长及内容以实际输出为准。',
        '3. 超大云储空间：为您提供的实拍视频云端存储空间，具体容量及留存规则以套餐页面或权益说明为准；我们采取加密传输等措施保护数据安全。',
        '4. 其他会员增值能力：我们可能根据产品迭代新增或调整增值功能（例如与 AI 相关的增强能力、更多回看 / 存储规格等），以本应用内实时展示的权益说明为准。',
        '权益使用前提：部分增值功能依赖指定型号智能设备、设备在线及网络环境正常。设备未绑定、离线、断电、断网、损坏、存储 / 网络异常或超出留存时效等情形，可能导致相关功能无法使用或数据无法生成，您理解并同意该等情形不构成我们违约，但我们会尽力协助排查处理。',
        '功能边界说明：增值服务为数字化服务，不含实体设备、配件或耗材。设备、商品及耗材的购买适用商城交易规则及页面公示，不适用本协议。若涉及 AI 生成内容（如 AI 日报、AI 问答、宠物 3D 形象等），相关内容仅供娱乐与日常照护参考，不构成专业兽医诊断或医疗建议；宠物出现健康异常时，请及时咨询执业兽医或前往正规宠物医疗机构。',
      ],
    ),
    _Clause(
      title: '三、开通、账号绑定与使用规则',
      paragraphs: [
        '1. 开通条件：您需注册并登录本应用账号，通过本应用内购买页面选择套餐并完成支付。增值服务权益与您的账号绑定，自支付成功且服务开通成功时起生效；如支付已完成但未到账，请及时通过客服反馈。',
        '2. 账号唯一性：增值服务以账号为维度提供，原则上仅限账号本人使用。您不得将账号出售、出租、出借、赠与他人使用，不得共享给非家庭成员以规避付费，不得通过技术手段绕过计费、批量下载或恶意抓取云存储内容。若涉及家庭成员共享使用设备或内容，具体共享范围与规则以产品页面实际说明为准。',
        '3. 信息准确性：您应保证支付账户及账号信息真实、有效、合法。因您提供信息错误、账号被盗等自身原因导致权益无法使用或损失的，由您自行承担。',
        '4. 设备与网络：为保障服务稳定，建议您保持设备固件及本应用为最新版本，并在 Wi-Fi 或移动网络良好的环境下使用回看、短片及云存储服务。流量费用由您自行向运营商承担。',
      ],
    ),
    _Clause(
      title: '四、费用、支付与发票',
      paragraphs: [
        '1. 费用标准：增值服务的套餐名称、价格、原价、优惠信息均以本应用购买页面实时展示为准。页面显示的价格为含税价格（如有），我们可能根据运营情况调整套餐价格或优惠活动，调整不影响您已购买套餐在有效期内的使用。',
        '2. 支付方式：目前支持通过支付宝等第三方支付渠道完成支付（其他支付渠道未来可能陆续开放，以支付页面展示为准）。您通过第三方支付机构支付时，应遵守该机构的服务协议与规则。',
        '3. 支付结果：支付成功且服务开通成功后方可享受增值权益；支付失败、支付被取消或未实际到账的，不产生开通效果，不扣除服务费用。请勿向任何非官方渠道或个人账户转账购买增值服务，否则由此造成的损失由您自行承担。',
        '4. 发票：如需发票，可通过本应用内在线客服或投诉建议渠道联系我们，按页面指引提供相关信息后依法开具。',
      ],
    ),
    _Clause(
      title: '五、有效期与续费（重要）',
      paragraphs: [
        '1. 有效期：增值服务自开通成功之时起算，至本应用账号页面显示的有效期届满之日止（账号页显示为「会员有效期至」等字样）。到期后相关增值权益自动终止。',
        '2. 续费：您可在有效期内或到期后另行选择套餐续费，续费后的服务期按购买页面展示的规则顺延或重新起算，具体以页面说明及账号显示的有效期为准。',
        '3. 不自动续费：当前增值服务为一次性付费、单次购买模式，默认不开通自动续费，不会在到期后自动扣费。如未来推出自动续费 / 连续订阅服务，我们会在购买页面以显著方式单独明示扣费规则、周期及金额，并在取得您明示同意后方可开通；您也可随时按页面指引关闭自动续费。',
        '4. 到期后的数据处理：服务有效期届满后，超出云端留存时效或服务到期后的相关视频、短片等云端数据可能被不可访问、冻结或删除。我们建议您在服务期内及时将需要保留的短片或视频下载至本地保存。因未及时下载备份导致的数据不可用或丢失，我们不承担责任，但法律另有规定的除外。',
      ],
    ),
    _Clause(
      title: '六、退款与售后服务',
      paragraphs: [
        '1. 虚拟服务性质：增值服务属于在线交付的数字化服务。服务开通成功后，您即开始获得相应权益，原则上不支持无理由退款。如相关法律法规另有强制性规定，从其规定。',
        '2. 可申请退款的情形：发生以下情形时，您可通过在线客服或投诉建议渠道申请核查与退款：',
        '• 因重复扣费、支付系统异常导致的多扣款项；',
        '• 支付成功但增值服务未实际开通，且经客服核实确认的；',
        '• 因我们的原因导致增值服务在有效期内长时间无法使用，且经合理期间仍无法恢复的；',
        '• 其他法律法规规定应当退款的情形。',
        '3. 不予退款的情形：因您自身原因（如误购套餐、忘记使用、设备离线 / 损坏、网络环境不佳、账号被封禁等）或已实际使用相应权益后提出退款申请的，原则上不予退款。具体退款申请、核实及到账时间以客服处理结果为准；退款原路退回的到账时间以支付渠道处理周期为准。',
        '4. 未成年人误购：如未成年人未经监护人同意购买增值服务，监护人可凭相关证明联系客服核实处理。',
      ],
    ),
    _Clause(
      title: '七、用户行为规范与违约处理',
      paragraphs: [
        '您在使用增值服务过程中，应遵守法律法规、公序良俗及本协议约定，不得实施以下行为：',
        '1. 利用增值服务录制、上传、存储、传播违法违规、侵犯他人隐私、肖像权、名誉权、知识产权或含色情、暴力、恐怖等违法不良信息的内容；',
        '2. 利用视频回看、云存储、短片分享功能从事任何危害他人合法权益或与宠物照护服务无关的违法活动；',
        '3. 破解、反向工程、干扰本服务正常运行，或使用外挂、脚本等非官方工具批量注册、批量下载、抓取数据、绕过计费或安全机制；',
        '4. 出售、出借账号，或将增值权益用于商业转售、对外经营等；',
        '5. 其他违反法律法规、本应用用户协议或损害我们及第三方合法权益的行为。',
        '如您违反上述约定，我们有权视情节采取警示、限制功能、中止或终止服务、封禁账号等措施；构成严重违约或违法的，我们可依法追究责任。对于因用户违规行为导致的服务中止或终止，我们有权不予退还剩余服务费用，法律另有规定的除外。',
      ],
    ),
    _Clause(
      title: '八、知识产权与内容权利',
      paragraphs: [
        '1. 本应用及增值服务的软件、界面设计、图形标识、文本、技术方案等知识产权归我们或相关权利人所有，未经书面许可，任何人不得复制、使用、改编或用于商业目的。',
        '2. 您通过智能设备拍摄、上传并存储于增值服务中的视频、照片及生成短片，其合法权益归您或合法权利人享有。您理解并同意：为向您提供云端存储、识别、剪辑生成短片及分享等增值服务，我们及必要的服务合作方有权在服务必要范围内对相关内容进行加密传输、存储、处理及生成，该授权仅在提供本服务所必需范围内使用，并遵循《隐私政策》的约定。',
        '3. 您应确保上传 / 存储的内容不侵犯任何第三方合法权益。因您提供的内容引发纠纷或索赔的，由您自行承担相应责任。',
      ],
    ),
    _Clause(
      title: '九、服务变更、中断与终止',
      paragraphs: [
        '1. 我们会尽商业上的合理努力保障增值服务稳定运行。因系统维护、升级、迁移、检修等需要，我们可能提前或临时暂停部分服务，并尽可能通过应用内公告等方式通知；维护期间造成的不便，敬请理解。',
        '2. 因不可抗力、网络运营商、云服务商、支付机构、设备供电 / 网络等第三方原因或非我们可控因素导致服务中断、延迟或数据无法处理的，我们将及时通知并尽力恢复，但在法律允许范围内不承担由此产生的责任。',
        '3. 如因业务调整需要变更、中止或终止某项增值服务，我们将提前在应用内以合理方式公告。对于已付费但无法继续提供服务的用户，我们将按未使用的剩余服务期限折算退还相应费用或提供合理的替代方案，法律法规另有规定的从其规定。',
      ],
    ),
    _Clause(
      title: '十、隐私与数据安全',
      paragraphs: [
        '我们重视您的个人信息与宠物影像数据安全。我们按照《隐私政策》收集、存储、使用和保护您的个人信息及视频、短片内容，并采取加密传输、访问控制等安全措施。增值服务涉及的云端存储、回看及短片生成会处理您的相关数据，具体处理规则以《隐私政策》为准。',
      ],
    ),
    _Clause(
      title: '十一、责任限制与免责声明',
      paragraphs: [
        '1. 您理解并同意，云存储与视频回看服务受网络环境、设备状态、终端性能及第三方服务影响，我们不对因您自身设备故障、网络中断、操作不当、账号泄露等非我们原因造成的数据丢失或功能不可用承担责任。',
        '2. 在适用法律允许的最大范围内，我们就本协议项下增值服务承担的赔偿责任，以您就引发责任的服务实际支付的费用总额为上限；因我们故意或重大过失、或法律强制性规定不得限制的责任除外。',
        '3. 增值服务不替代对宠物的日常照料与专业诊疗。因依赖 AI 生成内容、短片或健康记录作出照护决定而产生的后果，应由您结合实际情况理性判断，必要时应咨询专业兽医。',
      ],
    ),
    _Clause(
      title: '十二、协议的变更与通知',
      paragraphs: [
        '我们可能根据法律法规变化、产品功能迭代或运营需要对本协议进行修订。修订后的协议将在本应用内显著位置公布，并标明更新日期与生效日期。修订内容生效后，您继续使用增值服务即视为接受修订后的协议；如您不同意修订内容，可在生效前停止使用相关服务，或按本协议申请处理。涉及重大权益变化（如收费规则、退款规则重大调整）的，我们将通过应用内弹窗、消息等合理方式另行提示。',
      ],
    ),
    _Clause(
      title: '十三、法律适用与争议解决',
      paragraphs: [
        '本协议的订立、效力、解释、履行及争议解决均适用中华人民共和国法律（不含香港、澳门、台湾地区法律）。因本协议或增值服务产生的争议，双方应先友好协商解决；协商不成的，任何一方均可向运营方所在地有管辖权的人民法院提起诉讼。',
      ],
    ),
    _Clause(
      title: '十四、联系我们',
      paragraphs: [
        '如您对本协议或增值服务有任何疑问、意见或投诉，可通过以下方式联系我们：',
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
          title: const Text('增值服务协议'),
          useDefaultBack: true,
          useSafeArea: true,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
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
                      '只创宠物增值服务协议',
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
                      '欢迎使用「只创宠物」（以下称「本应用」）提供的增值服务。',
                      style: TextStyle(fontSize: 13, height: 1.7, color: _body),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '本协议由只创（南京）智能科技有限公司（以下称「我们」或「运营方」）与您（以下称「您」或「用户」）共同缔结。请您在购买、开通或使用任何增值服务前，仔细阅读并充分理解本协议全部内容，特别是免除或限制责任条款、费用与退款条款、争议解决条款。您勾选「我已阅读并同意《增值服务协议》」、完成支付或实际使用增值服务，即视为您已阅读并同意接受本协议约束。',
                      style: TextStyle(fontSize: 13, height: 1.7, color: _body),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '如您未满 18 周岁，应在法定监护人陪同下阅读本协议，并在取得监护人明确同意后开通或使用增值服务。',
                      style: TextStyle(fontSize: 13, height: 1.7, color: _body),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              for (final clause in _clauses) ...[
                _ClauseCard(clause: clause),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 4),
              const Center(
                child: Text(
                  '— 只创（南京）智能科技有限公司 —',
                  style: TextStyle(fontSize: 11.5, color: _sub),
                ),
              ),
            ],
          ),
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
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 3,
                height: 15,
                decoration: BoxDecoration(
                  color: ValueAddedAgreementPage._brand,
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
                    color: ValueAddedAgreementPage._ink,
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
                  color: ValueAddedAgreementPage._body,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
