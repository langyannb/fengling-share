import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/auth/auth_errors.dart';
import 'package:fengling_share/src/network/api_exception.dart';

ApiException badRequest(String message) =>
    ApiException(kind: ApiErrorKind.badRequest, message: message, code: 1);

void main() {
  test('登录高频错误映射成人话，不统一报“登录失败”', () {
    expect(authErrorMessage(badRequest('用户名或密码错误')), '账号或密码不正确');
    expect(authErrorMessage(badRequest('账号已被封禁, 请联系管理员')), '账号已被封禁，请联系管理员');
    expect(
      authErrorMessage(badRequest('图形验证码错误或已过期')),
      '图形验证码错误或已过期，已刷新，请重新输入',
    );
    expect(authErrorMessage(badRequest('该邮箱已被注册')), '这个邮箱已经注册过了，可以直接登录或换一个邮箱');
  });

  test('注册 / 验证码错误映射', () {
    expect(
      authErrorMessage(badRequest('用户名只能包含字母数字下划线(3-20位)')),
      '用户名只能包含字母数字下划线（3-20 位）',
    );
    expect(authErrorMessage(badRequest('验证码错误次数过多, 请重新获取')), '验证码错误次数过多，请重新获取');
    expect(authErrorMessage(badRequest('发送太频繁, 请 60 秒后再试')), '发送太频繁，请 60 秒后再试');
  });

  test('修改资料 / 头像错误映射', () {
    expect(authErrorMessage(badRequest('头像不能超过 10MB')), '头像不能超过 10MB');
    expect(
      authErrorMessage(badRequest('只支持 jpg / png / gif / webp 图片')),
      '只支持 jpg / png / gif / webp 图片',
    );
    expect(authErrorMessage(badRequest('原密码不正确')), '原密码不正确');
  });

  test('未识别文案保留后端原文；未知异常有兜底', () {
    expect(authErrorMessage(badRequest('新的错误文案')), '新的错误文案');
    expect(authErrorMessage(StateError('boom')), '操作失败，请稍后重试');
  });

  test('401 与传输/服务端错误', () {
    expect(
      authErrorMessage(const UnauthorizedException(message: '登录已失效')),
      '登录已过期，请重新登录',
    );
    expect(
      authErrorMessage(
        const ApiException(kind: ApiErrorKind.transport, message: 'x'),
      ),
      '网络连接失败，请检查网络后重试',
    );
    expect(
      authErrorMessage(
        const ApiException(kind: ApiErrorKind.server, message: '服务器错误: boom'),
      ),
      '服务器错误: boom',
    );
  });
}
