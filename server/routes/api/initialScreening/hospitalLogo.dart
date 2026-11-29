import 'package:dart_frog/dart_frog.dart';
import 'package:server/services/auth_service.dart';
import 'package:server/services/initial_screening_service.dart';

/// POST /api/initialScreening/hospitalLogo
/// 请求体：空对象。返回本院医院品牌图（SYS_HOSPITAL 的 LOGO_IMAGE /
/// WATERMARK_IMAGE / SEAL_IMAGE base64，未配置时为 null），供初筛
/// 报告单打印（LOGO 抬头、水印衬底、印章盖于检查医院名称）。医院从
/// 令牌会话推导。
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return _error(405, 40500, '该接口仅支持 POST 请求');
  }

  final authorization = context.request.headers['authorization'];
  final token = authorization?.startsWith('Bearer ') ?? false ? authorization!.substring('Bearer '.length).trim() : null;
  final user = token == null ? null : await context.read<AuthService>().verify(token);
  final hospId = user?.hospId?.trim() ?? '';
  if (hospId.isEmpty) {
    return _error(400, 40001, '当前登录用户未归属医院，不能查询医院品牌图');
  }

  final service = context.read<InitialScreeningService>();
  try {
    final (logo, watermark, seal) = await service.listHospitalBranding(hospId);
    return Response.json(
      body: {
        'code': 0,
        'message': 'ok',
        'data': {'logoImage': logo, 'watermarkImage': watermark, 'sealImage': seal},
      },
    );
  } on AuthException catch (e) {
    return _error(e.httpStatus, e.code, e.message);
  }
}

Response _error(int status, int code, String message) => Response.json(
  statusCode: status,
  body: {'code': code, 'message': message, 'data': null},
);
