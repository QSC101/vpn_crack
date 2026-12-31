%config(generator=internal)

#import <Foundation/Foundation.h>
#import <NetworkExtension/NetworkExtension.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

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

%hook VMVPNManager

- (BOOL)isVipBanned { return NO; }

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
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"timon.kiwi.vpn";
    return @{
        @"BundleIdentifier": bid,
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
    if ([defaultName isEqualToString:@"BOUGHT_IAP_LOCAL_CHECK"] || [defaultName isEqualToString:@"BOUGHT_IAP"]) {
        return @1;
    }
    id val = %orig;
    if ([defaultName isEqualToString:@"ITEM_USER"]) {
        return patchKiwiUserData(val);
    }
    return val;
}

- (NSInteger)integerForKey:(NSString *)defaultName {
    if ([defaultName isEqualToString:@"BOUGHT_IAP_LOCAL_CHECK"] || [defaultName isEqualToString:@"BOUGHT_IAP"]) {
        return 1;
    }
    return %orig;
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

// MARK: - VPN Super (mobi.mobilejump.freevpn)

static NSDictionary *vpnSuperFakeReceiptEntry(void) {
    return @{
        @"quantity": @"1",
        @"product_id": @"mobi.mobilejump.freevpn.003",
        @"transaction_id": @"1000000999999999",
        @"original_transaction_id": @"1000000999999999",
        @"purchase_date": @"2025-01-01 00:00:00 Etc/GMT",
        @"purchase_date_ms": @"1735689600000",
        @"purchase_date_pst": @"2024-12-31 16:00:00 America/Los_Angeles",
        @"original_purchase_date": @"2025-01-01 00:00:00 Etc/GMT",
        @"original_purchase_date_ms": @"1735689600000",
        @"original_purchase_date_pst": @"2024-12-31 16:00:00 America/Los_Angeles",
        @"expires_date": @"2099-01-01 00:00:00 Etc/GMT",
        @"expires_date_ms": @"4102444800000",
        @"expires_date_pst": @"2098-12-31 16:00:00 America/Los_Angeles",
        @"web_order_line_item_id": @"1000000999999998",
        @"is_trial_period": @"false",
        @"is_in_intro_offer_period": @"false",
        @"in_app_ownership_type": @"PURCHASED"
    };
}

static NSDictionary *vpnSuperFakeVerifyReceiptDict(NSDictionary *existingReceipt) {
    NSDictionary *entry = vpnSuperFakeReceiptEntry();
    NSMutableDictionary *receiptInfo = existingReceipt ? [existingReceipt mutableCopy] : [NSMutableDictionary dictionary];
    long long nowMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
    NSString *nowMsStr = [NSString stringWithFormat:@"%lld", nowMs];
    NSString *mainBid = [[NSBundle mainBundle] bundleIdentifier];
    receiptInfo[@"bundle_id"] = mainBid.length ? mainBid : @"mobi.mobilejump.freevpn";
    receiptInfo[@"receipt_type"] = @"Production";
    if (!receiptInfo[@"adam_id"]) receiptInfo[@"adam_id"] = @1370293473;
    if (!receiptInfo[@"app_item_id"]) receiptInfo[@"app_item_id"] = @1370293473;
    if (!receiptInfo[@"application_version"]) receiptInfo[@"application_version"] = @"1223081213";
    if (!receiptInfo[@"original_application_version"]) receiptInfo[@"original_application_version"] = @"210827";
    if (!receiptInfo[@"original_purchase_date_ms"]) receiptInfo[@"original_purchase_date_ms"] = @"1631115432000";
    if (!receiptInfo[@"receipt_creation_date_ms"]) receiptInfo[@"receipt_creation_date_ms"] = nowMsStr;
    if (!receiptInfo[@"request_date_ms"]) receiptInfo[@"request_date_ms"] = nowMsStr;
    receiptInfo[@"in_app"] = @[entry];
    return @{
        @"status": @0,
        @"environment": @"Production",
        @"receipt": receiptInfo,
        @"latest_receipt": @"e30=",
        @"latest_receipt_info": @[entry],
        @"pending_renewal_info": @[
            @{
                @"auto_renew_product_id": @"mobi.mobilejump.freevpn.003",
                @"product_id": @"mobi.mobilejump.freevpn.003",
                @"original_transaction_id": @"1000000999999999",
                @"auto_renew_status": @"1"
            }
        ]
    };
}

static id patchVPNSuperObj(id obj, int depth) {
    if (depth > 5) return obj;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)obj;
        NSMutableDictionary *m = nil;
        if (dict[@"status"] != nil && [dict[@"receipt"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *r = dict[@"receipt"];
            NSString *bid = r[@"bundle_id"];
            NSString *mainBid = [[NSBundle mainBundle] bundleIdentifier];
            if (!bid || [bid isEqualToString:@"mobi.mobilejump.freevpn"] || (mainBid.length && [bid isEqualToString:mainBid])) {
                return vpnSuperFakeVerifyReceiptDict(r);
            }
        }
        if (dict[@"paid_access_levels"] != nil || dict[@"profile_id"] != nil) {
            m = [dict mutableCopy];
            NSDictionary *lvl = @{
                @"id": @"premium",
                @"is_active": @YES,
                @"is_lifetime": @NO,
                @"is_refund": @NO,
                @"is_in_grace_period": @NO,
                @"will_renew": @YES,
                @"vendor_product_id": @"mobi.mobilejump.freevpn.003",
                @"store": @"app_store",
                @"activated_at": @"2025-01-01T00:00:00.000Z",
                @"renewed_at": @"2025-01-01T00:00:00.000Z",
                @"expires_at": @"2099-01-01T00:00:00.000Z"
            };
            m[@"paid_access_levels"] = @{@"premium": lvl};
            NSDictionary *sub = @{
                @"store": @"app_store",
                @"vendor_product_id": @"mobi.mobilejump.freevpn.003",
                @"vendor_transaction_id": @"1000000999999999",
                @"vendor_original_transaction_id": @"1000000999999999",
                @"is_active": @YES,
                @"is_lifetime": @NO,
                @"is_sandbox": @NO,
                @"will_renew": @YES,
                @"is_in_grace_period": @NO,
                @"is_refund": @NO,
                @"activated_at": @"2025-01-01T00:00:00.000Z",
                @"renewed_at": @"2025-01-01T00:00:00.000Z",
                @"starts_at": @"2025-01-01T00:00:00.000Z",
                @"expires_at": @"2099-01-01T00:00:00.000Z"
            };
            m[@"subscriptions"] = @{@"mobi.mobilejump.freevpn.003": sub};
        }
        for (NSString *k in @[@"is_premium", @"isPremium", @"isVip", @"is_vip"]) {
            if (dict[k] != nil) {
                if (!m) m = [dict mutableCopy];
                m[k] = @YES;
            }
        }
        for (NSString *k in @[@"data", @"attributes", @"profile", @"user", @"account", @"v"]) {
            id sub = (m ? m[k] : dict[k]);
            if (sub) {
                id patched = patchVPNSuperObj(sub, depth + 1);
                if (patched != sub) {
                    if (!m) m = [dict mutableCopy];
                    m[k] = patched;
                }
            }
        }
        return m ? m : obj;
    }
    return obj;
}

@interface VPNSuperReceiptURLProtocol : NSURLProtocol
@end

@implementation VPNSuperReceiptURLProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSString *host = request.URL.host.lowercaseString;
    NSString *path = request.URL.path.lowercaseString;
    if (host && path && [host containsString:@"itunes.apple.com"] && [path containsString:@"verifyreceipt"]) {
        if (![NSURLProtocol propertyForKey:@"VPNSuperHandled" inRequest:request]) {
            return YES;
        }
    }
    return NO;
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSDictionary *payload = vpnSuperFakeVerifyReceiptDict(nil);
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                                          statusCode:200
                                                         HTTPVersion:@"HTTP/1.1"
                                                        headerFields:@{@"Content-Type": @"application/json"}];
    [self.client URLProtocol:self didReceiveResponse:resp cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (jsonData) {
        [self.client URLProtocol:self didLoadData:jsonData];
    }
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {
}

@end

%group VPNSuper

%hook NSBundle

- (NSURL *)appStoreReceiptURL {
    NSURL *orig = %orig;
    if (orig && [[NSFileManager defaultManager] fileExistsAtPath:orig.path]) {
        NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:orig.path error:nil];
        if (attrs && [attrs fileSize] > 0) {
            return orig;
        }
    }
    NSString *dummy = [NSTemporaryDirectory() stringByAppendingPathComponent:@"StoreKitReceipt"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dummy]) {
        [@"dummy_receipt" writeToFile:dummy atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    return [NSURL fileURLWithPath:dummy];
}

%end

%hook NSJSONSerialization

+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id res = %orig;
    return patchVPNSuperObj(res, 0);
}

