# 飞牛 NAS 与手机浏览器

这是 Meals & Training 的可选同步服务，供一个飞牛账号在多台设备上使用。Mac 版不联网也能安排饮食和训练。没有自己的 NAS 时，可继续使用 Mac 的「局域网查看」只读页面。

## 首次安装

1. 准备一台运行 fnOS 1.1.3100 或更高版本的 x86-64 飞牛 NAS，并确认能从手机浏览器登录自己的 FN Connect 网址。当前安装包不支持 ARM。
2. 从 [GitHub Releases](https://github.com/LookUplus/MealsAndTraining/releases/latest) 下载 `meals-1.0.0.fpk`。它是未签名的第三方包。核对发布页上的 SHA-256，了解风险后再决定是否安装。在飞牛应用中心手动安装，向导中填写允许访问的飞牛用户数字 UID。请核对用户编号，避免误填其他用户。
3. 启动服务后，在 Mac 1.18 的「NAS 同步」里输入自己的 FN ID 或 FN Connect 网址。核对域名，点「登录飞牛…」，用上一步指定的账号登录，再点「已登录，启用同步」。第一次连接空 NAS 时会上传 Mac 的现有计划。
4. 在手机的同一个浏览器中登录飞牛，扫描 Mac 同步窗口显示的二维码，或从飞牛桌面打开 Meals & Training。页面加载后可添加到主屏幕。入口以 `/app/meals/` 结尾。若提示 `invalid token`，请先在同一浏览器重新登录飞牛首页。

## 使用与恢复

- 手机直接读写 NAS。Mac 退出后手机仍可使用，手机离线时无法保存。手机主页面回到前台时检查更新，也可以点同步状态，选择「重新同步」。Mac 可以从「NAS 同步」里点「立即同步」。
- 手机采用北京时间，Mac 使用系统本地时区。预报由 Mac 更新，NAS 不获取设备位置。超过六小时的预报不再用于自动判断，手机可手动设定天气。
- 手机提交操作时会检查版本号。若记录已被另一端更新，请先刷新。两端分别修改发生冲突时，Mac 会请你选择一份完整的计划。被替换的版本会先备份到 Mac，本机最多保存十份。详见[同步内容与隐私](../README.md#可选的飞牛-nas-同步)。
- 数据存于 NAS 应用私有目录 `$TRIM_PKGVAR/sync`，包括当前的 `current.json` 和上一个版本的 `previous.json`。记录和本机恢复副本为明文 JSON，具有设备管理权限的人可能读取。卸载或迁移前请先备份并核对账号。断开同步会保留已有记录。
- 服务使用独立应用账号和飞牛统一网关，通过 Unix 套接字接收请求，不额外开放 TCP 端口。需要信任 NAS 管理员与网关，请勿将套接字直接转发到公网。

## 从源码构建

下列命令在本目录执行。Mac 和 NAS 共用上级目录的 Swift 排餐代码。构建 Linux x86-64 安装包需要 Swift.org 的 macOS 工具链和配套的静态 Linux SDK、Go 1.24 或更高版本、fnpack 和 Python 3.9 或更高版本。已验证的工具组合包括 Swift 6.4.4、Go 1.27.5、fnpack 1.3.4。

将 `SWIFT_LINUX_BIN` 指向 Swift 工具链的 `usr/bin`，将 `SWIFT_LINUX_SDK` 指向静态 SDK 的 `musl-1.2.5.sdk/x86_64`，再运行 `./build-nas.sh`。脚本比对两层归档内的文件，清除归档中的构建账号信息，并核验生成的 `meals-1.0.0.fpk`。不要分发 `meals/` 内带构建者元数据的中间包。自行构建时请以实际输出的指纹为准。

## 隔离测试

样例只含虚构数据。端到端测试使用本机临时服务和独立浏览器会话。网页测试需要 Node.js 22 或更高版本和 Chrome。

```sh
(
  set -eu
  scratch="$(mktemp -d)"
  trap 'rm -rf -- "$scratch"' EXIT
  export MEALS_TEST_ENGINE="$scratch/planner"
  ./build-engine.sh --local "$MEALS_TEST_ENGINE"
  python3 engine/Tests/check.py "$MEALS_TEST_ENGINE"
  python3 engine/Tests/dates.py "$MEALS_TEST_ENGINE"
  (cd gateway && go test -race -count=1 ./...)
  ./Integration/check.sh
  node Integration/MobileChecks/check.mjs
)
```

[排餐引擎与操作协议](engine/README.md) · [移动网页回归测试](Integration/MobileChecks/README.md)
