#import <UIKit/UIKit.h>

// iOS 12 uyumlu hücre içeriği.
// UIListContentConfiguration (iOS 14+) yerine kullanılır:
//  - iOS 14+ : applyToCell: gerçek UIListContentConfiguration kurar (modern görünüm korunur).
//  - iOS 12/13 : klasik özel alt görünümlerle (ikon + başlık + alt başlık/değer) düzenler.
// Switch-case kodu bu nesne üzerinde çalışır; tek fark: sonunda [content applyToCell:cell].

typedef NS_ENUM(NSInteger, BSCellStyle) {
	BSCellStyleCell = 0,   // tek satır başlık
	BSCellStyleSubtitle,   // başlık + altında alt başlık
	BSCellStyleValue,      // başlık solda, değer sağda (gri)
};

@interface BSContentTextProps : NSObject
@property (nonatomic, strong) UIColor *color;
@property (nonatomic, assign) NSInteger numberOfLines;
@property (nonatomic, strong) UIFont *font;
@end

@interface BSContentImageProps : NSObject
@property (nonatomic, strong) UIColor *tintColor;
@property (nonatomic, assign) CGSize maximumSize;
@property (nonatomic, assign) CGSize reservedLayoutSize;
@property (nonatomic, assign) CGFloat cornerRadius;
@end

@interface BSCellContent : NSObject
@property (nonatomic, assign) BSCellStyle style;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *secondaryText;
@property (nonatomic, strong) NSAttributedString *secondaryAttributedText;
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, assign) BOOL prefersSideBySideTextAndSecondaryText;
@property (nonatomic, assign) CGFloat textToSecondaryTextVerticalPadding;
@property (nonatomic, readonly) BSContentTextProps *textProperties;
@property (nonatomic, readonly) BSContentTextProps *secondaryTextProperties;
@property (nonatomic, readonly) BSContentImageProps *imageProperties;

+ (instancetype)cell;          // UIListContentConfiguration cellConfiguration karşılığı
+ (instancetype)subtitleCell;  // subtitleCellConfiguration karşılığı
+ (instancetype)valueCell;     // valueCellConfiguration karşılığı

// Doğru stilli hücreyi üretir/yeniden kullanır (iOS 12/13 için built-in label'lı).
// forIndexPath'li dequeue yerine kullanılır; registerClass gerektirmez.
+ (UITableViewCell *)cellForTable:(UITableView *)tableView style:(BSCellStyle)style reuse:(NSString *)reuseId;

- (void)applyToCell:(UITableViewCell *)cell;
@end
