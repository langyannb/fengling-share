import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/auth/auth_validators.dart';

void main() {
  test('账号/邮箱登录：空值挡掉，内容不限', () {
    expect(validateLoginAccount(''), '请输入用户名或邮箱');
    expect(validateLoginAccount('   '), '请输入用户名或邮箱');
    expect(validateLoginAccount('abc'), isNull);
    expect(validateLoginAccount('a@b.com'), isNull);
  });

  test('密码：至少 6 位', () {
    expect(validatePassword(''), '请输入密码');
    expect(validatePassword('12345'), '密码至少 6 位');
    expect(validatePassword('123456'), isNull);
    expect(validateOldPassword(''), '请输入原密码');
  });

  test('邮箱格式', () {
    expect(validateEmail(''), '请输入邮箱');
    expect(validateEmail('abc'), '邮箱格式不正确');
    expect(validateEmail('a@b'), '邮箱格式不正确');
    expect(validateEmail('a@b.com'), isNull);
    expect(validateEmail(' a@b.com '), isNull);
  });

  test('用户名：3-20 位字母数字下划线', () {
    expect(validateUsername(''), '请输入用户名');
    expect(validateUsername('ab'), '用户名只能包含字母数字下划线（3-20 位）');
    expect(validateUsername('ab-c'), '用户名只能包含字母数字下划线（3-20 位）');
    expect(validateUsername('中文名'), '用户名只能包含字母数字下划线（3-20 位）');
    expect(validateUsername('abc_123'), isNull);
    expect(validateUsername(List.filled(20, 'a').join()), isNull);
    expect(validateUsername(List.filled(21, 'a').join()), isNotNull);
  });

  test('邮箱验证码：6 位数字', () {
    expect(validateEmailCode(''), '请输入邮箱验证码');
    expect(validateEmailCode('12345'), '验证码是 6 位数字');
    expect(validateEmailCode('12345a'), '验证码是 6 位数字');
    expect(validateEmailCode('012345'), isNull);
  });

  test('昵称 / 简介长度', () {
    expect(validateNickname(''), '昵称不能为空');
    expect(validateNickname(List.filled(20, '浪').join()), isNull);
    expect(validateNickname(List.filled(21, '浪').join()), '昵称不能超过 20 个字');
    expect(validateBio(List.filled(100, '浪').join()), isNull);
    expect(validateBio(List.filled(101, '浪').join()), '简介不能超过 100 个字');
    expect(validateOptionalNickname(''), isNull);
  });

  test('确认密码 / 图形验证码', () {
    expect(validateConfirm('123456', ''), '请再输入一次密码');
    expect(validateConfirm('123456', '654321'), '两次输入的密码不一致');
    expect(validateConfirm('123456', '123456'), isNull);
    expect(validateCaptcha(''), '请输入图形验证码');
    expect(validateCaptcha('ab12'), isNull);
  });
}
