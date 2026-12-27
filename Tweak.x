#import <Foundation/Foundation.h>
#import <NetworkExtension/NetworkExtension.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <substrate.h>

@interface VMVIPGradeUtils : NSObject
+ (NSUInteger)nextLevel:(NSUInteger)level;
@end

static NSUInteger getMaxVipLevel(void) {
    static NSUInteger maxLevel = 0;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class utils = objc_getClass("VMVIPGradeUtils");
        if (utils && [utils respondsToSelector:@selector(nextLevel:)]) {
            NSUInteger cur = 0;
            for (int i = 0; i < 16; i++) {
                NSUInteger nxt = [utils nextLevel:cur];
                if (nxt == cur || nxt == 0 || nxt == NSNotFound) break;
                cur = nxt;
            }
            if (cur > 0) maxLevel = cur;
        }
        if (maxLevel == 0) maxLevel = 4;
    });
    return maxLevel;
}

%group VPNMaster

%hook VMVIPGradeUtils

+ (BOOL)isVIP { return YES; }
+ (BOOL)isSubVIP { return YES; }
+ (BOOL)isCoreVIP { return YES; }
+ (BOOL)isBonusVIP { return NO; }
+ (NSUInteger)userCurrentVipLevel { return getMaxVipLevel(); }
+ (BOOL)isCancelSubscription { return NO; }
+ (BOOL)isExpiredLessThan:(long long)days { return NO; }

%end

%hook VipHelper

+ (BOOL)isVIP { return YES; }
+ (BOOL)isRenewable { return YES; }
+ (BOOL)canShowVipGuideWithTiming:(id)timing temName:(id)temName { return NO; }
+ (BOOL)isSplashVipGuideEnable { return NO; }

%end

%hook VMUser

- (BOOL)isVIP { return YES; }
- (BOOL)accessible { return YES; }
- (BOOL)isRootDevice { return NO; }

%end

%hook ACUserDeviceInfo

- (BOOL)isRootDevice { return NO; }

%end

%hook VMUserVIPInfo

- (BOOL)isVIP { return YES; }
- (BOOL)isStandardVIP { return YES; }
- (BOOL)vipExpiredDatePassed { return NO; }
- (NSUInteger)vipLevel { return getMaxVipLevel(); }
- (NSDate *)vipExpiredDate { return [NSDate dateWithTimeIntervalSinceNow:315360000.0]; }

%end

%hook ACVPNServerArea

- (BOOL)connectable { return YES; }

%end

%end // VPNMaster

// MARK: - Kiwi VPN (timon.kiwi.vpn / ShadowCoel)

static id patchKiwiUserObj(id obj, int depth) {
    if (depth > 4 || ![obj isKindOfClass:[NSDictionary class]]) return obj;
    NSDictionary *dict = (NSDictionary *)obj;
    if (dict[@"expireTier"] != nil && dict[@"premium"] != nil) {
        NSMutableDictionary *m = [dict mutableCopy];
        m[@"premium"] = @1;
        m[@"tier"] = @1;
        m[@"level"] = @1;
        m[@"expireTier"] = @4102444800000LL;
        return m;
    }
    NSMutableDictionary *m = nil;
    for (id key in @[@"data", @"itemUser", @"user"]) {
        id sub = dict[key];
        if (sub) {
            id patched = patchKiwiUserObj(sub, depth + 1);
            if (patched != sub) {
                if (!m) m = [dict mutableCopy];
                m[key] = patched;
            }
        }
    }
    return m ? m : obj;
}

static NSData *patchKiwiUserData(NSData *data) {
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return data;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    id patched = patchKiwiUserObj(json, 0);
    if (patched != json && [NSJSONSerialization isValidJSONObject:patched]) {
        NSData *outData = [NSJSONSerialization dataWithJSONObject:patched options:0 error:nil];
        if (outData) return outData;
    }
    return data;
}

%group KiwiVPN

%hook NSBundle

- (NSURL *)appStoreReceiptURL {
    NSURL *orig = %orig;
    if (orig && [[NSFileManager defaultManager] fileExistsAtPath:orig.path]) {
        return orig;
    }
    NSString *dummy = [NSTemporaryDirectory() stringByAppendingPathComponent:@"StoreKitReceipt"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dummy]) {
        [@"dummy" writeToFile:dummy atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    return [NSURL fileURLWithPath:dummy];
}

%end

%hook ReceiptUtils

+ (BOOL)verifyReceiptAtPath:(id)path {
    return YES;
}

+ (id)dictionaryWithAppStoreReceipt:(id)path {
    id res = %orig;
    if (res) return res;
    return @{
        @"BundleIdentifier": @"timon.kiwi.vpn",
        @"InApp": @[
            @{
                @"ProductIdentifier": @"timon.kiwi.vpn.1year",
                @"PurchaseDate": [NSDate dateWithTimeIntervalSinceNow:-86400],
                @"SubscriptionExpirationDate": [NSDate dateWithTimeIntervalSinceNow:315360000.0]
            }
        ]
    };
}

%end

%hook NSJSONSerialization

+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id res = %orig;
    return patchKiwiUserObj(res, 0);
}

%end

%hook NSUserDefaults

- (id)objectForKey:(NSString *)defaultName {
    id val = %orig;
    if ([defaultName isEqualToString:@"ITEM_USER"]) {
        return patchKiwiUserData(val);
    }
    return val;
}

- (NSData *)dataForKey:(NSString *)defaultName {
    NSData *val = %orig;
    if ([defaultName isEqualToString:@"ITEM_USER"]) {
        return patchKiwiUserData(val);
    }
    return val;
}

- (void)setObject:(id)value forKey:(NSString *)defaultName {
    if ([defaultName isEqualToString:@"ITEM_USER"]) {
        value = patchKiwiUserData(value);
    }
    %orig(value, defaultName);
}

%end

%end // KiwiVPN

static BOOL (*orig_kiwi_isPremium)(void);
static BOOL hook_kiwi_isPremium(void) {
    return YES;
}

%ctor {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    if ([bid isEqualToString:@"co.allconnected.vpnmaster"]) {
        %init(VPNMaster);
        [NETunnelProviderManager loadAllFromPreferencesWithCompletionHandler:^(NSArray<NETunnelProviderManager *> * _Nullable managers, NSError * _Nullable error) {
            if (error || managers.count > 0) return;
            NETunnelProviderManager *mgr = [[NETunnelProviderManager alloc] init];
            mgr.localizedDescription = @"VPN Proxy Master";
            NETunnelProviderProtocol *proto = [[NETunnelProviderProtocol alloc] init];
            proto.providerBundleIdentifier = @"co.allconnected.vpnmaster.tunnel";
            proto.serverAddress = @"VPN Proxy Master";
            mgr.protocolConfiguration = proto;
            mgr.enabled = YES;
            [mgr saveToPreferencesWithCompletionHandler:nil];
        }];
    } else if ([bid isEqualToString:@"timon.kiwi.vpn"]) {
        %init(KiwiVPN);
        Class ai = objc_getClass("_TtC10ShadowCoel14AppInitializer");
        Method m = ai ? class_getInstanceMethod(ai, @selector(init)) : NULL;
        Dl_info info = {0};
        if (m && dladdr((void *)method_getImplementation(m), &info) && info.dli_fbase) {
            const uint8_t *base = (const uint8_t *)info.dli_fbase;
            if (*(const uint32_t *)(base + 0x130ad8) == 0xD10143FF) {
                MSHookFunction((void *)(base + 0x130ad8), (void *)hook_kiwi_isPremium, (void **)&orig_kiwi_isPremium);
            }
        }
    }
}
