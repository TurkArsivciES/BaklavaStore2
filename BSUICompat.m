#import "BSUICompat.h"
#import "BSCompat12.h"
#import <objc/runtime.h>

@implementation BSChoice
+ (instancetype)title:(NSString *)title handler:(BSVoidBlock)handler { return [self title:title image:nil handler:handler]; }
+ (instancetype)title:(NSString *)title image:(UIImage *)image handler:(BSVoidBlock)handler {
	BSChoice *c = [BSChoice new]; c.title = title; c.image = image; c.handler = handler; return c;
}
@end

// Blok tabanlı hedef (iOS<14/<15 target-action için).
@interface BSBlockTarget : NSObject
@property (nonatomic, copy) BSVoidBlock action;                    // basit buton
@property (nonatomic, copy) NSString *menuTitle;                   // menü için
@property (nonatomic, strong) NSArray<BSChoice *> *choices;
@property (nonatomic, assign) BOOL singleSelection;
@property (nonatomic, weak) UIViewController *presenter;
@end

@implementation BSBlockTarget
- (void)fire { if (self.action) self.action(); }

- (void)fireMenuFromButton:(UIButton *)sender { [self presentSheetFromView:sender barItem:nil]; }
- (void)fireMenuFromBar:(UIBarButtonItem *)sender { [self presentSheetFromView:nil barItem:sender]; }

- (void)presentSheetFromView:(UIView *)view barItem:(UIBarButtonItem *)barItem
{
	UIViewController *pres = self.presenter;
	if (!pres) return;
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:self.menuTitle message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	for (BSChoice *c in self.choices) {
		NSString *t = c.title ?: @"";
		if (c.selected) t = [t stringByAppendingString:@"  \u2713"];   // ✓
		UIAlertActionStyle style = c.destructive ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault;
		BSVoidBlock h = c.handler;
		UIAlertAction *act = [UIAlertAction actionWithTitle:t style:style handler:^(UIAlertAction *a) { if (h) h(); }];
		act.enabled = !c.disabled;
		[sheet addAction:act];
	}
	[sheet addAction:[UIAlertAction actionWithTitle:@"İptal / Cancel" style:UIAlertActionStyleCancel handler:nil]];
	sheet.popoverPresentationController.sourceView = view;
	if (view) sheet.popoverPresentationController.sourceRect = view.bounds;
	sheet.popoverPresentationController.barButtonItem = barItem;
	[pres presentViewController:sheet animated:YES completion:nil];
}
@end

static char kBlockTargetKey;
static void BSRetainTarget(id owner, BSBlockTarget *t) {
	objc_setAssociatedObject(owner, &kBlockTargetKey, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

UIButton *BSCapsuleButton(NSString *title, BOOL tinted, BSVoidBlock handler)
{
	if (@available(iOS 15.0, *)) {
		UIButtonConfiguration *config = tinted ? [UIButtonConfiguration tintedButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
		config.title = title;
		config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
		config.contentInsets = NSDirectionalEdgeInsetsMake(6, 16, 6, 16);
		UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:[UIAction actionWithHandler:^(UIAction *a) { if (handler) handler(); }]];
		return button;
	}

	UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
	[button setTitle:title forState:UIControlStateNormal];
	button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
	button.contentEdgeInsets = UIEdgeInsetsMake(6, 16, 6, 16);
	if (tinted) {
		button.backgroundColor = [BSAccentColor() colorWithAlphaComponent:0.15];
		[button setTitleColor:BSAccentColor() forState:UIControlStateNormal];
	} else {
		button.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.08];
		[button setTitleColor:BSAccentColor() forState:UIControlStateNormal];
	}
	BSBlockTarget *t = [BSBlockTarget new]; t.action = handler;
	BSRetainTarget(button, t);
	[button addTarget:t action:@selector(fire) forControlEvents:UIControlEventTouchUpInside];
	[button sizeToFit];
	button.layer.cornerRadius = button.bounds.size.height / 2.0;
	button.clipsToBounds = YES;
	return button;
}

static UIMenu *BSBuildMenu(NSString *menuTitle, NSArray<BSChoice *> *choices, BOOL singleSelection) API_AVAILABLE(ios(14.0))
{
	NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
	for (BSChoice *c in choices) {
		UIAction *a = [UIAction actionWithTitle:(c.title ?: @"") image:c.image identifier:nil handler:^(UIAction *action) { if (c.handler) c.handler(); }];
		if (c.selected) a.state = UIMenuElementStateOn;
		if (c.destructive) a.attributes |= UIMenuElementAttributesDestructive;
		if (c.disabled) a.attributes |= UIMenuElementAttributesDisabled;
		[items addObject:a];
	}
	UIMenuOptions opts = singleSelection ? UIMenuOptionsSingleSelection : 0;
	return [UIMenu menuWithTitle:(menuTitle ?: @"") image:nil identifier:nil options:opts children:items];
}

void BSAttachMenu(UIButton *button, NSString *menuTitle, NSArray<BSChoice *> *choices, BOOL singleSelection, UIViewController *presenter)
{
	if (@available(iOS 14.0, *)) {
		button.menu = BSBuildMenu(menuTitle, choices, singleSelection);
		button.showsMenuAsPrimaryAction = YES;
		return;
	}
	BSBlockTarget *t = [BSBlockTarget new];
	t.menuTitle = menuTitle; t.choices = choices; t.singleSelection = singleSelection; t.presenter = presenter;
	// Önceki hedefi temizle (tekrar çağrılırsa birikmesin)
	[button removeTarget:nil action:@selector(fireMenuFromButton:) forControlEvents:UIControlEventTouchUpInside];
	BSRetainTarget(button, t);
	[button addTarget:t action:@selector(fireMenuFromButton:) forControlEvents:UIControlEventTouchUpInside];
}

UIBarButtonItem *BSMenuBarButton(UIImage *image, NSString *menuTitle, NSArray<BSChoice *> *choices, BOOL singleSelection, UIViewController *presenter)
{
	// iOS 12'de SF Symbol yok (BSSym nil döner); görselsiz düğme görünmez olur,
	// bu yüzden görsel yoksa metin başlığa düşülür (başlık da boşsa "•••" menü göstergesi).
	NSString *display = menuTitle.length ? menuTitle : @"•••";
	if (@available(iOS 14.0, *)) {
		if (image) return [[UIBarButtonItem alloc] initWithImage:image menu:BSBuildMenu(menuTitle, choices, singleSelection)];
		return [[UIBarButtonItem alloc] initWithTitle:display menu:BSBuildMenu(menuTitle, choices, singleSelection)];
	}
	BSBlockTarget *t = [BSBlockTarget new];
	t.menuTitle = menuTitle; t.choices = choices; t.singleSelection = singleSelection; t.presenter = presenter;
	UIBarButtonItem *item = image
		? [[UIBarButtonItem alloc] initWithImage:image style:UIBarButtonItemStylePlain target:t action:@selector(fireMenuFromBar:)]
		: [[UIBarButtonItem alloc] initWithTitle:display style:UIBarButtonItemStylePlain target:t action:@selector(fireMenuFromBar:)];
	BSRetainTarget(item, t);
	return item;
}