%end

static void ensureReceiptProtocolOnConfig(NSURLSessionConfiguration *cfg) {
    if (!cfg) return;
    NSMutableArray *protos = cfg.protocolClasses ? [cfg.protocolClasses mutableCopy] : [NSMutableArray array];
    if (![protos containsObject:[VPNSuperReceiptURLProtocol class]]) {
        [protos insertObject:[VPNSuperReceiptURLProtocol class] atIndex:0];
        cfg.protocolClasses = protos;
    }
}

%hook NSURLSessionConfiguration

+ (NSURLSessionConfiguration *)defaultSessionConfiguration {
    NSURLSessionConfiguration *cfg = %orig;
    ensureReceiptProtocolOnConfig(cfg);
    return cfg;
}

+ (NSURLSessionConfiguration *)ephemeralSessionConfiguration {
    NSURLSessionConfiguration *cfg = %orig;
    ensureReceiptProtocolOnConfig(cfg);
    return cfg;
}

%end

%hook NSURLSession

+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration {
    ensureReceiptProtocolOnConfig(configuration);
    return %orig;
}

+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id<NSURLSessionDelegate>)delegate delegateQueue:(NSOperationQueue *)queue {
    ensureReceiptProtocolOnConfig(configuration);
    return %orig;
}

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error))completionHandler {
    NSString *urlStr = request.URL.absoluteString.lowercaseString;
    if (completionHandler && urlStr && [urlStr containsString:@"itunes.apple.com/verifyreceipt"]) {
        NSDictionary *payload = vpnSuperFakeVerifyReceiptDict(nil);
        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type": @"application/json"}];
        void (^wrapped)(NSData *, NSURLResponse *, NSError *) = ^(NSData *d, NSURLResponse *r, NSError *e) {
            completionHandler(jsonData, resp, nil);
        };
        return %orig(request, wrapped);
    }
    return %orig;
}

