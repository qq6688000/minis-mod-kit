//
//  FuckEngine.m
//  Reverse/Hook/Engine
//
//  运行在**目标进程**里的 hook 引擎。由 hook_compile 产出的 dylib 携带配置：
//    __DATA,__fuckeng_hk  (64KB JSON，由 HookConfigBuilder 写入)
//
//  契约（来自魔改版字符串）：
//    hookType: logMethod | returnConstant | blockMethod | modifyProperty |
//              flexOverride | methodSwizzle
//    每个 hook: className / methodName / isClassMethod / returnValue / property
//
//  实现边界（重要）：
//    配置文件是数据，不是代码。除 logMethod / returnConstant / modifyProperty /
//    methodSwizzle 外，blockMethod 与 flexOverride 在纯数据驱动下只能映射成固定行为
//    （见下），无法执行任意表达式。要更强的能力，请把逻辑编进引擎本体。
//
//  构建（已验证可用，iSH/Alpine + Apple SDK + ld64.lld）：
//    clang -arch arm64 -target arm64-apple-ios15.0 \
//          -isysroot <iPhoneOS?.sdk> -fobjc-arc -fblocks -O2 -c FuckEngine.m -o FuckEngine.o
//    ld64.lld -dylib -arch arm64 -platform_version ios 15.0 15.0 \
//          -syslibroot <SDK> -install_name @rpath/FuckEngine.dylib \
//          -framework Foundation -lSystem -L<SDK>/usr/lib \
//          -o FuckEngine.dylib FuckEngine.o FuckEngineStub.o
//    ldid -S FuckEngine.dylib
//
//  GPL-3.0
//

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#import <stdarg.h>

// 注意：getsectiondata 接受 C 字符串，不能是 NSString 字面量（会导致 link error / 语法错误）
static const char *const kEngineSectionName = "__fuckeng_hk";
static const char *const kEngineSegmentName = "__DATA";

static NSMutableDictionary<NSString *, NSValue *> *gOriginals;   // "Class.sel" -> IMP
static NSMutableArray<NSString *> *gLog;

static void FuckEngineLog(NSString *format, ...) {
    va_list ap; va_start(ap, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    if (!gLog) gLog = [NSMutableArray array];
    [gLog addObject:line];
    NSLog(@"[FuckEngine] %@", line);
}

#pragma mark - 定位自身 section

static BOOL FuckEngineReadConfig(NSData **outData) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const struct mach_header *raw = _dyld_get_image_header(i);
        if (raw == NULL || raw->magic != MH_MAGIC_64) continue;
        const struct mach_header_64 *candidate = (const struct mach_header_64 *)raw;
        unsigned long size = 0;
        const uint8_t *section = getsectiondata(candidate, kEngineSegmentName,
                                                kEngineSectionName, &size);
        if (section && size > 0) {
            *outData = [NSData dataWithBytes:section length:size];
            return YES;
        }
    }
    return NO;
}

#pragma mark - 返回值

/// 给标量返回值构造一个 block（imp_implementationWithBlock 需要精确签名）
static IMP FuckEngineMakeConstantIMP(NSString *raw, const char *typeEncoding) {
    char type = typeEncoding ? typeEncoding[0] : '@';
    switch (type) {
        case '@':
        case '#': {
            id value = raw.length ? raw : nil;
            return imp_implementationWithBlock(^id(id _self, ...) { return value; });
        }
        case 'c': case 'B': {
            BOOL value = raw.boolValue;
            return imp_implementationWithBlock(^BOOL(id _self, ...) { return value; });
        }
        case 'i': case 's': case 'I': case 'S': {
            int value = raw.intValue;
            return imp_implementationWithBlock(^int(id _self, ...) { return value; });
        }
        case 'q': case 'l': case 'Q': case 'L': {
            long long value = raw.longLongValue;
            return imp_implementationWithBlock(^long long(id _self, ...) { return value; });
        }
        case 'f': {
            float value = raw.floatValue;
            return imp_implementationWithBlock(^float(id _self, ...) { return value; });
        }
        case 'd': {
            double value = raw.doubleValue;
            return imp_implementationWithBlock(^double(id _self, ...) { return value; });
        }
        default: {
            id value = raw.length ? raw : nil;
            return imp_implementationWithBlock(^id(id _self, ...) { return value; });
        }
    }
}

#pragma mark - 应用单个 hook

