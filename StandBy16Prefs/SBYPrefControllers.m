// StandBy16 settings: a clean root page, a Colors page and the advanced Trigger Methods page.
#import <UIKit/UIKit.h>
#import <notify.h>
#import <PhotosUI/PhotosUI.h>
#import <ImageIO/ImageIO.h>
#import "../SBYPages.h"

// Minimal declarations of the private Preferences classes (resolved at load time from Settings).
@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setValues:(NSArray *)values titles:(NSArray *)titles;
- (void)setButtonAction:(SEL)action;
@end

@interface PSListController : UIViewController <UITableViewDataSource, UITableViewDelegate>
- (void)reloadSpecifiers;
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
- (UITableView *)table;
- (PSSpecifier *)specifierAtIndexPath:(NSIndexPath *)indexPath;
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath;
@end

static NSString *const kDomain = @"com.miron302.standby16";
enum { kCellLink = 1, kCellLinkList = 2, kCellSwitch = 6, kCellEditText = 8, kCellButton = 13 };

static NSUserDefaults *SBYDefaults(void) {
    static NSUserDefaults *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [[NSUserDefaults alloc] initWithSuiteName:kDomain]; });
    return d;
}

#pragma mark - Specifier helpers

static PSSpecifier *SBYGroup(NSString *title, NSString *footer) {
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:title ?: @""];
    if (footer) [g setProperty:footer forKey:@"footerText"];
    return g;
}

static PSSpecifier *SBYSpec(id target, NSString *label, Class detail, NSInteger cell, NSString *key, id def) {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:label target:target
                                                       set:key ? @selector(setPreferenceValue:specifier:) : (SEL)0
                                                       get:key ? @selector(readPreferenceValue:) : (SEL)0
                                                    detail:detail cell:cell edit:nil];
    if (key) {
        [s setProperty:kDomain forKey:@"defaults"];
        [s setProperty:key forKey:@"key"];
        [s setProperty:label forKey:@"label"];
        if (def) [s setProperty:def forKey:@"default"];
    }
    return s;
}

static PSSpecifier *SBYSwitch(id target, NSString *label, NSString *key, BOOL def) {
    return SBYSpec(target, label, nil, kCellSwitch, key, @(def));
}

static PSSpecifier *SBYList(id target, NSString *label, NSString *key, NSArray *titles, id def) {
    PSSpecifier *s = SBYSpec(target, label, NSClassFromString(@"PSListItemsController"), kCellLinkList, key, def);
    NSMutableArray *values = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) [values addObject:@(i)];
    [s setValues:values titles:titles];
    return s;
}

static PSSpecifier *SBYText(id target, NSString *label, NSString *key, NSString *def) {
    return SBYSpec(target, label, nil, kCellEditText, key, def);
}

static PSSpecifier *SBYLink(id target, NSString *label, Class detail) {
    return SBYSpec(target, label, detail, kCellLink, nil, nil);
}

static PSSpecifier *SBYButton(id target, NSString *label, SEL action) {
    PSSpecifier *s = SBYSpec(target, label, nil, kCellButton, nil, nil);
    [s setButtonAction:action];
    return s;
}

// Coloured rounded icon, like the rows in Apple's own Settings.
static PSSpecifier *SBYIcon(PSSpecifier *s, NSString *symbol, UIColor *color) {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(29, 29)];
    UIImage *img = [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 29, 29) cornerRadius:7] fill];
        UIImage *sym = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]];
        sym = [sym imageWithTintColor:[UIColor whiteColor] renderingMode:UIImageRenderingModeAlwaysOriginal];
        [sym drawAtPoint:CGPointMake((29 - sym.size.width) / 2, (29 - sym.size.height) / 2)];
    }];
    [s setProperty:img forKey:@"iconImage"];
    return s;
}

#pragma mark - Live preview (the real StandBy pages, scaled down into a little phone)

@interface SBYPreviewHeader : UIView
- (void)start;
- (void)stop;
@end