%end

%end // VPNSuper

static BOOL (*orig_kiwi_isPremium)(void);
static BOOL hook_kiwi_isPremium(void) {
    return YES;
}

typedef void (*MSHookFunction_t)(void *symbol, void *replace, void **result);

static BOOL matchesApp(NSString *bid, NSString *expectedBid, const char *markerClass) {
    if (bid && ([bid isEqualToString:expectedBid] || [bid hasPrefix:[expectedBid stringByAppendingString:@"."]])) {
        return YES;
    }
    return markerClass ? (objc_getClass(markerClass) != Nil) : NO;
}

%ctor {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    if (matchesApp(bid, @"co.allconnected.vpnmaster", "VMVIPGradeUtils")) {
        %init(VPNMaster);
        [NETunnelProviderManager loadAllFromPreferencesWithCompletionHandler:^(NSArray<NETunnelProviderManager *> * _Nullable managers, NSError * _Nullable error) {
            for (NETunnelProviderManager *mgr in managers) {
                if ([mgr.protocolConfiguration.serverAddress isEqualToString:@"VPN Proxy Master"]) {
                    [mgr removeFromPreferencesWithCompletionHandler:nil];
                }
            }
        }];
    } else if (matchesApp(bid, @"timon.kiwi.vpn", "ReceiptUtils") || objc_getClass("_TtC10ShadowCoel14AppInitializer") != Nil) {
        %init(KiwiVPN);
        MSHookFunction_t mshook = (MSHookFunction_t)dlsym(RTLD_DEFAULT, "MSHookFunction");
        if (mshook) {
            Class ai = objc_getClass("_TtC10ShadowCoel14AppInitializer");
            Method m = ai ? class_getInstanceMethod(ai, @selector(init)) : NULL;
            Dl_info info = {0};
            if (m && dladdr((void *)method_getImplementation(m), &info) && info.dli_fbase) {
                const uint8_t *base = (const uint8_t *)info.dli_fbase;
                if (*(const uint32_t *)(base + 0x130ad8) == 0xD10143FF) {
                    mshook((void *)(base + 0x130ad8), (void *)hook_kiwi_isPremium, (void **)&orig_kiwi_isPremium);
                }
            }
        }
    } else if (matchesApp(bid, @"mobi.mobilejump.freevpn", "_TtC8Services18PremiumServiceImpl") || objc_getClass("Adapty") != Nil) {
        [NSURLProtocol registerClass:[VPNSuperReceiptURLProtocol class]];
        %init(VPNSuper);
    }
}