static void FuckEngineApplyHook(NSDictionary *hook) {
    NSString *className = hook[@"className"];
    NSString *methodName = hook[@"methodName"];
    NSString *hookType = hook[@"hookType"] ?: @"methodSwizzle";
    BOOL isClassMethod = [hook[@"isClassMethod"] boolValue];

    Class cls = objc_getClass(className.UTF8String);
    if (!cls) { FuckEngineLog(@"类不存在: %@", className); return; }

    SEL selector = NSSelectorFromString(methodName);
    Method method = isClassMethod ? class_getClassMethod(cls, selector)
                                  : class_getInstanceMethod(cls, selector);
    if (!method) { FuckEngineLog(@"方法不存在: %@ %@ %@",
                                 className, isClassMethod ? @"+" : @"-", methodName); return; }

    NSString *key = [NSString stringWithFormat:@"%@.%@%@", className, isClassMethod ? @"+" : @"-", methodName];
    if (!gOriginals) gOriginals = [NSMutableDictionary dictionary];

    char *returnType = method_copyReturnType(method);

    if ([hookType isEqualToString:@"returnConstant"]) {
        gOriginals[key] = [NSValue valueWithPointer:method_getImplementation(method)];
        method_setImplementation(method, FuckEngineMakeConstantIMP(hook[@"returnValue"] ?: @"", returnType));
        FuckEngineLog(@"+ returnConstant %@ -> %@", key, hook[@"returnValue"]);
    }
    else if ([hookType isEqualToString:@"modifyProperty"]) {
        NSString *property = hook[@"property"] ?: methodName;
        NSString *value = hook[@"returnValue"] ?: @"";
        gOriginals[key] = [NSValue valueWithPointer:method_getImplementation(method)];
        method_setImplementation(method, FuckEngineMakeConstantIMP(value, returnType));
        FuckEngineLog(@"+ modifyProperty %@ (%@) -> %@", key, property, value);
    }
    else if ([hookType isEqualToString:@"blockMethod"]) {
        // 数据驱动下只能"吞掉"：返回零值
        gOriginals[key] = [NSValue valueWithPointer:method_getImplementation(method)];
        method_setImplementation(method, FuckEngineMakeConstantIMP(nil, returnType));
        FuckEngineLog(@"+ blockMethod %@ -> 返回零值", key);
    }
    else if ([hookType isEqualToString:@"flexOverride"] || [hookType isEqualToString:@"logMethod"]
             || [hookType isEqualToString:@"methodSwizzle"]) {
        // 统一用 swizzle 包一层：打印调用。纯 block 无法安全转发可变参数，
        // 所以这里只做可观测替换，需要保序调用请把逻辑写进引擎本体。
        gOriginals[key] = [NSValue valueWithPointer:method_getImplementation(method)];
        id block = ^id(id _self, ...) {
            FuckEngineLog(@"call %@", key);
            return nil;
        };
        method_setImplementation(method, imp_implementationWithBlock(block));
        FuckEngineLog(@"+ %@ %@", hookType, key);
    }
    else {
        FuckEngineLog(@"未知 hookType: %@", hookType);
    }

    free(returnType);
}

#pragma mark - 入口

__attribute__((constructor))
static void FuckEngineInitialize(void) {
    @autoreleasepool {
        NSData *configData = nil;
        if (!FuckEngineReadConfig(&configData) || configData.length == 0) {
            FuckEngineLog(@"未找到 __DATA,__fuckeng_hk");
            return;
        }

        // section 尾部补的是 0，先截断到第一个 0
        const uint8_t *bytes = configData.bytes;
        NSUInteger length = 0;
        while (length < configData.length && bytes[length] != 0) length++;
        NSData *trimmed = [configData subdataWithRange:NSMakeRange(0, length)];

        id json = [NSJSONSerialization JSONObjectWithData:trimmed options:0 error:NULL];
        NSArray *hooks = nil;
        if ([json isKindOfClass:[NSDictionary class]]) hooks = json[@"hooks"];
        else if ([json isKindOfClass:[NSArray class]]) hooks = json;

        if (![hooks isKindOfClass:[NSArray class]] || hooks.count == 0) {
            FuckEngineLog(@"配置为空或格式错误");
            return;
        }

        FuckEngineLog(@"加载 %lu 条 hook", (unsigned long)hooks.count);
        for (NSDictionary *hook in hooks) {
            if ([hook isKindOfClass:[NSDictionary class]]) FuckEngineApplyHook(hook);
        }
    }
}