@implementation SBYPreviewHeader {
    UIView *_phone, *_screen;
    UIScrollView *_chips;
    NSMutableArray<UIButton *> *_buttons;
    SBYPageView *_page;
    NSInteger _style;
    NSTimer *_timer;
}
- (instancetype)initWithFrame:(CGRect)f {
    if (!(self = [super initWithFrame:f])) return nil;
    _phone = [UIView new];
    _phone.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    _phone.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1].CGColor;
    _phone.layer.borderWidth = 1.5;
    _screen = [UIView new];
    _screen.backgroundColor = [UIColor blackColor];
    _screen.clipsToBounds = YES;
    _screen.userInteractionEnabled = NO;
    [_phone addSubview:_screen];
    [self addSubview:_phone];
    _chips = [UIScrollView new];
    _chips.showsHorizontalScrollIndicator = NO;
    [self addSubview:_chips];
    _buttons = [NSMutableArray array];
    [SBYClockStyleNames() enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:name forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        b.layer.cornerRadius = 15;
        b.tag = i;
        [b addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside];
        [self->_chips addSubview:b];
        [self->_buttons addObject:b];
    }];
    _style = MAX(0, MIN((NSInteger)_buttons.count - 1, [SBYDefaults() integerForKey:@"lastStyle"]));
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = MIN(self.bounds.size.width - 40, 340), h = w * 375.0 / 812.0;
    _phone.frame = CGRectMake((self.bounds.size.width - w - 12) / 2, 14, w + 12, h + 12);
    _phone.layer.cornerRadius = 26;
    _screen.frame = CGRectMake(6, 6, w, h);
    _screen.layer.cornerRadius = 20;
    [self placePage];
    CGFloat x = 16;
    for (UIButton *b in _buttons) {
        CGFloat bw = [b.titleLabel.text sizeWithAttributes:@{ NSFontAttributeName: b.titleLabel.font }].width + 26;
        b.frame = CGRectMake(x, 0, bw, 30);
        x += bw + 8;
    }
    _chips.frame = CGRectMake(0, CGRectGetMaxY(_phone.frame) + 12, self.bounds.size.width, 30);
    _chips.contentSize = CGSizeMake(x + 8, 30);
    [self styleChips];
}
- (void)styleChips {
    for (UIButton *b in _buttons) {
        BOOL on = b.tag == _style;
        b.backgroundColor = on ? [UIColor systemBlueColor] : [UIColor tertiarySystemFillColor];
        [b setTitleColor:on ? [UIColor whiteColor] : [UIColor labelColor] forState:UIControlStateNormal];
    }
}
- (void)placePage {
    if (!_page || !_screen.bounds.size.width) return;
    CGFloat k = _screen.bounds.size.width / 812.0;
    _page.transform = CGAffineTransformIdentity;
    _page.bounds = CGRectMake(0, 0, 812, 375);
    _page.center = CGPointMake(_screen.bounds.size.width / 2, _screen.bounds.size.height / 2);
    _page.transform = CGAffineTransformMakeScale(k, k);
}
- (void)load {
    UIView *old = _page;
    _page = [[SBYClockStyleClasses()[_style] alloc] initWithFrame:CGRectMake(0, 0, 812, 375)];
    _page.theme = [SBYTheme current];
    [self placePage];
    _page.alpha = 0;
    [_screen addSubview:_page];
    [_page tick];
    UIView *next = _page;
    [UIView animateWithDuration:0.3 animations:^{ next.alpha = 1; } completion:^(BOOL f) { [old removeFromSuperview]; }];
}
// Tapping a name also makes it the face StandBy opens with.
- (void)pick:(UIButton *)b {
    _style = b.tag;
    [SBYDefaults() setInteger:_style forKey:@"lastStyle"];
    [SBYDefaults() setInteger:1 forKey:@"lastView"];
    [SBYDefaults() synchronize];
    [self styleChips];
    [self load];
}
- (void)tick { _page.theme = [SBYTheme current]; [_page tick]; }
- (void)start {
    [self stop];
    _style = MAX(0, MIN((NSInteger)_buttons.count - 1, [SBYDefaults() integerForKey:@"lastStyle"]));
    [self styleChips];
    [self load];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
}
- (void)stop {
    [_timer invalidate];
    _timer = nil;
    [_page removeFromSuperview];
    _page = nil;
}
@end

