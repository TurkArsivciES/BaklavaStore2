#import "BSCellContent.h"
#import "BSCompat12.h"
#import <objc/runtime.h>

@implementation BSContentTextProps
- (instancetype)init { if ((self = [super init])) { _numberOfLines = 0; } return self; }
@end

@implementation BSContentImageProps
- (instancetype)init { if ((self = [super init])) { _maximumSize = CGSizeZero; _reservedLayoutSize = CGSizeZero; _cornerRadius = 0; } return self; }
@end

@interface BSCellContent ()
@property (nonatomic, strong, readwrite) BSContentTextProps *textProperties;
@property (nonatomic, strong, readwrite) BSContentTextProps *secondaryTextProperties;
@property (nonatomic, strong, readwrite) BSContentImageProps *imageProperties;
@end

@interface BSCellContent (Private)
+ (UIImage *)image:(UIImage *)image fittedTo:(CGSize)maxSize cornerRadius:(CGFloat)radius;
@end

// Özel alt görünüm etiketleri (iOS 12/13 klasik düzen)
static const NSInteger kRootTag = 7000, kIconTag = 7001, kTitleTag = 7002, kDetailTag = 7003, kTextStackTag = 7004;
static char kIconWKey, kIconHKey;

@implementation BSCellContent

- (instancetype)initWithStyle:(BSCellStyle)style
{
	if ((self = [super init])) {
		_style = style;
		_textProperties = [BSContentTextProps new];
		_secondaryTextProperties = [BSContentTextProps new];
		_imageProperties = [BSContentImageProps new];
	}
	return self;
}

+ (instancetype)cell { return [[self alloc] initWithStyle:BSCellStyleCell]; }
+ (instancetype)subtitleCell { return [[self alloc] initWithStyle:BSCellStyleSubtitle]; }
+ (instancetype)valueCell { return [[self alloc] initWithStyle:BSCellStyleValue]; }

+ (UITableViewCell *)cellForTable:(UITableView *)tableView style:(BSCellStyle)style reuse:(NSString *)reuseId
{
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseId];
	if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuseId];
	return cell;
}

