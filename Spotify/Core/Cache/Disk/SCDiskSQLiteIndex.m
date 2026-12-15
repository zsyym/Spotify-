#import "SCDiskSQLiteIndex.h"
#import <sqlite3.h>

@interface SCDiskSQLiteIndex ()
@property (nonatomic, assign) sqlite3 *database;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSValue *> *statements;
@end

static NSData *SCColumnData(sqlite3_stmt *statement, int column) {
    if (sqlite3_column_type(statement, column) == SQLITE_NULL)
        return nil;
    return [NSData dataWithBytes:sqlite3_column_blob(statement, column) length:sqlite3_column_bytes(statement, column)];
}
static NSString *SCColumnString(sqlite3_stmt *statement, int column) {
    const unsigned char *bytes = sqlite3_column_text(statement, column);
    return bytes ? [[NSString alloc] initWithBytes:bytes
                                            length:sqlite3_column_bytes(statement, column)
                                          encoding:NSUTF8StringEncoding]
                 : nil;
}

@implementation SCDiskSQLiteIndex

#pragma mark - Lifecycle

- (instancetype)initWithURL:(NSURL *)url {
    if ((self = [super init])) {
        _statements = [NSMutableDictionary new];
        int code = [self openURL:url];
        if (code != SQLITE_OK) {
            [self closeDatabase];
            // 仅确认损坏时重建，锁冲突和空间不足不能触发删库。
            if (code != SQLITE_CORRUPT && code != SQLITE_NOTADB)
                return nil;
            for (NSString *suffix in @[ @"", @"-wal", @"-shm", @"-journal" ]) {
                [NSFileManager.defaultManager removeItemAtPath:[url.path stringByAppendingString:suffix] error:nil];
            }
            if ([self openURL:url] != SQLITE_OK)
                return nil;
        }
    }
    return self;
}

- (void)dealloc {
    [self closeDatabase];
}

#pragma mark - Public Methods

- (NSArray *)allMetadata {
    return [self entriesWithSuffix:@"" bindings:@[]];
}

- (NSArray *)oldestEntries {
    return [self entriesWithSuffix:@" ORDER BY last_access_time,rowid LIMIT 64" bindings:@[]];
}

- (NSArray *)expiredEntriesAtTime:(NSTimeInterval)now {
    return [self entriesWithSuffix:@" WHERE expiration_time>0 AND (expiration_time<=? OR created_time>?) LIMIT 64"
                          bindings:@[ @(now), @(now + SCDiskClockRollbackTolerance) ]];
}

- (SCDiskStorageMetadata *)metadataForKey:(NSString *)key {
    return [self entriesWithSuffix:@" WHERE key=?" bindings:@[ key ]].firstObject;
}

- (NSData *)inlineDataForKey:(NSString *)key {
    __block NSData *data;
    [self execute:@"SELECT inline_data FROM cache_entries WHERE key=?"
         bindings:@[ key ]
              row:^(sqlite3_stmt *stmt) {
                  data = SCColumnData(stmt, 0);
              }];
    return data;
}

- (BOOL)saveMetadata:(SCDiskStorageMetadata *)metadata inlineData:(NSData *)data {
    return [self execute:@"INSERT OR REPLACE INTO "
                         @"cache_entries(key,filename,size,created_time,last_access_time,expiration_time,extended_data,"
                         @"inline_data) VALUES(?,?,?,?,?,?,?,?)"
                bindings:@[
                    metadata.key,
                    metadata.filename ?: NSNull.null,
                    @(metadata.size),
                    @(metadata.createdTime),
                    @(metadata.lastAccessTime),
                    @(metadata.expirationTime),
                    metadata.extendedData ?: NSNull.null,
                    data ?: NSNull.null
                ]
                     row:nil];
}

- (BOOL)removeKey:(NSString *)key {
    return [self execute:@"DELETE FROM cache_entries WHERE key=?" bindings:@[ key ] row:nil];
}

- (BOOL)removeAll {
    BOOL success = [self execute:@"DELETE FROM cache_entries" bindings:@[] row:nil];
    if (success) {
        sqlite3_exec(self.database, "VACUUM", NULL, NULL, NULL);
        sqlite3_wal_checkpoint_v2(self.database, NULL, SQLITE_CHECKPOINT_TRUNCATE, NULL, NULL);
    }
    return success;
}

- (void)touchKey:(NSString *)key atTime:(NSTimeInterval)now {
    [self execute:@"UPDATE cache_entries SET last_access_time=? WHERE key=?" bindings:@[ @(now), key ] row:nil];
}

- (NSUInteger)totalSize {
    return [self scalar:@"SELECT sum(size) FROM cache_entries"];
}

- (NSUInteger)totalCount {
    return [self scalar:@"SELECT count(*) FROM cache_entries"];
}

#pragma mark - Private Methods

