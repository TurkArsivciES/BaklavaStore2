#import "BSPurchases.h"
#import "BSLocalization.h"
#import <dlfcn.h>

static NSString *const kBSStoreUserDB = @"/var/mobile/Library/Caches/com.apple.appstored/storeUser.db";
static NSString *const kBSStoreServicesDir = @"/var/mobile/Library/Caches/com.apple.storeservices"; // iOS 12: AppPurchaseHistory.<n>.sqlitedb
static NSSet *gCachedAppIds;   // en son başarılı yüklemedeki App ID'ler (senkron kontrol)

#pragma mark - SQLite (çalışma anında yüklenir, ek link ayarı gerekmez)

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;

#define BS_SQLITE_OK        0
#define BS_SQLITE_ROW       100
#define BS_SQLITE_INTEGER   1
#define BS_SQLITE_FLOAT     2
#define BS_SQLITE_TEXT      3
#define BS_SQLITE_OPEN_RO   0x00000001
#define BS_SQLITE_OPEN_RW   0x00000002

static struct {
	BOOL loaded;
	int (*open_v2)(const char *, sqlite3 **, int, const char *);
	int (*close)(sqlite3 *);
	int (*prepare_v2)(sqlite3 *, const char *, int, sqlite3_stmt **, const char **);
	int (*step)(sqlite3_stmt *);
	int (*finalize)(sqlite3_stmt *);
	int (*column_count)(sqlite3_stmt *);
	const char *(*column_name)(sqlite3_stmt *, int);
	int (*column_type)(sqlite3_stmt *, int);
	long long (*column_int64)(sqlite3_stmt *, int);
	double (*column_double)(sqlite3_stmt *, int);
	const unsigned char *(*column_text)(sqlite3_stmt *, int);
	const char *(*errmsg)(sqlite3 *);
} BSSQL;

static BOOL BSLoadSQLite(void)
{
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		void *h = dlopen("/usr/lib/libsqlite3.dylib", RTLD_NOW);
		if (!h) return;
		BSSQL.open_v2 = (__typeof__(BSSQL.open_v2))dlsym(h, "sqlite3_open_v2");
		BSSQL.close = (__typeof__(BSSQL.close))dlsym(h, "sqlite3_close");
		BSSQL.prepare_v2 = (__typeof__(BSSQL.prepare_v2))dlsym(h, "sqlite3_prepare_v2");
		BSSQL.step = (__typeof__(BSSQL.step))dlsym(h, "sqlite3_step");
		BSSQL.finalize = (__typeof__(BSSQL.finalize))dlsym(h, "sqlite3_finalize");
		BSSQL.column_count = (__typeof__(BSSQL.column_count))dlsym(h, "sqlite3_column_count");
		BSSQL.column_name = (__typeof__(BSSQL.column_name))dlsym(h, "sqlite3_column_name");
		BSSQL.column_type = (__typeof__(BSSQL.column_type))dlsym(h, "sqlite3_column_type");
		BSSQL.column_int64 = (__typeof__(BSSQL.column_int64))dlsym(h, "sqlite3_column_int64");
		BSSQL.column_double = (__typeof__(BSSQL.column_double))dlsym(h, "sqlite3_column_double");
		BSSQL.column_text = (__typeof__(BSSQL.column_text))dlsym(h, "sqlite3_column_text");
		BSSQL.errmsg = (__typeof__(BSSQL.errmsg))dlsym(h, "sqlite3_errmsg");
		BSSQL.loaded = BSSQL.open_v2 && BSSQL.close && BSSQL.prepare_v2 && BSSQL.step && BSSQL.finalize
		            && BSSQL.column_count && BSSQL.column_name && BSSQL.column_type && BSSQL.column_int64
		            && BSSQL.column_double && BSSQL.column_text && BSSQL.errmsg;
	});
	return BSSQL.loaded;
}

// Bir satırı sütun adı -> değer sözlüğüne çevirir (NULL ve BLOB atlanır).
static NSDictionary *BSRowDictionary(sqlite3_stmt *stmt)
{
	NSMutableDictionary *row = [NSMutableDictionary dictionary];
	int count = BSSQL.column_count(stmt);
	for (int i = 0; i < count; i++) {
		const char *cname = BSSQL.column_name(stmt, i);
		if (!cname) continue;
		NSString *name = [NSString stringWithUTF8String:cname];
		switch (BSSQL.column_type(stmt, i)) {
			case BS_SQLITE_INTEGER: row[name] = @(BSSQL.column_int64(stmt, i)); break;
			case BS_SQLITE_FLOAT:   row[name] = @(BSSQL.column_double(stmt, i)); break;
			case BS_SQLITE_TEXT: {
				const unsigned char *text = BSSQL.column_text(stmt, i);
				NSString *value = text ? [NSString stringWithUTF8String:(const char *)text] : nil;
				if (value) row[name] = value;
				break;
			}
			default: break;
		}
	}
	return row;
}

