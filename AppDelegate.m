#import "AppDelegate.h"
#import "BSTabBarController.h"
#import "BSLocalization.h"
#import "BSCompat12.h"

@implementation AppDelegate

- (UIViewController *)makeRoot
{
	return [[BSTabBarController alloc] init];
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
	// Scene kullanılmıyor (iOS 12 uyumu): pencereyi AppDelegate kurar. iOS 13+'ta da bu yol çalışır.
	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.tintColor = BSAccentColor();   // marka vurgu rengi tüm arayüze yayılır
	self.window.rootViewController = [self makeRoot];
	[self.window makeKeyAndVisible];

	// Dil değişince arayüzü yeni dille baştan kur
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(languageChanged) name:BSLanguageDidChangeNotification object:nil];

	return YES;
}

- (void)languageChanged
{
	UIWindow *window = self.window;
	UIViewController *root = [self makeRoot];
	[UIView transitionWithView:window duration:0.3 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
		window.rootViewController = root;
	} completion:nil];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
