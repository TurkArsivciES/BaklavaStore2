#import "BSInstaller.h"
#import "BSPrivate.h"
#import "BSLocalization.h"
#import "BSiTunesVersions.h"
#import "BSIPALibrary.h"
#import <dlfcn.h>

// MobileInstallation.framework: installd ile doğrudan konuşan C arayüzü (lsd aracı olmadan).
// ForLaunchServices BLOK bekler: int MobileInstallationInstallForLaunchServices(path, options, ^(NSDictionary *status))
// Klasik MobileInstallationInstall fonksiyon pointer'ı + context alır (çok eski iOS).
typedef void (*BSMICallback)(CFDictionaryRef status, void *context);
typedef int (*BSMIInstallLSFunction)(CFStringRef path, CFDictionaryRef options, void (^progress)(CFDictionaryRef status));
typedef int (*BSMIInstallFunction)(CFStringRef path, CFDictionaryRef options, BSMICallback callback, void *context);

static void (^BSMIProgressBlock)(NSDictionary *status);

static void BSMIStatusCallback(CFDictionaryRef status, void *context)
{
	NSDictionary *dict = (__bridge NSDictionary *)status;
	void (^block)(NSDictionary *) = BSMIProgressBlock;
	if (block && dict) block(dict);
}

static void *BSMIHandle(void)
{
	static void *handle;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		handle = dlopen("/System/Library/PrivateFrameworks/MobileInstallation.framework/MobileInstallation", RTLD_NOW);
	});
	return handle;
}

@implementation BSInstaller

// installd'ye doğrudan istek. Başarılıysa nil, değilse hata metni.
+ (NSString *)installDirectlyAtPath:(NSString *)path options:(NSDictionary *)options report:(void (^)(NSString *))report
{
	void *handle = BSMIHandle();
	if (!handle) return BSL(@"installd can't be used on this iOS version.");
	__block NSInteger lastPercent = -1;
	void (^progress)(CFDictionaryRef) = ^(CFDictionaryRef statusRef) {
		NSDictionary *status = (__bridge NSDictionary *)statusRef;
		if (![status isKindOfClass:[NSDictionary class]]) return;
		NSInteger percent = [status[@"PercentComplete"] integerValue];
		if (percent == lastPercent) return;
		lastPercent = percent;
		[BSiTunesVersions log:@"installd (doğrudan): %%%ld %@", (long)percent, status[@"Status"] ?: @""];
		report(BSLF(@"Installing with installd… %ld%%", (long)percent));
	};

	NSString *problem = nil;

	// 1) ForLaunchServices — BLOK imzası bekler (iOS 9+). Fonksiyon pointer'ı verince MobileInstallation
	//    onu blok sanıp invoke eder ve çöker; o yüzden blok veriyoruz.
	BSMIInstallLSFunction installLS = (BSMIInstallLSFunction)dlsym(handle, "MobileInstallationInstallForLaunchServices");
	if (installLS) {
		int result = installLS((__bridge CFStringRef)path, (__bridge CFDictionaryRef)options, progress);
		[BSiTunesVersions log:@"installd (doğrudan): ForLaunchServices sonucu %d", result];
		if (result == 0) return nil;
		problem = BSLF(@"installd returned error %d.", result);
	} else {
		[BSiTunesVersions log:@"installd (doğrudan): ForLaunchServices bulunamadı"];
	}

	// 2) Klasik MobileInstallationInstall — fonksiyon pointer + context (çok eski iOS yedeği)
	BSMIInstallFunction install = (BSMIInstallFunction)dlsym(handle, "MobileInstallationInstall");
	if (install) {
		@synchronized (self) {
			BSMIProgressBlock = ^(NSDictionary *status) {
				NSInteger percent = [status[@"PercentComplete"] integerValue];
				if (percent == lastPercent) return;
				lastPercent = percent;
				report(BSLF(@"Installing with installd… %ld%%", (long)percent));
			};
			int result = install((__bridge CFStringRef)path, (__bridge CFDictionaryRef)options, BSMIStatusCallback, NULL);
			BSMIProgressBlock = nil;
			[BSiTunesVersions log:@"installd (doğrudan): MobileInstallationInstall sonucu %d", result];
			if (result == 0) return nil;
			problem = BSLF(@"installd returned error %d.", result);
		}
	}
	return problem ?: BSL(@"installd can't be used on this iOS version.");
}