static NSString *BSString(id value)
{
	if ([value isKindOfClass:[NSString class]] && [value length]) return value;
	if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
	return nil;
}

// Sütun adı iOS sürümüne göre değiştiğinden birkaç aday ad sırayla denenir.
static id BSPick(NSDictionary *row, NSArray<NSString *> *keys)
{
	for (NSString *k in keys) { id v = row[k]; if (v) return v; }
	return nil;
}

@implementation BSPurchases

// Satın alma veritabanının yolu iOS sürümüne göre değişir.
// Yeni iOS: com.apple.appstored/storeUser.db
// iOS 12:  com.apple.storeservices/AppPurchaseHistory.<n>.sqlitedb (en yüksek numaralı seçilir)
+ (NSString *)locatePurchaseDB
{
	NSFileManager *fm = [NSFileManager defaultManager];
	if ([fm fileExistsAtPath:kBSStoreUserDB]) return kBSStoreUserDB;

	NSString *prefix = @"AppPurchaseHistory.";
	NSString *suffix = @".sqlitedb";
	NSString *best = nil;
	long long bestNum = -1;
	for (NSString *name in [fm contentsOfDirectoryAtPath:kBSStoreServicesDir error:nil]) {
		if (![name hasPrefix:prefix] || ![name hasSuffix:suffix]) continue;
		NSInteger midLen = (NSInteger)name.length - (NSInteger)prefix.length - (NSInteger)suffix.length;
		if (midLen < 0) continue;
		NSString *mid = [name substringWithRange:NSMakeRange(prefix.length, midLen)];
		long long n = mid.longLongValue;
		if (n >= bestNum) { bestNum = n; best = name; }
	}
	if (best) return [kBSStoreServicesDir stringByAppendingPathComponent:best];
	return nil;
}

// appstored/storeservices dosyasını kullanırken ona dokunmamak için bir kopyası okunur.
+ (NSString *)copyDatabase:(NSString **)errorMessage
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *src = [self locatePurchaseDB];
	if (!src) {
		*errorMessage = BSL(@"The App Store purchase database wasn't found on this device.");
		return nil;
	}
	NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"BSPurchases"];
	[fm removeItemAtPath:dir error:nil];
	[fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
	NSString *copy = [dir stringByAppendingPathComponent:src.lastPathComponent];
	NSError *error = nil;
	if (![fm copyItemAtPath:src toPath:copy error:&error]) {
		*errorMessage = BSLF(@"Couldn't read the App Store purchase database: %@", error.localizedDescription);
		return nil;
	}
	// Son değişiklikler -wal/-shm yan dosyalarında olabilir; kopya açılınca SQLite bunları ekler.
	for (NSString *side in @[@"-wal", @"-shm"]) {
		NSString *sidePath = [src stringByAppendingString:side];
		if ([fm fileExistsAtPath:sidePath]) [fm copyItemAtPath:sidePath toPath:[copy stringByAppendingString:side] error:nil];
	}
	return copy;
}