- (void)applyToCell:(UITableViewCell *)cell
{
	if (@available(iOS 14.0, *)) {
		UIListContentConfiguration *c;
		switch (self.style) {
			case BSCellStyleSubtitle: c = [UIListContentConfiguration subtitleCellConfiguration]; break;
			case BSCellStyleValue:    c = [UIListContentConfiguration valueCellConfiguration]; break;
			default:                  c = [UIListContentConfiguration cellConfiguration]; break;
		}
		c.text = self.text;
		c.secondaryText = self.secondaryText;
		c.image = self.image;
		if (self.textProperties.color) c.textProperties.color = self.textProperties.color;
		if (self.textProperties.font) c.textProperties.font = self.textProperties.font;
		c.textProperties.numberOfLines = self.textProperties.numberOfLines;
		if (self.secondaryTextProperties.color) c.secondaryTextProperties.color = self.secondaryTextProperties.color;
		if (self.secondaryTextProperties.font) c.secondaryTextProperties.font = self.secondaryTextProperties.font;
		c.secondaryTextProperties.numberOfLines = self.secondaryTextProperties.numberOfLines;
		if (self.imageProperties.tintColor) c.imageProperties.tintColor = self.imageProperties.tintColor;
		if (!CGSizeEqualToSize(self.imageProperties.maximumSize, CGSizeZero)) c.imageProperties.maximumSize = self.imageProperties.maximumSize;
		if (!CGSizeEqualToSize(self.imageProperties.reservedLayoutSize, CGSizeZero)) c.imageProperties.reservedLayoutSize = self.imageProperties.reservedLayoutSize;
		c.imageProperties.cornerRadius = self.imageProperties.cornerRadius;
		if (self.secondaryAttributedText) c.secondaryAttributedText = self.secondaryAttributedText;
		if (self.prefersSideBySideTextAndSecondaryText) c.prefersSideBySideTextAndSecondaryText = YES;
		if (self.textToSecondaryTextVerticalPadding > 0) c.textToSecondaryTextVerticalPadding = self.textToSecondaryTextVerticalPadding;
		cell.contentConfiguration = c;
		return;
	}

	// iOS 12/13: özel alt görünümler (icon + başlık + alt başlık/değer)
	UIView *cv = cell.contentView;
	UIStackView *root = (UIStackView *)[cv viewWithTag:kRootTag];
	UIImageView *icon; UILabel *title; UILabel *detail; UIStackView *textStack;
	NSLayoutConstraint *iconW; NSLayoutConstraint *iconH;

	if (!root) {
		icon = [[UIImageView alloc] init];
		icon.tag = kIconTag;
		icon.contentMode = UIViewContentModeScaleAspectFit;
		icon.clipsToBounds = YES;

		title = [[UILabel alloc] init];  title.tag = kTitleTag;  title.font = [UIFont systemFontOfSize:17];
		detail = [[UILabel alloc] init]; detail.tag = kDetailTag; detail.font = [UIFont systemFontOfSize:13];
		[title setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
		[detail setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
		[detail setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];

		textStack = [[UIStackView alloc] initWithArrangedSubviews:@[title, detail]];
		textStack.tag = kTextStackTag;
		textStack.axis = UILayoutConstraintAxisVertical;
		textStack.spacing = 2;

		root = [[UIStackView alloc] initWithArrangedSubviews:@[icon, textStack]];
		root.tag = kRootTag;
		root.axis = UILayoutConstraintAxisHorizontal;
		root.alignment = UIStackViewAlignmentCenter;
		root.spacing = 12;
		root.translatesAutoresizingMaskIntoConstraints = NO;
		[cv addSubview:root];

		UILayoutGuide *m = cv.layoutMarginsGuide;
		iconW = [icon.widthAnchor constraintEqualToConstant:40];
		iconH = [icon.heightAnchor constraintEqualToConstant:40];
		[NSLayoutConstraint activateConstraints:@[
			[root.leadingAnchor constraintEqualToAnchor:m.leadingAnchor],
			[root.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],
			[root.topAnchor constraintGreaterThanOrEqualToAnchor:cv.topAnchor constant:8],
			[root.bottomAnchor constraintLessThanOrEqualToAnchor:cv.bottomAnchor constant:-8],
			[root.centerYAnchor constraintEqualToAnchor:cv.centerYAnchor],
			iconW, iconH,
		]];
		objc_setAssociatedObject(cell, &kIconWKey, iconW, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		objc_setAssociatedObject(cell, &kIconHKey, iconH, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	} else {
		icon = (UIImageView *)[cv viewWithTag:kIconTag];
		title = (UILabel *)[cv viewWithTag:kTitleTag];
		detail = (UILabel *)[cv viewWithTag:kDetailTag];
		textStack = (UIStackView *)[cv viewWithTag:kTextStackTag];
		iconW = objc_getAssociatedObject(cell, &kIconWKey);
		iconH = objc_getAssociatedObject(cell, &kIconHKey);
	}

	title.text = self.text;
	title.textColor = self.textProperties.color ?: BSLabelColor();
	title.numberOfLines = self.textProperties.numberOfLines;
	if (self.textProperties.font) title.font = self.textProperties.font;

	detail.textColor = self.secondaryTextProperties.color ?: BSSecondaryLabelColor();
	detail.numberOfLines = self.secondaryTextProperties.numberOfLines;
	if (self.secondaryTextProperties.font) detail.font = self.secondaryTextProperties.font;
	if (self.secondaryAttributedText) { detail.attributedText = self.secondaryAttributedText; }
	else { detail.text = self.secondaryText; }
	BOOL hasSecondary = (self.secondaryAttributedText.length > 0) || (self.secondaryText.length > 0);

	UIImage *img = self.image;
	CGSize maxS = self.imageProperties.maximumSize;
	CGFloat box = maxS.width > 0 ? maxS.width : 40;
	if (img) {
		img = [BSCellContent image:img fittedTo:CGSizeMake(box, box) cornerRadius:self.imageProperties.cornerRadius];
		icon.image = img;
		icon.hidden = NO;
		iconW.constant = box; iconH.constant = box;
		if (self.imageProperties.tintColor && img.renderingMode == UIImageRenderingModeAlwaysTemplate) icon.tintColor = self.imageProperties.tintColor;
	} else {
		icon.image = nil;
		icon.hidden = YES;
	}

	BSCellStyle style = self.style;
	if (style == BSCellStyleCell && self.prefersSideBySideTextAndSecondaryText && hasSecondary) style = BSCellStyleValue;

	switch (style) {
		case BSCellStyleValue:
			textStack.axis = UILayoutConstraintAxisHorizontal;
			textStack.alignment = UIStackViewAlignmentCenter;
			textStack.spacing = 8;
			detail.textAlignment = NSTextAlignmentRight;
			detail.hidden = !hasSecondary;
			break;
		case BSCellStyleSubtitle:
			textStack.axis = UILayoutConstraintAxisVertical;
			textStack.alignment = UIStackViewAlignmentFill;
			textStack.spacing = self.textToSecondaryTextVerticalPadding > 0 ? self.textToSecondaryTextVerticalPadding : 2;
			detail.textAlignment = NSTextAlignmentLeft;
			detail.hidden = !hasSecondary;
			break;
		default:
			textStack.axis = UILayoutConstraintAxisVertical;
			textStack.alignment = UIStackViewAlignmentFill;
			textStack.spacing = 2;
			detail.textAlignment = NSTextAlignmentLeft;
			detail.hidden = !hasSecondary;
			break;
	}
}

// Görüntüyü verilen kutuya sığdırıp (aspect fit) köşelerini yuvarlar.
+ (UIImage *)image:(UIImage *)image fittedTo:(CGSize)maxSize cornerRadius:(CGFloat)radius
{
	if (!image) return nil;
	CGSize src = image.size;
	if (src.width <= 0 || src.height <= 0) return image;
	CGFloat scale = MIN(maxSize.width / src.width, maxSize.height / src.height);
	if (scale > 1) scale = 1;
	CGSize target = CGSizeMake(round(src.width * scale), round(src.height * scale));
	if (target.width <= 0 || target.height <= 0) return image;
	UIGraphicsBeginImageContextWithOptions(target, NO, 0.0);
	CGRect rect = CGRectMake(0, 0, target.width, target.height);
	if (radius > 0) [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] addClip];
	[image drawInRect:rect];
	UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return out ?: image;
}

@end