// installd'nin hata metinlerinden kullanıcıya anlaşılır bir açıklama
+ (NSString *)explain:(NSError *)error
{
	NSString *text = [NSString stringWithFormat:@"%@ %@", error.localizedDescription ?: @"", error.userInfo[NSUnderlyingErrorKey] ?: @""];
	NSString *lower = text.lowercaseString;
	// 0xe8008029: eski kod imzası (CodeDirectory < 0x20400 ya da DER yetkiler yok). iOS 15+ bu sürümü
	// App Store yolunda da kurmuyor; yeniden imzalamak FairPlay lisansını bozar.
	if ([lower containsString:@"0xe8008029"] || [lower containsString:@"signature version is no longer supported"])
		return BSL(@"This version has an old code signature. iOS 15 and later don't install it, not even via the App Store, and re-signing would break its license. Try a newer version; in the version list, \"Check the code signature\" shows which ones work.");
	if ([lower containsString:@"minimumosversion"] || [lower containsString:@"requires a newer"] || [lower containsString:@"min os"])
		return BSL(@"This version needs a newer iOS than this device has.");
	if ([lower containsString:@"32-bit"] || [lower containsString:@"architecture"] || [lower containsString:@"incompatible"])
		return BSL(@"This version doesn't run on this device (probably 32-bit).");
	if ([lower containsString:@"downgrade"])
		return BSL(@"installd refused to install an older version over the newer one. Delete the app first (back up its data before), then install again.");
	if ([lower containsString:@"extract"])
		return BSL(@"installd couldn't unpack the IPA; the file may be damaged or incomplete. Delete it from the Library and download it again (or save the edited copy again).");
	if ([lower containsString:@"space"] || [lower containsString:@"disk"])
		return BSL(@"There isn't enough free space on the device.");
	if ([lower containsString:@"sinf"] || [lower containsString:@"fairplay"] || [lower containsString:@"license"])
		return BSL(@"The IPA's license data is missing or invalid. Download it again with BaklavaStore.");
	return nil;
}

static NSString *const kBSDefaultInstallMethod = @"BSDefaultInstallMethod";
static NSString *const kBSSafeDowngrade = @"BSSafeDowngrade";

+ (BOOL)safeDowngrade
{
	id value = [[NSUserDefaults standardUserDefaults] objectForKey:kBSSafeDowngrade];
	return value ? [value boolValue] : YES;
}

+ (void)setSafeDowngrade:(BOOL)on
{
	[[NSUserDefaults standardUserDefaults] setBool:on forKey:kBSSafeDowngrade];
}

+ (BOOL)isDowngradeRefusal:(NSString *)errorMessage
{
	if (!errorMessage.length) return NO;
	NSString *friendly = BSL(@"installd refused to install an older version over the newer one. Delete the app first (back up its data before), then install again.");
	return [errorMessage containsString:friendly] || [errorMessage.lowercaseString containsString:@"downgrade"];
}

+ (BSInstallMethod)defaultMethod
{
	id value = [[NSUserDefaults standardUserDefaults] objectForKey:kBSDefaultInstallMethod];
	return value ? (BSInstallMethod)[value integerValue] : BSInstallMethodAsk;
}

+ (void)setDefaultMethod:(BSInstallMethod)method
{
	[[NSUserDefaults standardUserDefaults] setInteger:method forKey:kBSDefaultInstallMethod];
}

+ (NSString *)titleForMethod:(BSInstallMethod)method
{
	switch (method) {
		case BSInstallMethodAppStore: return BSL(@"App Store");
		case BSInstallMethodInstalld: return BSL(@"installd (IPA)");
		case BSInstallMethodAppSync: return @"AppSync Unified";
		default: return BSL(@"Ask every time");
	}
}

// Kurulu uygulamanın görünen sürümü (CFBundleShortVersionString); yoksa nil.
+ (NSString *)installedShortVersionForBundleId:(NSString *)bundleId
{
	Class proxyClass = NSClassFromString(@"LSApplicationProxy");
	if (![proxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)]) return nil;
	@try {
		id proxy = [proxyClass applicationProxyForIdentifier:bundleId];
		if (![proxy respondsToSelector:@selector(shortVersionString)]) return nil;
		id v = ((id (*)(id, SEL))[proxy methodForSelector:@selector(shortVersionString)])(proxy, @selector(shortVersionString));
		return [v isKindOfClass:[NSString class]] ? v : nil;
	} @catch (NSException *e) { return nil; }
}

