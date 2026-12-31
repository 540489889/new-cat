/// API 统一配置
///
/// 所有接口域名、超时等集中在此，切换环境只改这里。
/// 地址与 f-cat 项目保持一致。
class ApiConfig {
  ApiConfig._();

  /// 接口基础地址
  /// 开发环境：http://192.168.0.121:8080，http://192.168.0.121:8080
  /// 生产环境：https://app.jolipaw.pet
  static const String baseUrl = 'https://app.jolipaw.pet';

  /// LLM（Smart Core）对话服务地址：AI 问答走独立服务，不走 [baseUrl]。
  /// 与 f-cat 保持一致（生产 LLM 服务），不随 [baseUrl] 的开发/生产切换而变。
  static const String llmBaseUrl = 'http://47.95.7.133:8088';

  /// 请求超时（秒）
  static const int connectTimeout = 15;
  static const int receiveTimeout = 30;

  /// 静态资源 H5 页面地址
  static const String staticBase = 'http://static.jolipaw.pet';

  /// 隐私政策
  static const String privacyUrl = '$staticBase/privacy_agreement.html';

  /// 用户协议
  static const String userAgreementUrl = '$staticBase/user_agreement.html';

  /// 公司信息（关于我们）
  static const String companyUrl = '$staticBase/company.html';

  // ---------------- 阿里云百炼实时语音识别（Qwen-Audio-ASR-Streaming） ----------------

  /// WebSocket 接入地址（北京地域；新加坡为
  /// `wss://ap-southeast-1.maas.qianwenaiapi.com/api-ws/v1/inference`）
  static const String dashscopeAsrWsUrl =
      'wss://cn-beijing.maas.qianwenaiapi.com/api-ws/v1/inference';

  /// 实时识别模型：qwen-audio-3.1-asr-flash-streaming / qwen-audio-4-asr-streaming
  static const String dashscopeAsrModel = 'qwen-audio-3.1-asr-flash-streaming';

  /// 百炼 API Key：可直接填在 defaultValue，或构建时用
  /// `--dart-define=DASHSCOPE_API_KEY=sk-xxx` 注入。
  /// 注意：正式版建议由服务端下发临时 API Key，避免长期 Key 硬编码在客户端。
  static const String dashscopeApiKey = String.fromEnvironment(
    'DASHSCOPE_API_KEY',
    defaultValue: '',
  );
}
