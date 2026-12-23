# 手机网页回归测试

需要 Node.js 22 或更新版本、Chrome 和本机可用的 Swift 编译工具。无需安装 npm 依赖。在 FN Connect 工程根目录执行以下命令。

```sh
(
  set -eu
  scratch="$(mktemp -d)"
  trap 'rm -rf -- "$scratch"' EXIT
  ./build-engine.sh --local "$scratch/planner"
  MEALS_TEST_ENGINE="$scratch/planner" node Integration/MobileChecks/check.mjs
)
```

已编译好本机版引擎时，可直接设置 `MEALS_TEST_ENGINE` 为其路径并运行测试。默认使用 `engine/Tests/.local/engine`。非标准安装位置可用 `MEALS_CHROME` 指定 Chrome 可执行文件路径。

测试在本机临时端口提供合成的飞牛登录与版本响应，使用 `engine/Tests/example.json`、实际网页版资源和本机版 Swift 引擎。Chrome 使用临时用户目录和进程专属调试管道。退出时关闭服务并清理测试浏览器配置。测试不读取现有浏览器资料或 Mac 用户偏好，不连接 NAS，不保存截图。

检查项目包括首次同步提示、五种屏宽与浅深色、天气切换、逐餐地点、代餐、换食材和恢复、两餐和加餐记录、库存扣减与撤销、饮食目标、咖啡、出门和生病标记、库存补货与模糊搜索，以及连接失败保留表单、版本冲突和登录失效。另用临时浏览器中的 Service Worker 测试主屏幕启动时的登录失效、同一窗口恢复、需手动登录、拒绝访问、网络中断，以及保存中断后没有重复提交。真实飞牛网关、跨设备同步和 iOS、安卓主屏幕启动仍需单独验证。
