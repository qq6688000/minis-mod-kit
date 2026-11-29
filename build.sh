#!/bin/sh
# build.sh — 在 iSH/Alpine 上用 Clang + ld64.lld 交叉编译本仓库的 ObjC 目标
#
#   ./build.sh check         只做语法检查（-fsyntax-only，全部 .m）
#   ./build.sh dylib         编 FuckEngine 模板（含 64KB __DATA,__fuckeng_hk）
#   ./build.sh deb           编完并打成 deb
#
# 依赖：clang、ld64.lld、ldid、dpkg-deb、Apple SDK（默认 /opt/theos/sdks/iPhoneOS16.5.sdk）
set -e

SDK=${SDK:-/opt/theos/sdks/iPhoneOS16.5.sdk}
LD=${LD:-/usr/bin/ld64.lld}
CLANG=${CLANG:-/usr/bin/clang}
MINIOS=${MINIOS:-15.0}
OUT=build

mkdir -p "$OUT"

syntax_check() {
    echo "[*] 语法检查（Swift 文件会被跳过，这里没有 Swift 工具链）"
    for f in $(find . -name '*.m' -not -path './build/*' -not -path './theos/layout/*'); do
        printf '  %-56s' "$f"
        if $CLANG -fsyntax-only -fobjc-arc -fblocks -isysroot "$SDK" \
             -target "arm64-apple-ios$MINIOS" -x objective-c "$f" 2>/tmp/mmk_err.txt; then
            echo OK
        else
            echo FAIL; head -3 /tmp/mmk_err.txt | sed 's/^/      /'
        fi
    done
}

compile_objc() {   # compile_objc <out.o> <src.m>
    $CLANG -arch arm64 -target "arm64-apple-ios$MINIOS" -isysroot "$SDK" \
           -fobjc-arc -fblocks -O2 -c "$2" -o "$1"
}

link_dylib() {     # link_dylib <name> <obj.o>...
    name=$1; shift
    objs="$*"
    $LD -dylib -arch arm64 -platform_version ios "$MINIOS" "$MINIOS" \
        -sysrootroot-unused 2>/dev/null || true
    $LD -dylib -arch arm64 -platform_version ios "$MINIOS" "$MINIOS" \
        -syslibroot "$SDK" -install_name "@rpath/$name.dylib" \
        -framework Foundation -lSystem -L"$SDK/usr/lib" \
        -o "$OUT/$name.dylib" $objs
    ldid -S "$OUT/$name.dylib"
    echo "    -> $OUT/$name.dylib ($(du -h "$OUT/$name.dylib" | cut -f1))"
}

build_engine() {
    echo "[*] 编译 FuckEngine 模板"
    mkdir -p "$OUT/engine"
    compile_objc "$OUT/engine/FuckEngine.o" features/04-hook-compiler/src/Engine/FuckEngine.m
    compile_objc "$OUT/engine/FuckEngineStub.o" features/04-hook-compiler/src/Engine/FuckEngineStub.m
    link_dylib FuckEngine "$OUT/engine/FuckEngine.o" "$OUT/engine/FuckEngineStub.o"
}

build_deb() {
    name=mmk_${VERSION:-1.0.0}
    rm -rf "$OUT/debroot"
    mkdir -p "$OUT/debroot/usr/lib/mmk" "$OUT/debroot/DEBIAN"
    cp "$OUT/FuckEngine.dylib" "$OUT/debroot/usr/lib/mmk/"
    cat > "$OUT/debroot/DEBIAN/control" <<EOF
Package: com.minis.mmk
Name: Minis Mod Kit (FuckEngine template)
Version: ${VERSION:-1.0.0}
Architecture: iphoneos-arm64
Maintainer: qq6688000
Description: FuckEngine hook template dylib, carries __DATA,__fuckeng_hk (64 KB JSON config).
Depiction: https://github.com/qq6688000/minis-mod-kit
Section: Development
EOF
    dpkg-deb -b "$OUT/debroot" "$OUT/$name.deb" >/dev/null
    echo "[*] $OUT/$name.deb"
    dpkg-deb -I "$OUT/$name.deb" | sed -n '4,12p'
    dpkg-deb -c "$OUT/$name.deb" | tail -2
}

case "${1:-check}" in
    check) syntax_check ;;
    dylib) build_engine ;;
    deb)   build_engine; build_deb ;;
    *)     echo "用法: $0 check|dylib|deb"; exit 1 ;;
esac