+ (void)installIPAAtPath:(NSString *)path bundleId:(NSString *)bundleId status:(void (^)(NSString *))status completion:(void (^)(NSString *))completion
{
	void (^report)(NSString *) = ^(NSString *s) { if (status) dispatch_async(dispatch_get_main_queue(), ^{ status(s); }); };
	void (^finish)(NSString *) = ^(NSString *e) { dispatch_async(dispatch_get_main_queue(), ^{ completion(e); }); };

	if (![[NSFileManager defaultManager] fileExistsAtPath:path]) { finish(BSL(@"The IPA file couldn't be found.")); return; }
	BSIPAInfo *ipaInfo = [BSIPALibrary infoForPath:path];
	if (!bundleId.length) bundleId = ipaInfo.bundleId;
	if (!bundleId.length) { finish(BSL(@"The app's bundle ID couldn't be read from the IPA.")); return; }
	NSString *expectedVersion = ipaInfo.version;
	// BaklavaStore'da düzenlenen IPA'nın bundle imzası (CodeResources) bozuktur. AppSync Unified'in
	// sideload imza bypass'ı "Developer" paket tipinde çalışır; "Customer" (App Store) yolunda installd
	// imzayı reddeder (0xe8008001). Düzenlenmemiş FairPlay IPA'da "Customer" lisansı korur.
	BOOL edited = [path.lastPathComponent containsString:@"-edited"];

	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		// Kurulum "başarılı" dese bile sürüm gerçekten değiştiyse onayla; değişmediyse dürüstçe hata ver.
		void (^finishVerified)(void) = ^{
			if (expectedVersion.length) {
				NSString *now = [self installedShortVersionForBundleId:bundleId];
				if (now.length && ![now isEqualToString:expectedVersion]) {
					[BSiTunesVersions log:@"kurulum doğrulama: beklenen %@, kurulu %@ — gerçekte kurulmadı", expectedVersion, now];
					finish(BSLF(@"installd reported success but the app is still version %@. The edited IPA's signature was rejected — make sure AppSync Unified is active, or use an unmodified version.", now));
					return;
				}
			}
			finish(nil);
		};

		LSApplicationWorkspace *workspace = [NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace];
		NSString *packageType = edited ? @"Developer" : @"Customer";
		NSDictionary *options = @{@"CFBundleIdentifier": bundleId, @"PackageType": packageType};
		[BSiTunesVersions log:@"installd: paket tipi %@ (düzenlenmiş: %@)", packageType, edited ? @"evet" : @"hayır"];
		if (![workspace respondsToSelector:@selector(installApplication:withOptions:error:)]) {
			NSString *directProblem = [self installDirectlyAtPath:path options:options report:report];
			finish(directProblem);
			return;
		}
		[BSiTunesVersions log:@"--- installd kurulumu: %@ (%@)", path.lastPathComponent, bundleId];
		report(BSL(@"Installing with installd…"));

		NSError *error = nil;
		BOOL ok = NO;
		@try {
			if ([workspace respondsToSelector:@selector(installApplication:withOptions:error:usingBlock:)]) {
				__block NSInteger lastPercent = -1;
				ok = [workspace installApplication:[NSURL fileURLWithPath:path] withOptions:options error:&error usingBlock:^(NSDictionary *progress) {
					NSInteger percent = [progress[@"PercentComplete"] integerValue];
					NSString *step = [progress[@"Status"] isKindOfClass:[NSString class]] ? progress[@"Status"] : nil;
					if (percent == lastPercent) return;
					lastPercent = percent;
					[BSiTunesVersions log:@"installd: %%%ld %@", (long)percent, step ?: @""];
					report(BSLF(@"Installing with installd… %ld%%", (long)percent));
				}];
			} else {
				ok = [workspace installApplication:[NSURL fileURLWithPath:path] withOptions:options error:&error];
			}
		} @catch (NSException *exception) {
			[BSiTunesVersions log:@"installd: istisna %@: %@", exception.name, exception.reason];
			finish(BSLF(@"installd couldn't be called (%@).", exception.name));
			return;
		}

		if (ok) {
			[BSiTunesVersions log:@"installd: kurulum tamam"];
			finishVerified();
			return;
		}
		[BSiTunesVersions log:@"installd: hata %@ %ld: %@ %@", error.domain, (long)error.code, error.localizedDescription, error.userInfo];
		// LaunchServices (lsd) isteği iletmediyse installd'ye doğrudan gidilir.
		[BSiTunesVersions log:@"installd: LaunchServices yolu olmadı, doğrudan installd deneniyor"];
		NSString *directProblem = [self installDirectlyAtPath:path options:options report:report];
		if (!directProblem) {
			[BSiTunesVersions log:@"installd (doğrudan): kurulum tamam"];
			finishVerified();
			return;
		}
		NSString *friendly = [self explain:error];
		NSString *detail = error.localizedDescription ?: BSL(@"Unknown error");
		// Eski doğrudan yol bu iOS'ta yoksa ikinci satır yanıltıcı olur ("installd kullanılamıyor"): eklenmez.
		BOOL directMissing = [directProblem isEqualToString:BSL(@"installd can't be used on this iOS version.")];
		NSString *main = BSLF(@"installd couldn't install the app: %@", detail);
		if (friendly) finish([NSString stringWithFormat:@"%@\n\n(%@)", friendly, detail]);
		else finish(directMissing ? main : [NSString stringWithFormat:@"%@\n\n%@", main, directProblem]);
	});
}

@end
