/// riverpod 3 默认对失败的 provider 指数退避重试，重试期间状态是 AsyncLoading
/// （带着上一次的 error），`isLoading` 仍为 true，页面会一直停在骨架屏、看不到
/// 错误态和重试按钮。所有会展示错误的 provider 都传这个 retry。
Duration? noProviderRetry(int retryCount, Object error) => null;
