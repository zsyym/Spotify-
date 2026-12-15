#import "SCRegistrationFormModel.h"
@implementation SCRegistrationFormModel

#pragma mark - Getters

- (NSString *)validationMessage {
    if (!self.username.length)
        return @"Enter a username.";
    if (![[NSPredicate predicateWithFormat:@"SELF MATCHES %@", @"[a-zA-Z0-9_.-]{3,24}"]
            evaluateWithObject:self.username])
        return @"Use 3–24 letters (A–Z), numbers, dots, underscores or hyphens.";
    NSUInteger length = [self.password lengthOfBytesUsingEncoding:NSUTF32LittleEndianStringEncoding] / 4;
    if (length < 6 || length > 128)
        return @"Use a password with 6–128 characters.";
    return self.email.length ? self.emailValidationMessage : nil;
}

- (NSString *)emailValidationMessage {
    if (!self.email.length)
        return @"Enter your email address.";
    if ([self.email rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound)
        return @"Your email address can’t contain spaces.";
    NSArray<NSString *> *parts = [self.email componentsSeparatedByString:@"@"];
    if (parts.count != 2 || !parts.firstObject.length || !parts.lastObject.length || self.email.length > 254)
        return @"Enter an email address like name@example.com.";
    NSString *local = parts.firstObject;
    NSCharacterSet *localCharacters =
        [NSCharacterSet characterSetWithCharactersInString:
                            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.!#$%&'*+-/=?^_`{|}~"];
    if (local.length > 64 || [local hasPrefix:@"."] || [local hasSuffix:@"."] || [local containsString:@".."] ||
        [local rangeOfCharacterFromSet:localCharacters.invertedSet].location != NSNotFound)
        return @"Check the part before the @ symbol.";
    NSArray<NSString *> *labels = [parts.lastObject componentsSeparatedByString:@"."];
    if (labels.count < 2)
        return @"Include a complete domain, like example.com.";
    NSCharacterSet *domainCharacters = [NSCharacterSet
        characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"];
    for (NSString *label in labels) {
        if (!label.length || label.length > 63 || [label hasPrefix:@"-"] || [label hasSuffix:@"-"] ||
            [label rangeOfCharacterFromSet:domainCharacters.invertedSet].location != NSNotFound)
            return @"Check the domain after the @ symbol.";
    }
    NSCharacterSet *letters =
        [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"];
    if (labels.lastObject.length < 2 ||
        [labels.lastObject rangeOfCharacterFromSet:letters.invertedSet].location != NSNotFound)
        return @"Check the ending of your email address.";
    return nil;
}
@end
