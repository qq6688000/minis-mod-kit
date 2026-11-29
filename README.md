# minis-mod-kit

从 **AzTuT（Minis 1.14 的魔改 fork）** 逆向出的功能增量。**按功能拆开**，你要哪个装哪个。

> **这是镜像**：源码、文档、脚本全部同步自上游 [`musnm/minis-mod-kit`](https://github.com/musnm/minis-mod-kit)。
> **第三方二进制没有同步**（`shared/bin/`、`shared/appex/` 只留说明 + Info.plist），
> 从自己的 IPA 或上游仓库取，见 [shared/bin/README.md](shared/bin/README.md)。

```
features/   14 个独立功能，每个有 README / feature.json / src / entitlements.plist
shared/     bin（25 个二进制池，本镜像只留说明）+ appex（实时活动扩展，只留 Info.plist）
core/       共享底座：ToolError / POSIXRunner / JailbreakRoot
build/      integrate.py（塞进上游源码树）+ ReverseRegistry / ReverseSettings / Bootstrap
toolchain/  apply.py（按功能安装）/ batch_decompile.py / setup_rootfs.sh
docs/       差异报告 / 移植指南 / 覆盖度
```

## 用法

```bash
python3 toolchain/apply.py --list                              # 看有哪些功能
python3 toolchain/apply.py --app Minis.app --features 03       # 只装宿主访问（只读）
python3 toolchain/apply.py --app Minis.app --features 01,04    # 注入器 + Hook 编译器
python3 toolchain/apply.py --app Minis.app --all               # 全装（等价于魔改版）
```

`--features` 用编号（01、02…），逗号分隔。脚本只拷贝被选中功能声明的二进制、只合并它们需要的
entitlements 和 Info.plist 键；没选的功能不会出现在包里，依赖会自动补齐（选 04 会带上 01）。

装完会打印需要执行的 ldid 命令。预演加 `--dry-run`。

## 改源码而不是打补丁

```bash
git clone --depth 1 --branch 1.14 https://github.com/OpenMinis/OpenMinis.git upstream
python3 build/integrate.py --upstream upstream --repo .
```

会把 `features/*/src`、`core/`、`build/Reverse*.swift` 拷进 `src/ios/Terminal/Reverse/`，
并打三处补丁：工具注册（`tools += ReverseRegistry.toolDefinitions()`）、工具分发
（`switch tu.name` 里 7 个 case）、设置页入口（「逆向功能」）。

## 功能一览

见 [FEATURES.md](FEATURES.md)。摘要：

| 编号 | 功能 | 独立可用 | 需要二进制 |
|---|---|---|---|
| 01 | 动态注入器 | 是 | opainject, FuckInjectRunner |
| 02 | kfd 免越狱信任缓存 | 需 01 | FuckKfdHelper |
| 03 | 宿主文件访问 | 是 | 6 个 coreutils |
| 04 | Hook 编译器 | 需 01 | ldid, CydiaSubstrate, libcrypto… |
| 05 | 逆向工具链（r2/llvm） | 是 | 无（apk 包） |
| 06 | HTTP/HTTPS 抓包代理 | 是 | 无 |
| 07 | 人设注入 | 是 | 无 |
| 08 | 反检测脚本 | 是 | 无 |
| 09 | 中转站与额度 | 是（仅客户端） | 无 |
| 10 | 云备份（rclone） | 是 | 无（apk rclone） |
| 11 | 实时活动扩展 | 是 | appex |
| 12 | 脱壳器 | 是 | decrypt_helper.dylib, AVCodec.dylib |
| 13 | 自签/注入工具包 | 是 | ct_bypass, trollstorehelper… |
| 14 | 品牌与图标 | 是 | icon.png ×3 |

## 单独功能的细节

每个 `features/<编号>/README.md` 写了：依赖、装法、包含的源码、怎么验证。

## 边界

- `src/` 是**按符号签名 + 字符串证据 + 反编译行为重写**的，不是原作者源码（见 [docs/03-coverage.md](docs/03-coverage.md)）。
- entitlements 只有 TrollStore / 越狱自签能生效；官方 App Store 签名会剥掉 `platform-application`
  与 `task_for_pid-allow`，届时 03 自动退化成"用户授权目录"（security-scoped bookmark）。
- `shared/bin/` 里的第三方二进制版权归各自作者，GPL-3.0 只覆盖本仓库自写部分。
- 本镜像不含任何上游 OpenMinis 源码副本。