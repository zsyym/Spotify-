#import "SCUser.h"

NSNotificationName const SCProfileDidChange = @"SCProfileDidChange";
@implementation SCUser

#pragma mark - Public Methods

+ (SCUser *)current {
    static SCUser *user;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        user = [SCUser new];
        user->_nickname = [NSUserDefaults.standardUserDefaults stringForKey:@"SCLocalProfileName"] ?: @"Guest";
        user->_displayIdentity = @"Guest · Local profile";
    });
    return user;
}

- (void)applyAccount:(NSDictionary *)account {
    NSString *username = account[@"username"];
    if (username.length) {
        NSString *nickname = account[@"nickname"];
        _nickname = [nickname isKindOfClass:NSString.class] && nickname.length ? nickname.copy : username.copy;
    } else {
        _nickname = [NSUserDefaults.standardUserDefaults stringForKey:@"SCLocalProfileName"] ?: @"Guest";
    }
    _displayIdentity = username ? [@"@" stringByAppendingString:username] : @"Guest · Local profile";
    _photo = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SCProfileDidChange object:self];
}

+ (NSString *)trimmedName:(NSString *)name {
    return [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

+ (BOOL)isValidName:(NSString *)name {
    NSString *value = [self trimmedName:name];
    __block NSUInteger count = 0;
    [value enumerateSubstringsInRange:NSMakeRange(0, value.length)
                              options:NSStringEnumerationByComposedCharacterSequences
                           usingBlock:^(NSString *s, NSRange r, NSRange enclosing, BOOL *stop) {
                               *stop = ++count > 30;
                           }];
    return count > 0 && count <= 30;
}

- (void)saveName:(NSString *)name photo:(UIImage *)photo {
    if (![SCUser isValidName:name])
        return;
    _nickname = [[SCUser trimmedName:name] copy];
    _photo = photo;
    if (![_displayIdentity hasPrefix:@"@"])
        [NSUserDefaults.standardUserDefaults setObject:_nickname forKey:@"SCLocalProfileName"];
    [NSNotificationCenter.defaultCenter postNotificationName:SCProfileDidChange object:self];
}
@end