- (int)openURL:(NSURL *)url {
    int code = sqlite3_open(url.fileSystemRepresentation, &_database);
    if (code != SQLITE_OK)
        return code;
    sqlite3_busy_timeout(_database, 1000);
    const char *schema =
        "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;"
        "CREATE TABLE IF NOT EXISTS cache_entries(key TEXT PRIMARY KEY NOT NULL,filename TEXT,size INTEGER NOT NULL,"
        "created_time REAL NOT NULL,last_access_time REAL NOT NULL,expiration_time REAL NOT NULL,extended_data "
        "BLOB,inline_data BLOB);"
        "CREATE INDEX IF NOT EXISTS idx_cache_last_access ON cache_entries(last_access_time);"
        "CREATE INDEX IF NOT EXISTS idx_cache_expiration ON cache_entries(expiration_time);";
    code = sqlite3_exec(_database, schema, NULL, NULL, NULL);
    if (code != SQLITE_OK)
        return code;
    sqlite3_stmt *check = NULL;
    code = sqlite3_prepare_v2(_database, "PRAGMA quick_check(1)", -1, &check, NULL);
    if (code != SQLITE_OK)
        return code;
    code = sqlite3_step(check);
    if (code == SQLITE_ROW)
        code = [SCColumnString(check, 0) isEqualToString:@"ok"] ? SQLITE_OK : SQLITE_CORRUPT;
    sqlite3_finalize(check);
    return code;
}

- (void)closeDatabase {
    for (NSValue *value in _statements.allValues)
        sqlite3_finalize(value.pointerValue);
    [_statements removeAllObjects];
    sqlite3_close(_database);
    _database = NULL;
}

- (NSArray *)entriesWithSuffix:(NSString *)suffix bindings:(NSArray *)bindings {
    NSMutableArray *entries = [NSMutableArray new];
    NSString *sql =
        [@"SELECT key,filename,size,created_time,last_access_time,expiration_time,extended_data FROM cache_entries"
            stringByAppendingString:suffix];
    BOOL success =
        [self execute:sql
             bindings:bindings
                  row:^(sqlite3_stmt *stmt) {
                      NSString *key = SCColumnString(stmt, 0);
                      if (key)
                          [entries addObject:[[SCDiskStorageMetadata alloc] initWithKey:key
                                                                               filename:SCColumnString(stmt, 1)
                                                                                   size:sqlite3_column_int64(stmt, 2)
                                                                            createdTime:sqlite3_column_double(stmt, 3)
                                                                         lastAccessTime:sqlite3_column_double(stmt, 4)
                                                                         expirationTime:sqlite3_column_double(stmt, 5)
                                                                           extendedData:SCColumnData(stmt, 6)]];
                  }];
    return success ? entries : nil;
}

- (NSUInteger)scalar:(NSString *)sql {
    __block NSUInteger result = 0;
    [self execute:sql
         bindings:@[]
              row:^(sqlite3_stmt *stmt) {
                  result = sqlite3_column_int64(stmt, 0);
              }];
    return result;
}

- (BOOL)execute:(NSString *)sql bindings:(NSArray *)bindings row:(void (^)(sqlite3_stmt *))row {
    sqlite3_stmt *stmt = self.statements[sql].pointerValue;
    if (!stmt) {
        if (sqlite3_prepare_v2(self.database, sql.UTF8String, -1, &stmt, NULL) != SQLITE_OK)
            return NO;
        self.statements[sql] = [NSValue valueWithPointer:stmt];
    }
    int result = SQLITE_OK;
    int i = 1;
    for (id value in bindings) {
        if (value == NSNull.null)
            result = sqlite3_bind_null(stmt, i);
        else if ([value isKindOfClass:NSString.class]) {
            NSData *utf8 = [value dataUsingEncoding:NSUTF8StringEncoding];
            result = utf8 ? sqlite3_bind_text64(stmt, i, utf8.bytes ?: "", utf8.length, SQLITE_TRANSIENT, SQLITE_UTF8)
                          : SQLITE_MISMATCH;
        } else if ([value isKindOfClass:NSData.class]) {
            NSData *data = value;
            result = sqlite3_bind_blob64(stmt, i, data.bytes ?: "", data.length, SQLITE_TRANSIENT);
        } else if (strcmp([value objCType], @encode(double)) == 0)
            result = sqlite3_bind_double(stmt, i, [value doubleValue]);
        else
            result = sqlite3_bind_int64(stmt, i, [value longLongValue]);
        if (result != SQLITE_OK)
            break;
        i++;
    }
    if (result == SQLITE_OK) {
        while ((result = sqlite3_step(stmt)) == SQLITE_ROW)
            if (row)
                row(stmt);
    }
    sqlite3_reset(stmt);
    sqlite3_clear_bindings(stmt);
    return result == SQLITE_DONE;
}

@end