#pragma mark - Colour storage ("RRGGBB" hex strings the tweak reads)

static UIColor *SBYColorFromHex(NSString *hex) {
    if (hex.length != 6) return nil;
    unsigned v = 0;
    if (![[NSScanner scannerWithString:hex] scanHexInt:&v]) return nil;
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
}

static NSString *SBYHexFromColor(UIColor *c) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [c getRed:&r green:&g blue:&b alpha:&a];
    return [NSString stringWithFormat:@"%02X%02X%02X", (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255)];
}

#pragma mark - Base

@interface SBYBaseController : PSListController
- (NSArray *)buildSpecifiers;
@end

@implementation SBYBaseController
- (NSArray *)specifiers {
    NSArray *s = [self valueForKey:@"_specifiers"];
    if (!s) {
        s = [self buildSpecifiers];
        [self setValue:s forKey:@"_specifiers"];
    }
    return s;
}
- (NSArray *)buildSpecifiers { return @[]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSpecifiers];
}
@end

#pragma mark - Photos

@interface SBYPhotosController : SBYBaseController <PHPickerViewControllerDelegate> @end

@implementation SBYPhotosController
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Photos"; }

- (NSUInteger)photoCount {
    NSUInteger n = 0;
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:SBY_PHOTO_DIR error:nil])
        if ([f hasSuffix:@".jpg"]) n++;
    return n;
}

- (NSArray *)buildSpecifiers {
    NSUInteger n = [self photoCount];
    return @[
        SBYGroup(@"Background", [NSString stringWithFormat:@"%lu photo%@ selected. StandBy16 keeps its own copy of each one.", (unsigned long)n, n == 1 ? @"" : @"s"]),
        SBYIcon(SBYButton(self, @"Add Photos", @selector(choose)), @"plus", [UIColor systemBlueColor]),
        SBYIcon(SBYButton(self, @"Remove All Photos", @selector(removeAll)), @"trash.fill", [UIColor systemRedColor]),
        SBYGroup(@"Slideshow", @"How long each photo stays before fading to the next. Tap a photo in StandBy to skip ahead."),
        SBYList(self, @"Change every", @"photoInterval", @[@"30 seconds", @"10 seconds", @"1 minute", @"5 minutes"], @0),
    ];
}

- (void)choose {
    PHPickerConfiguration *cfg = [PHPickerConfiguration new];
    cfg.selectionLimit = 30;
    cfg.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *pk = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    pk.delegate = self;
    [self presentViewController:pk animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    [[NSFileManager defaultManager] createDirectoryAtPath:SBY_PHOTO_DIR withIntermediateDirectories:YES attributes:nil error:nil];
    dispatch_group_t group = dispatch_group_create();
    long long stamp = (long long)([NSDate date].timeIntervalSince1970 * 1000);
    __block NSUInteger failed = 0;
    [results enumerateObjectsUsingBlock:^(PHPickerResult *res, NSUInteger i, BOOL *stop) {
        dispatch_group_enter(group);
        [res.itemProvider loadFileRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSURL *url, NSError *error) {
            BOOL ok = NO;
            CGImageSourceRef src = url ? CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL) : NULL;
            if (src) {
                // screen-sized, upright copy: keeps SpringBoard's memory use low
                NSDictionary *o = @{ (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                                     (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                                     (id)kCGImageSourceThumbnailMaxPixelSize: @2000 };
                CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)o);
                if (cg) {
                    NSString *name = [NSString stringWithFormat:@"%lld-%03lu.jpg", stamp, (unsigned long)i];
                    ok = [UIImageJPEGRepresentation([UIImage imageWithCGImage:cg], 0.85) writeToFile:[SBY_PHOTO_DIR stringByAppendingPathComponent:name] atomically:YES];
                    CGImageRelease(cg);
                }
                CFRelease(src);
            }
            if (!ok) @synchronized (group) { failed++; }
            dispatch_group_leave(group);
        }];
    }];
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        [self reloadSpecifiers];
        if (!failed) return;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Some photos weren't added"
            message:[NSString stringWithFormat:@"%lu couldn't be loaded or saved.", (unsigned long)failed] preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    });
}