+ (NSArray<NSDictionary *> *)readPurchasesFromDatabase:(NSString *)path error:(NSString **)errorMessage
{
	sqlite3 *db = NULL;
	if (BSSQL.open_v2(path.fileSystemRepresentation, &db, BS_SQLITE_OPEN_RW, NULL) != BS_SQLITE_OK) {
		// Kopya yazılamazsa salt-okunur dene.
		if (db) { BSSQL.close(db); db = NULL; }
		if (BSSQL.open_v2(path.fileSystemRepresentation, &db, BS_SQLITE_OPEN_RO, NULL) != BS_SQLITE_OK) {
			*errorMessage = BSL(@"Couldn't open the App Store purchase database.");
			if (db) BSSQL.close(db);
			return nil;
		}
	}

	// Tablo adı iOS sürümüne göre değişir: yeni iOS purchase_history_apps, iOS 12 app_purchase_history.
	// Sütunlar da farklı adlandırılır; hepsi SELECT * ile alınıp adlarıyla eşlenir.
	sqlite3_stmt *stmt = NULL;
	for (NSString *table in @[@"purchase_history_apps", @"app_purchase_history"]) {
		NSString *sql = [@"SELECT * FROM " stringByAppendingString:table];
		if (BSSQL.prepare_v2(db, sql.UTF8String, -1, &stmt, NULL) == BS_SQLITE_OK && stmt) break;
		stmt = NULL;
	}
	if (!stmt) {
		*errorMessage = BSLF(@"This iOS version keeps no purchase list on the device (%@).", [NSString stringWithUTF8String:BSSQL.errmsg(db) ?: "?"]);
		BSSQL.close(db);
		return nil;
	}

	NSMutableArray *apps = [NSMutableArray array];
	NSMutableDictionary<NSNumber *, NSMutableDictionary *> *byId = [NSMutableDictionary dictionary];
	while (BSSQL.step(stmt) == BS_SQLITE_ROW) {
		NSDictionary *row = BSRowDictionary(stmt);
		id appIdValue = BSPick(row, @[@"store_item_id", @"store_id"]);
		long long appId = [appIdValue respondsToSelector:@selector(longLongValue)] ? [appIdValue longLongValue] : 0;
		NSString *bundleId = BSString(row[@"bundle_id"]);
		if (appId <= 0 || bundleId.length == 0) continue;

		NSDate *purchased = nil;
		if ([row[@"date_purchased"] isKindOfClass:[NSNumber class]] && [row[@"date_purchased"] doubleValue] > 0)
			purchased = [NSDate dateWithTimeIntervalSinceReferenceDate:[row[@"date_purchased"] doubleValue]];

		// Aynı uygulama birden çok satırda olabilir (aile paylaşımı vb.): en eski satın alma tutulur.
		NSMutableDictionary *existing = byId[@(appId)];
		if (existing) {
			if (purchased && (!existing[@"purchased"] || [purchased compare:existing[@"purchased"]] == NSOrderedAscending))
				existing[@"purchased"] = purchased;
			continue;
		}

		NSMutableDictionary *app = [NSMutableDictionary dictionary];
		app[@"appId"] = @(appId);
		app[@"bundleId"] = bundleId;
		app[@"name"] = BSString(BSPick(row, @[@"title", @"long_title", @"icon_title"])) ?: bundleId;
		NSString *seller = BSString(BSPick(row, @[@"developer_name", @"company_title"]));
		if (seller) app[@"seller"] = seller;
		NSString *genre = BSString(BSPick(row, @[@"genre_name", @"category"]));
		if (genre) app[@"genre"] = genre;
		NSString *version = BSString(BSPick(row, @[@"version_human_readable"]));
		if (version) app[@"version"] = version;
		if (purchased) app[@"purchased"] = purchased;
		id hid = BSPick(row, @[@"hidden_from_springboard", @"is_hidden_from_springboard", @"is_hidden"]);
		app[@"hidden"] = @([hid respondsToSelector:@selector(boolValue)] && [hid boolValue]);
		// Filtreleme için tür bayrakları (sütun yoksa yazılmaz; filtre bilinmeyeni gizlemez).
		id firstParty = BSPick(row, @[@"is_first_party"]);
		if (firstParty) app[@"firstParty"] = @([firstParty boolValue]);
		id suppPhone = BSPick(row, @[@"supports_iphone"]);
		if (suppPhone) app[@"supportsIphone"] = @([suppPhone boolValue]);
		id suppPad = BSPick(row, @[@"supports_ipad"]);
		if (suppPad) app[@"supportsIpad"] = @([suppPad boolValue]);
		byId[@(appId)] = app;
		[apps addObject:app];
	}
	BSSQL.finalize(stmt);
	BSSQL.close(db);

	[apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		NSDate *da = a[@"purchased"], *db2 = b[@"purchased"];
		if (da && db2) return [db2 compare:da];
		if (da) return NSOrderedAscending;
		if (db2) return NSOrderedDescending;
		return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
	}];
	return apps;
}

+ (void)loadPurchasedApps:(void (^)(NSArray<NSDictionary *> *, NSString *))completion
{
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		NSString *errorMessage = nil;
		NSArray *apps = nil;
		if (!BSLoadSQLite()) {
			errorMessage = BSL(@"Couldn't load SQLite.");
		} else {
			NSString *copy = [self copyDatabase:&errorMessage];
			if (copy) {
				apps = [self readPurchasesFromDatabase:copy error:&errorMessage];
				[[NSFileManager defaultManager] removeItemAtPath:copy.stringByDeletingLastPathComponent error:nil];
			}
		}
		if (apps) {
			NSMutableSet *ids = [NSMutableSet set];
			for (NSDictionary *app in apps) if (app[@"appId"]) [ids addObject:app[@"appId"]];
			@synchronized (self) { gCachedAppIds = [ids copy]; }
		}
		dispatch_async(dispatch_get_main_queue(), ^{ completion(apps, errorMessage); });
	});
}

+ (NSSet<NSNumber *> *)cachedAppIds
{
	@synchronized (self) { return gCachedAppIds; }
}

@end
