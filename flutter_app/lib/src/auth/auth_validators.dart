/// 表单校验只返回错误文案，null = 通过。纯函数，便于单测。
library;

final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final RegExp _username = RegExp(r'^[A-Za-z0-9_]{3,20}$');
final RegExp _code = RegExp(r'^\d{6}$');

String? validateLoginAccount(String value) {
  final text = value.trim();
  if (text.isEmpty) return '请输入用户名或邮箱';
  return null;
}

String? validatePassword(String value) {
  if (value.isEmpty) return '请输入密码';
  if (value.length < 6) return '密码至少 6 位';
  return null;
}

String? validateOldPassword(String value) {
  if (value.isEmpty) return '请输入原密码';
  return null;
}

String? validateEmail(String value) {
  final text = value.trim();
  if (text.isEmpty) return '请输入邮箱';
  if (!_email.hasMatch(text)) return '邮箱格式不正确';
  return null;
}

String? validateUsername(String value) {
  final text = value.trim();
  if (text.isEmpty) return '请输入用户名';
  if (!_username.hasMatch(text)) return '用户名只能包含字母数字下划线（3-20 位）';
  return null;
}

String? validateEmailCode(String value) {
  final text = value.trim();
  if (text.isEmpty) return '请输入邮箱验证码';
  if (!_code.hasMatch(text)) return '验证码是 6 位数字';
  return null;
}

String? validateNickname(String value) {
  final text = value.trim();
  if (text.isEmpty) return '昵称不能为空';
  if (text.runes.length > 20) return '昵称不能超过 20 个字';
  return null;
}

String? validateBio(String value) {
  if (value.trim().runes.length > 100) return '简介不能超过 100 个字';
  return null;
}

String? validateConfirm(String password, String confirm) {
  if (confirm.isEmpty) return '请再输入一次密码';
  if (password != confirm) return '两次输入的密码不一致';
  return null;
}

String? validateOptionalNickname(String value) {
  if (value.trim().runes.length > 20) return '昵称不能超过 20 个字';
  return null;
}

/// 图形验证码输入框（长度由服务端定，只挡空值）。
String? validateCaptcha(String value) =>
    value.trim().isEmpty ? '请输入图形验证码' : null;
