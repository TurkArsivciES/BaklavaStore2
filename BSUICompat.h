#import <UIKit/UIKit.h>

// iOS 12 uyumlu buton ve menü yardımcıları.
//  - Kapsül butonlar: iOS 15 UIButtonConfiguration / iOS 12 klasik UIButton.
//  - Açılır menüler: iOS 14 UIMenu+showsMenuAsPrimaryAction / iOS 12 UIAlertController action sheet.

typedef void (^BSVoidBlock)(void);

// Menü/aksiyon-sayfası için tek seçim.
@interface BSChoice : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, assign) BOOL selected;      // tek-seçim işareti
@property (nonatomic, assign) BOOL destructive;
@property (nonatomic, assign) BOOL disabled;
@property (nonatomic, copy) BSVoidBlock handler;
+ (instancetype)title:(NSString *)title handler:(BSVoidBlock)handler;
+ (instancetype)title:(NSString *)title image:(UIImage *)image handler:(BSVoidBlock)handler;
@end

// Kapsül buton. tinted=YES → vurgulu (mavi), NO → gri.
UIButton *BSCapsuleButton(NSString *title, BOOL tinted, BSVoidBlock handler);

// Butonu açılır menüye bağlar (iOS14 UIMenu / iOS12 action sheet).
void BSAttachMenu(UIButton *button, NSString *menuTitle, NSArray<BSChoice *> *choices, BOOL singleSelection, UIViewController *presenter);

// Menü gösteren çubuk butonu üretir (iOS14 initWithImage:menu: / iOS12 target-action + action sheet).
UIBarButtonItem *BSMenuBarButton(UIImage *image, NSString *menuTitle, NSArray<BSChoice *> *choices, BOOL singleSelection, UIViewController *presenter);
