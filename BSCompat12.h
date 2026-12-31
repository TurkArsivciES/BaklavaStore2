#import <UIKit/UIKit.h>

// iOS 12 uyumluluk katmanı.
// iOS 13+ : sistemin dinamik rengini / SF Symbol'ünü döndürür.
// iOS 12  : sabit (açık görünüm) karşılık ya da nil döndürür (simgeler gizlenir).
// static inline: her .m'de güvenle include edilebilir, kullanılmazsa uyarı üretmez.

static inline UIColor *BSLabelColor(void) {
	if (@available(iOS 13.0, *)) return [UIColor labelColor];
	return [UIColor blackColor];
}
static inline UIColor *BSSecondaryLabelColor(void) {
	if (@available(iOS 13.0, *)) return [UIColor secondaryLabelColor];
	return [UIColor colorWithWhite:0.0 alpha:0.6];
}
static inline UIColor *BSTertiaryLabelColor(void) {
	if (@available(iOS 13.0, *)) return [UIColor tertiaryLabelColor];
	return [UIColor colorWithWhite:0.0 alpha:0.3];
}
static inline UIColor *BSSeparatorColor(void) {
	if (@available(iOS 13.0, *)) return [UIColor separatorColor];
	return [UIColor colorWithWhite:0.0 alpha:0.15];
}
// BaklavaStore marka vurgu rengi (baklava altını / amber). Sistem mavisinin yerini alır.
// iOS 13+: açık/koyu görünüme göre dinamik; iOS 12: sabit (açık) ton.
static inline UIColor *BSAccentColor(void) {
	UIColor *light = [UIColor colorWithRed:0.70 green:0.49 blue:0.06 alpha:1.0]; // #B37D0F
	if (@available(iOS 13.0, *)) {
		UIColor *dark = [UIColor colorWithRed:0.96 green:0.76 blue:0.33 alpha:1.0]; // #F5C254
		return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
			return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
		}];
	}
	return light;
}
static inline UIColor *BSGroupedBg(void) {
	if (@available(iOS 13.0, *)) return [UIColor systemGroupedBackgroundColor];
	return [UIColor colorWithRed:0.949 green:0.949 blue:0.969 alpha:1.0]; // #F2F2F7
}
static inline UIColor *BSSecondaryGroupedBg(void) {
	if (@available(iOS 13.0, *)) return [UIColor secondarySystemGroupedBackgroundColor];
	return [UIColor whiteColor];
}

// SF Symbol: iOS 13+ sembolü, iOS 12'de nil (simge gösterilmez).
static inline UIImage *BSSym(NSString *name) {
	if (@available(iOS 13.0, *)) return [UIImage systemImageNamed:name];
	return nil;
}

// Activity indicator stili: iOS 13+ Medium, iOS 12 Gray.
static inline UIActivityIndicatorViewStyle BSSpinnerStyle(void) {
	if (@available(iOS 13.0, *)) return UIActivityIndicatorViewStyleMedium;
	return UIActivityIndicatorViewStyleGray;
}

// Tablo stili: iOS 13+ InsetGrouped, iOS 12 Grouped.
static inline UITableViewStyle BSInsetGroupedStyle(void) {
	if (@available(iOS 13.0, *)) return UITableViewStyleInsetGrouped;
	return UITableViewStyleGrouped;
}