- (void)removeAll {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Remove all photos?"
        message:@"Only StandBy16's copies are deleted. Your photo library isn't touched." preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Remove" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[NSFileManager defaultManager] removeItemAtPath:SBY_PHOTO_DIR error:nil];
        [self reloadSpecifiers];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}
@end

#pragma mark - Night mode (with a schedule)

@interface SBYNightController : SBYBaseController @end

@implementation SBYNightController
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Night Mode"; }

- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray arrayWithObject:SBYGroup(@"", @"Automatic turns night mode on in a dark room. Scheduled turns it on and off at the times you choose.")];
    NSArray *names = @[ @"Automatic", @"Always", @"Never", @"Scheduled" ];
    for (NSUInteger i = 0; i < names.count; i++) {
        PSSpecifier *s = SBYButton(self, names[i], @selector(pickMode:));
        [s setProperty:@(i) forKey:@"mode"];
        [specs addObject:s];
    }
    if ([SBYDefaults() integerForKey:@"nightMode"] == 3) {
        [specs addObject:SBYGroup(@"Schedule", @"An end time earlier than the start time means it runs overnight.")];
        for (NSArray *row in @[ @[ @"Starts", @"nightStartMin" ], @[ @"Ends", @"nightEndMin" ] ]) {
            PSSpecifier *s = SBYButton(self, row[0], @selector(noop));
            [s setProperty:row[1] forKey:@"timeKey"];
            [specs addObject:s];
        }
    }
    return specs;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [super tableView:tv cellForRowAtIndexPath:ip];
    PSSpecifier *s = [self specifierAtIndexPath:ip];
    NSNumber *mode = [s propertyForKey:@"mode"];
    NSString *key = [s propertyForKey:@"timeKey"];
    cell.accessoryView = nil;   // cells are reused
    cell.accessoryType = (mode && mode.integerValue == [SBYDefaults() integerForKey:@"nightMode"]) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    if (key) {
        NSInteger def = [key isEqualToString:@"nightStartMin"] ? 21 * 60 : 7 * 60;
        NSInteger mins = [SBYDefaults() objectForKey:key] ? [SBYDefaults() integerForKey:key] : def;
        UIDatePicker *p = [UIDatePicker new];
        p.datePickerMode = UIDatePickerModeTime;
        p.preferredDatePickerStyle = UIDatePickerStyleCompact;
        p.date = [[NSCalendar currentCalendar] dateBySettingHour:mins / 60 minute:mins % 60 second:0 ofDate:[NSDate date] options:0] ?: [NSDate date];
        p.accessibilityIdentifier = key;
        [p addTarget:self action:@selector(timeChanged:) forControlEvents:UIControlEventValueChanged];
        [p sizeToFit];
        cell.accessoryView = p;
    }
    return cell;
}

- (void)pickMode:(PSSpecifier *)s {
    [SBYDefaults() setInteger:[[s propertyForKey:@"mode"] integerValue] forKey:@"nightMode"];
    [SBYDefaults() synchronize];
    [self reloadSpecifiers];
}
- (void)timeChanged:(UIDatePicker *)p {
    NSDateComponents *dc = [[NSCalendar currentCalendar] components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:p.date];
    [SBYDefaults() setInteger:dc.hour * 60 + dc.minute forKey:p.accessibilityIdentifier];
    [SBYDefaults() synchronize];
}
- (void)noop {}
@end

