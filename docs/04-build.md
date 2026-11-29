# 打包说明

这份文档只讲一件事：**怎么在 iSH/Alpine 上把这个仓库编译成产物**。

## 已验证能编的部分

| 产物 | 状态 | 命令 |
|---|---|---|
| `FuckEngine.dylib`（hook 模板引擎） | ✅ 已编出并验证 | `sh build.sh dylib` |
| `mmk_1.0.0.deb`（模板 dylib 的 deb 包） | ✅ 已打 | `dpkg-deb -b theos/layout build/xxx.deb` |
| 配置写入/回读（Mach-O 段定位） | ✅ 已验证 | `python3 test_hookkit.py build/FuckEngine.dylib` |
| `FuckDynamicInjector.m`（注入器） | ❌ SDK 缺 `libproc.h` | 见下 |

## 工具链

本机（iPhone + iSH / Alpine aarch64）缺 Theos 的 Linux 交叉工具链目录
（`/opt/theos/toolchain/linux/iphone/bin` 不存在），但有：

```
/usr/bin/clang          clang 20.1.8（能出 Mach-O 目标文件）
/usr/bin/ld64.lld       LLD 的 Mach-O 链接器
/usr/bin/ldid           ELF 版签名器
/opt/theos/sdks/iPhoneOS16.5.sdk   221 MB
```

所以走 **clang 编译 + ld64.lld 手工链接**，不用 `make package`：

```sh
clang -arch arm64 -target arm64-apple-ios15.0 -isysroot $SDK \
      -fobjc-arc -fblocks -O2 -c src.m -o obj.o

ld64.lld -dylib -arch arm64 -platform_version ios 15.0 15.0 \
      -syslibroot $SDK -install_name @rpath/Name.dylib \
      -framework Foundation -lSystem -L$SDK/usr/lib \
      -o Name.dylib obj.o

ldid -S Name.dylib
```

两个必须加的：
- `-fblocks`：`imp_implementationWithBlock` 要用到 `_Block_object_assign`
- `-lSystem`：不加就报 `_dyld_get_image_header` / `_getsectiondata` / `___stack_chk_guard` 未定义

## 模板验证结果

```
$ sh build.sh dylib
[*] 编译 FuckEngine
    -> build/FuckEngine.dylib (136.0K)

$ python3 test_hookkit.py build/FuckEngine.dylib
模板   : build/FuckEngine.dylib 138496 bytes
section: __DATA,__fuckeng_hk  offset=49408 size=65536
写入   : 267 bytes JSON
回读   : {"engine": "FuckEngine", "hooks": [...]}
产物   : build/FuckEngine.payload.dylib 138496 bytes  (与模板等长: True )
OK
```

段偏移 49408、大小正好 65536（64 KB），写满后文件长度不变——`hook_compile` 靠的就是
"原位覆写不挪偏移"，这样签名布局不会失效。

## Swift 部分编不了

14 个功能里除 `FuckEngine.m` / `FuckEngineStub.m` 外全是 Swift（`ReverseTools.swift`、
`HostAccessCore.swift`、`MITMProxyServer.swift`…）。本机**没有 Swift 工具链**
（`which swiftc` 为空），iSH 上装不了 Apple 的 Swift SDK，所以这部分只能：

- 在 **GitHub Actions 的 macos runner** 上编（仓库里已有 `.github/workflows/build.yml`，上游原样）
- 或者在你自己的 Mac / 已装 Swift 的机器上编

`build/ReverseRegistry.swift` 等三个文件属于"要塞进上游 Xcode 工程"的胶水层，
同样需要完整 Xcode。

## 注入器编不了（SDK 缺头）

```
features/01-dynamic-injector/src/FuckDynamicInjector.m:26:10:
  fatal error: 'libproc.h' file not found
```

`libproc.h`（`proc_listpids` / `proc_pidpath`）属于 iOS 的 PrivateFrameworks 头，
公开发布的 SDK 里没有。要编它需要 Apple 的私有 SDK 或 Xcode 里的
`iPhoneOS.sdk/usr/include/libproc.h`（从真机 Symbol 里导也行）。

**不想补头的最简做法**：把 `proc_listpids` / `proc_pidpath` 换成
`sysctl(KERN_PROC_ALL)` + `proc_name`，或者直接用 `LSApplicationProxy` 的公开路径。
这一处我在 `docs/02-porting.md` 里标过。

## deb 打包（已可用）

```sh
mkdir -p theos/layout/usr/lib/mmk theos/layout/DEBIAN
cp build/FuckEngine.dylib theos/layout/usr/lib/mmk/
# 写 DEBIAN/control（Package/Version/Architecture: iphoneos-arm64 ...）
dpkg-deb -b theos/layout build/mmk_1.0.0.deb
```

装完模板在 `/usr/lib/mmk/FuckEngine.dylib`，`HookConfigBuilder.templateURL()`
的候选路径里包含 `$JBROOT/usr/lib/FuckEngine.dylib`，roothide 下按实际 jbroot 放。