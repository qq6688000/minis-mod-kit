# shared/bin — 第三方二进制池

**本镜像不含这些二进制。** 上游 `musnm/minis-mod-kit` 把它们随仓库分发；这里是 GitHub
镜像，第三方二进制（opainject / ldid / ct_bypass / trollstorehelper / CydiaSubstrate /
libcrypto 等）的许可证由各自作者决定，不再转发。

## 需要哪些（按功能）

| 文件 | 大小 | 被哪个功能用 | 来源 |
|---|---|---|---|
| `libcrypto.3.dylib` | 3.94 MB | 04（ldid 依赖） | OpenSSL 3 / Alpine openssl-libs |
| `trollstorehelper` | 3.90 MB | 13 | TrollStore 本体（opa334/TrollStore） |
| `decrypt_helper.dylib` | 2.45 MB | 12 | IOSDecryptHub |
| `ldid` | 2.24 MB | 04 / 13 | ProcursusTeam/ldid |
| `FuckKfdHelper` | 0.55 MB | 02 | kfd（LANDA/MEOW 分支） |
| `AVCodec.dylib` | 0.32 MB | 12 | 魔改包里自带 |
| `FuckInjectRunner` | 0.23 MB | 01 | 魔改包里自带 |
| `CydiaSubstrate.framework.zip` | 0.20 MB | 04 | CydiaSubstrate |
| `ct_bypass` | 0.20 MB | 13 | CoreTrust 绕过工具 |
| `mv` `cp` `chown` `rm` `mkdir` `cat` | 0.05–0.17 MB | 03 | busybox / coreutils 静态编译 |
| `libintl.8` `libxar.1` `libiosexec.1` | 0.10–0.17 MB | 04 | Procursus |
| `install_name_tool` `opainject` `optool` `insert_dylib` | 0.07–0.17 MB | 01 / 13 | cctools / TrollStore |
| `icon.png` `icon@2x.png` `icon@3x.png` | 5–29 KB | 14 | 魔改包的图标 |

合计约 **16.5 MB / 25 个文件**。

## 怎么自己拿

```bash
# 1. 从你手上的魔改 IPA 里直接抽（推荐，版本对得上）
unzip -o AzTuT_1.14_airdropfix.ipa -d aztut
cp aztut/Payload/*.app/{opainject,ldid,ct_bypass,trollstorehelper,FuckKfdHelper,\
FuckInjectRunner,decrypt_helper.dylib,AVCodec.dylib,lib*.dylib,icon*.png,\
cat,chown,cp,mkdir,mv,rm} shared/bin/
cp aztut/Payload/*.app/CydiaSubstrate.framework.zip shared/bin/

# 2. 缺的从上游仓库取
git clone --depth 1 https://github.com/musnm/minis-mod-kit.git raw
cp raw/shared/bin/* shared/bin/

# 3. 从官方发行版取（ldid / opainject / trollstorehelper / ct_bypass 等）
#    Procursus repo: https://apt.procurs.us/
#    TrollStore:     https://github.com/opa334/TrollStore
```

抽完 `ls -l shared/bin` 应该看到 25 个文件，然后 `toolchain/apply.py` 才能拷进 app。

## appex

`shared/appex/AgentWidgetExtension.appex`（22 文件，690 KB）同样是上游带的二进制扩展，
本镜像没有。从魔改 IPA 取：

```bash
cp -R aztut/Payload/*.app/PlugIns/AgentWidgetExtension.appex shared/appex/
```

只影响功能 11（实时活动）。没这个扩展时，`--features 11` 会打印 "缺 …，跳过"，其它功能照常。