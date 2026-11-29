# shared/appex — 实时活动扩展

**本镜像不含 appex 二进制**（上游带的 `AgentWidgetExtension` 主二进制 690 KB，以及 18 个
`.lproj/Localizable.strings` 约 4.4 MB）。只保留了 `Info.plist` 作参考。

## 目录结构（上游）

```
AgentWidgetExtension.appex/
  AgentWidgetExtension          690 KB  arm64 主二进制
  Info.plist                          ← 本镜像保留（XML 版）
  Metadata.appintents/
    extract.actionsdata        1.5 KB    App Intents 注册表
    version.json                 52 B
  de|en|es|fil|fr|hr|id|ja|ko|ms|pl|pt-BR|ro|ru|th|tr|zh-Hans|zh-Hant.lproj/
    Localizable.strings        195–295 KB（二进制 plist）
```

## 关键 Info.plist 键

| 键 | 值 |
|---|---|
| `CFBundleIdentifier` | `com.aztut.app.AgentWidget`（换 bundle id 时要一起改） |
| `CFBundleShortVersionString` | `1.14`（必须与主包一致） |
| `CFBundleVersion` | `1`（同上） |
| `NSExtension.NSExtensionPointIdentifier` | `com.apple.widgetkit-extension` |
| `MinimumOSVersion` | `16.2` |
| `UIDeviceFamily` | 1, 2 |

## 怎么拿

```bash
unzip -o AzTuT_1.14_airdropfix.ipa -d aztut
cp -R aztut/Payload/*.app/PlugIns/AgentWidgetExtension.appex shared/appex/
# 把本镜像的 Info.plist 覆盖回去（或直接用 IPA 里那份二进制 plist）
```

装的时候 `apply.py --features 11` 会把整个 appex 拷进 `PlugIns/`，记得：
1. 改 `CFBundleIdentifier` 后缀成 `<新bundleID>.AgentWidget`
2. `CFBundleVersion` / `CFBundleShortVersionString` 与主包一致
3. 签名：`ldid -S<entitlements> PlugIns/AgentWidgetExtension.appex/AgentWidgetExtension`
4. 主包 `Info.plist` 的 `BGTaskSchedulerPermittedIdentifiers` 要是 `<bundleID>.liveactivity-refresh`

没这个扩展时，`--features 11` 只打印「缺 …，跳过」，其它功能不受影响。