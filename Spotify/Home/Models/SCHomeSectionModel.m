#import "SCHomeSectionModel.h"

@implementation SCHomeSectionModel

#pragma mark - Lifecycle

- (instancetype)initWithTitle:(NSString *)title kind:(SCHomeSectionKind)kind items:(NSArray<id<SCMusicItem>> *)items {
    return [self initWithTitle:title kind:kind items:items loading:NO error:nil];
}

- (instancetype)initWithTitle:(NSString *)title
                         kind:(SCHomeSectionKind)kind
                        items:(NSArray<id<SCMusicItem>> *)items
                      loading:(BOOL)loading
                        error:(NSError *)error {
    if ((self = [super init])) {
        _loading = loading;
        _error = error;
        _title = [title copy];
        _kind = kind;
        _items = [items copy];
    }
    return self;
}

@end