#pragma mark - Colors

@interface SBYColorsController : SBYBaseController <UIColorPickerViewControllerDelegate> @end

@implementation SBYColorsController {
    NSString *_editingKey;
}

- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Colors"; }

- (NSArray *)buildSpecifiers {
    PSSpecifier *normal = SBYButton(self, @"Color", @selector(chooseNormal));
    [normal setProperty:@"normalColorHex" forKey:@"colorKey"];
    PSSpecifier *night = SBYButton(self, @"Color", @selector(chooseNight));
    [night setProperty:@"nightColorHex" forKey:@"colorKey"];
    return @[
        SBYGroup(@"Normal mode", @"The color of the clock and widgets in normal light. Leave it on default for each style's own look."),
        normal,
        SBYButton(self, @"Use default", @selector(resetNormal)),
        SBYGroup(@"Night mode", @"The color used in a dark room. Red by default, which is easiest on the eyes."),
        night,
        SBYButton(self, @"Use default", @selector(resetNight)),
    ];
}

// Colour swatch on the right of each "Color" row
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [super tableView:tv cellForRowAtIndexPath:ip];
    NSString *key = [[self specifierAtIndexPath:ip] propertyForKey:@"colorKey"];
    if (key) {
        UIColor *c = [self currentColorForKey:key];
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 30, 30)];
        dot.backgroundColor = c;
        dot.layer.cornerRadius = 15;
        dot.layer.borderWidth = 1;
        dot.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.5].CGColor;
        cell.accessoryView = dot;
    }
    return cell;
}

- (UIColor *)currentColorForKey:(NSString *)key {
    UIColor *c = SBYColorFromHex([SBYDefaults() stringForKey:key]);
    if (c) return c;
    return [key isEqualToString:@"nightColorHex"] ? [UIColor colorWithRed:1 green:0 blue:0 alpha:1] : [UIColor whiteColor];
}

- (void)pickForKey:(NSString *)key title:(NSString *)title {
    _editingKey = key;
    UIColorPickerViewController *pk = [UIColorPickerViewController new];
    pk.supportsAlpha = NO;
    pk.selectedColor = [self currentColorForKey:key];
    pk.delegate = self;
    pk.title = title;
    [self presentViewController:pk animated:YES completion:nil];
}
- (void)chooseNormal { [self pickForKey:@"normalColorHex" title:@"Normal mode color"]; }
- (void)chooseNight { [self pickForKey:@"nightColorHex" title:@"Night mode color"]; }

- (void)colorPickerViewController:(UIColorPickerViewController *)vc didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    if (!_editingKey) return;
    [SBYDefaults() setObject:SBYHexFromColor(color) forKey:_editingKey];
    [SBYDefaults() synchronize];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)vc { [self reloadSpecifiers]; }

- (void)resetKey:(NSString *)key {
    [SBYDefaults() removeObjectForKey:key];
    [SBYDefaults() synchronize];
    [self reloadSpecifiers];
}
- (void)resetNormal { [self resetKey:@"normalColorHex"]; }
- (void)resetNight { [self resetKey:@"nightColorHex"]; }
@end

#pragma mark - Trigger Methods (advanced, every change asks first)

@interface SBYTriggerController : SBYBaseController
- (void)setPreferenceValueDirect:(id)value specifier:(PSSpecifier *)specifier;
@end

@implementation SBYTriggerController

- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Advanced"; }

