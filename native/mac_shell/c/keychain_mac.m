/* Generic passwords in the user's login keychain. ARC only. Nothing here keeps or logs a secret.
 *
 * The data protection keychain would enforce "this device only", but it needs an entitlement that
 * an ad-hoc signed build cannot have. The login keychain is a local file that iCloud does not
 * sync; both wishes are still written down, and macOS ignores the second one there. */
#include "mac_shell.h"

#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <string.h>

#if !__has_feature(objc_arc)
#error "keychain_mac.m must be compiled with -fobjc-arc"
#endif

static int32_t result_of(OSStatus status) {
    switch (status) {
    case errSecSuccess: return CRASTU_SHELL_OK;
    case errSecItemNotFound: return CRASTU_SHELL_NOT_FOUND;
    case errSecAuthFailed:
    case errSecUserCanceled:
    case errSecInteractionNotAllowed:
    case errSecNoAccessForItem:
    case errSecMissingEntitlement: return CRASTU_SHELL_REFUSED;
    default: return CRASTU_SHELL_FAILED;
    }
}

/* What names one item, or nil when a part is not text. */
static NSMutableDictionary *_Nullable query_for(const uint8_t *service, size_t service_len,
                                                const uint8_t *name, size_t name_len) {
    if (service == NULL || service_len == 0 || name == NULL || name_len == 0) return nil;
    NSString *serviceText = [[NSString alloc] initWithBytes:service length:service_len encoding:NSUTF8StringEncoding];
    NSString *nameText = [[NSString alloc] initWithBytes:name length:name_len encoding:NSUTF8StringEncoding];
    if (serviceText == nil || nameText == nil) return nil;
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    query[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
    query[(__bridge id)kSecAttrService] = serviceText;
    query[(__bridge id)kSecAttrAccount] = nameText;
    query[(__bridge id)kSecAttrSynchronizable] = @NO;
    return query;
}

int32_t crastu_shell_secret_get(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len,
                                uint8_t *out, size_t cap, uint64_t *len) {
    *len = 0;
    @autoreleasepool {
        NSMutableDictionary *query = query_for(service, service_len, name, name_len);
        if (query == nil) return CRASTU_SHELL_FAILED;
        query[(__bridge id)kSecReturnData] = @YES;
        query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
        CFTypeRef found = NULL;
        OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &found);
        id value = CFBridgingRelease(found);
        if (status != errSecSuccess) return result_of(status);
        /* An empty secret can come back without data. */
        if (value == nil) return CRASTU_SHELL_OK;
        if (![value isKindOfClass:[NSData class]]) return CRASTU_SHELL_FAILED;
        NSData *data = value;
        if (data.length > cap || (data.length > 0 && out == NULL)) return CRASTU_SHELL_FAILED;
        if (data.length > 0) memcpy(out, data.bytes, data.length);
        *len = data.length;
        return CRASTU_SHELL_OK;
    }
}

int32_t crastu_shell_secret_set(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len,
                                const uint8_t *secret, size_t secret_len) {
    @autoreleasepool {
        NSMutableDictionary *query = query_for(service, service_len, name, name_len);
        if (query == nil || (secret == NULL && secret_len > 0)) return CRASTU_SHELL_FAILED;
        NSData *data = secret_len > 0 ? [NSData dataWithBytes:secret length:secret_len] : [NSData data];
        NSDictionary *change = @{(__bridge id)kSecValueData : data};
        OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)change);
        if (status == errSecItemNotFound) {
            NSMutableDictionary *item = [query mutableCopy];
            item[(__bridge id)kSecValueData] = data;
            item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
            status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
            /* Another thread added it in between. */
            if (status == errSecDuplicateItem) {
                status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)change);
            }
        }
        return result_of(status);
    }
}

int32_t crastu_shell_secret_delete(const uint8_t *service, size_t service_len, const uint8_t *name, size_t name_len) {
    @autoreleasepool {
        NSMutableDictionary *query = query_for(service, service_len, name, name_len);
        if (query == nil) return CRASTU_SHELL_FAILED;
        return result_of(SecItemDelete((__bridge CFDictionaryRef)query));
    }
}