- (NSArray *)buildSpecifiers {
    return @[
        SBYGroup(@"Preview", @"Try StandBy without plugging in or turning the phone."),
        SBYButton(self, @"Preview StandBy", @selector(previewNow)),
        SBYButton(self, @"Open Preview App", @selector(openPreviewApp)),

        SBYGroup(@"Weather", @"Used by the weather widget and the world clock."),
        SBYText(self, @"City", @"cityName", @"London"),
        SBYText(self, @"Latitude", @"latitude", @"51.5072"),
        SBYText(self, @"Longitude", @"longitude", @"-0.1276"),
        SBYSwitch(self, @"Fahrenheit", @"fahrenheit", NO),

        SBYGroup(@"Trigger methods", @"These options change how StandBy16 detects the trigger (locked + charging + sideways). Changing them is NOT recommended. The first option in every list is the default and the most stable."),
        SBYList(self, @"Orientation detection", @"orientationMethod", @[@"Accelerometer (default)", @"System orientation", @"Either one", @"Ignore (always sideways)"], @0),
        SBYList(self, @"Orientation direction", @"orientationFlip", @[@"Normal (default)", @"Flipped 180°"], @0),
        SBYList(self, @"Lock detection", @"lockMethod", @[@"Lock screen manager (default)", @"Lock-state notification", @"Either one"], @0),
        SBYList(self, @"Screen state", @"screenMethod", @[@"Backlight controller (default)", @"Blank-screen notification", @"Ignore screen state"], @0),
        SBYList(self, @"Settle delay", @"stillnessMethod", @[@"Quick, 0.25s (default)", @"Off (show immediately)", @"Relaxed, 0.8s"], @0),
        SBYList(self, @"Overlay method", @"overlayMethod", @[@"Inside the lock screen (default)", @"Separate window"], @0),
        SBYGroup(@"Diagnostics", @"Test mode shows StandBy whenever the phone is locked, ignoring charging and rotation. The log is /var/mobile/Library/Logs/StandBy16.log"),
        SBYSwitch(self, @"Test mode", @"forceShow", NO),
        SBYSwitch(self, @"Debug log", @"debug", YES),
        SBYGroup(@"", nil),
        SBYButton(self, @"Reset all to defaults", @selector(resetAll)),
    ];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    // weather settings are harmless: save them without the warning
    if ([@[ @"cityName", @"latitude", @"longitude", @"fahrenheit" ] containsObject:[specifier propertyForKey:@"key"]]) {
        [self setPreferenceValueDirect:value specifier:specifier];
        return;
    }
    id current = [self readPreferenceValue:specifier];
    if ([current isEqual:value]) return;

    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"WARNING!"
                         message:@"Changing these methods is NOT recommended!! If you want maximum stability, keep the default one!! Change this at your own risk."
                  preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"Continue changing" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *act) {
        [weakSelf setPreferenceValueDirect:value specifier:specifier];
        [weakSelf reloadSpecifiers];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *act) {
        [weakSelf setPreferenceValueDirect:[specifier propertyForKey:@"default"] specifier:specifier];
        [weakSelf reloadSpecifiers];
    }]];
    UIViewController *host = self.navigationController ?: self;
    while (host.presentedViewController) host = host.presentedViewController;
    [host presentViewController:ac animated:YES completion:nil];
}

// The real write (PSListController's own implementation), bypassing the popup.
- (void)setPreferenceValueDirect:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
}

- (void)previewNow { notify_post("com.miron302.standby16/preview"); }
- (void)openPreviewApp { notify_post("com.miron302.standby16/openapp"); }

- (void)resetAll {
    for (NSString *k in @[@"orientationMethod", @"orientationFlip", @"lockMethod", @"screenMethod", @"stillnessMethod", @"overlayMethod", @"forceShow", @"debug"])
        [SBYDefaults() removeObjectForKey:k];
    [SBYDefaults() synchronize];
    [self reloadSpecifiers];
}
@end

#pragma mark - Experimental

@interface SBYExperimentalController : SBYBaseController @end

@implementation SBYExperimentalController
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Experimental"; }

// "Use Cylinder" is greyed out when Cylinder Reborn isn't installed.
- (BOOL)cylinderInstalled {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in @[ @"/var/jb/Library/MobileSubstrate/DynamicLibraries/Cylinder.dylib", @"/var/jb/usr/lib/TweakInject/Cylinder.dylib",
                           @"/Library/MobileSubstrate/DynamicLibraries/Cylinder.dylib" ])
        if ([fm fileExistsAtPath:p]) return YES;
    return NO;
}

- (NSArray *)buildSpecifiers {
    BOOL has = [self cylinderInstalled];
    NSString *note = @"Cylinder compatibility is heavily experimental. It may cause rendering and performance issues.";
    if (!has) note = [note stringByAppendingString:@"\n\nNeeds Cylinder Reborn 1.2.0 or later."];
    PSSpecifier *cylinder = SBYSwitch(self, @"Use Cylinder effect", @"cylinderSwipe", NO);
    [cylinder setProperty:@(has) forKey:@"enabled"];
    return @[
        SBYGroup(@"", note),
        cylinder,
        SBYGroup(@"", @"On: StandBy only starts while charging. Off: it starts whenever the phone is locked and sideways, which uses more battery."),
        SBYSwitch(self, @"Require Charging", @"requireCharging", YES),
    ];
}
@end

#pragma mark - Root

@interface SBYRootController : SBYBaseController @end

@implementation SBYRootController {
    SBYPreviewHeader *_header;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"StandBy16";
    _header = [[SBYPreviewHeader alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 232)];
    _header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.table.tableHeaderView = _header;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [_header start]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [_header stop]; }

- (NSArray *)buildSpecifiers {
    NSString *version = [[NSBundle bundleForClass:[self class]] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    return @[
        SBYGroup(@"", @"Lock your phone, plug it in and turn it sideways."),
        SBYIcon(SBYSwitch(self, @"StandBy", @"enabled", YES), @"clock.fill", [UIColor systemGreenColor]),

        SBYGroup(@"Look", nil),
        SBYIcon(SBYLink(self, @"Photos", [SBYPhotosController class]), @"photo.fill", [UIColor systemPinkColor]),
        SBYIcon(SBYLink(self, @"Colors", [SBYColorsController class]), @"paintpalette.fill", [UIColor systemIndigoColor]),
        SBYIcon(SBYLink(self, @"Night Mode", [SBYNightController class]), @"moon.fill", [UIColor systemRedColor]),
        SBYIcon(SBYSwitch(self, @"Always On", @"alwaysOn", NO), @"sun.max.fill", [UIColor systemOrangeColor]),
        SBYIcon(SBYSwitch(self, @"Show Seconds", @"showSeconds", NO), @"stopwatch.fill", [UIColor systemBlueColor]),

        SBYGroup(@"Show", nil),
        SBYIcon(SBYSwitch(self, @"Now Playing", @"nowPlaying", YES), @"music.note", [UIColor systemPinkColor]),
        SBYIcon(SBYSwitch(self, @"Timers", @"timerActivity", YES), @"timer", [UIColor systemOrangeColor]),
        SBYIcon(SBYSwitch(self, @"Notifications", @"notifications", YES), @"bell.fill", [UIColor systemRedColor]),
        SBYIcon(SBYSwitch(self, @"Calls", @"callsView", YES), @"phone.fill", [UIColor systemGreenColor]),
        SBYIcon(SBYSwitch(self, @"Alarms", @"alarmView", YES), @"alarm.fill", [UIColor systemOrangeColor]),
        SBYIcon(SBYSwitch(self, @"Smart Rotate", @"smartRotate", YES), @"arrow.triangle.2.circlepath", [UIColor systemTealColor]),

        SBYGroup(@"", [NSString stringWithFormat:@"StandBy16 %@\nMade by miron302", version]),
        SBYIcon(SBYLink(self, @"Experimental", [SBYExperimentalController class]), @"testtube.2", [UIColor systemPurpleColor]),
        SBYIcon(SBYLink(self, @"Advanced", [SBYTriggerController class]), @"gearshape.fill", [UIColor systemGrayColor]),
    ];
}

@end
