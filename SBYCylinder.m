#import "SBYCylinder.h"
#import "SBYTheme.h"
#import <dlfcn.h>
#import <mach-o/dyld.h>

#define SBY_COLS 6
#define SBY_ROWS 4

typedef BOOL (*SBYManipulateFn)(id context, CGFloat offset, u_int32_t rand);
static SBYManipulateFn sManipulate;
static CGSize *sScreenSize;   // Cylinder's idea of the screen size (portrait); swapped while we call it

@interface NSObject (SBYCylinderContext)
+ (id)contextForPage:(id)page;
+ (void)pageWillLayOutIcons:(id)page;   // restores the page and returns its context to Cylinder's pool
- (void)prepareForFrame;
- (void)finishFrame;
@end

@interface SBYCylTile : UIView @end
@implementation SBYCylTile
- (id)icon { return nil; }   // Cylinder asks icon views for their icon; nil makes it use reading order
@end

// Quacks like an SBIconListView, as far as Cylinder's engine needs.
@interface SBYCylPage : UIView
@property (nonatomic, strong) NSArray<UIView *> *tiles;
@end
@implementation SBYCylPage
- (void)enumerateIconViewsUsingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    BOOL stop = NO;
    for (NSUInteger i = 0; i < self.tiles.count && !stop; i++) block(self.tiles[i], i, &stop);
}
- (NSUInteger)maximumIconCount { return SBY_COLS * SBY_ROWS; }
- (NSUInteger)iconColumnsForCurrentOrientation { return SBY_COLS; }
- (NSUInteger)iconRowsForCurrentOrientation { return SBY_ROWS; }
- (void)setIconsNeedLayout {}
@end

@implementation SBYCylinder {
    UIView *_overlay, *_slotA, *_slotB;
    SBYCylPage *_pageA, *_pageB;
    int _dir;
    u_int32_t _seed;
    BOOL _failed, _done;
    CADisplayLink *_link;
    CGFloat _from, _target;
    CFTimeInterval _start;
    void (^_completion)(void);
}

+ (BOOL)available {
    if (sManipulate) return YES;
    Class ctx = NSClassFromString(@"CylinderPageContext");
    if (![ctx respondsToSelector:@selector(contextForPage:)] || ![ctx respondsToSelector:@selector(pageWillLayOutIcons:)]) return NO;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !strstr(name, "/Cylinder.dylib")) continue;
        void *h = dlopen(name, RTLD_NOLOAD | RTLD_NOW);
        if (!h) continue;
        sManipulate = (SBYManipulateFn)dlsym(h, "manipulate");
        sScreenSize = (CGSize *)dlsym(h, "CylinderScreenSize");
        break;
    }
    if (!sManipulate) SBYLogf(@"cylinder: engine not reachable");
    return sManipulate != NULL;
}

static SBYCylPage *SBYSlice(UIView *source, CGSize size) {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    UIImage *img = [r imageWithActions:^(UIGraphicsImageRendererContext *c) { [source.layer renderInContext:c.CGContext]; }];
    SBYCylPage *page = [[SBYCylPage alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
    NSMutableArray *tiles = [NSMutableArray array];
    CGFloat w = size.width / SBY_COLS, h = size.height / SBY_ROWS;
    for (int row = 0; row < SBY_ROWS; row++) {
        for (int col = 0; col < SBY_COLS; col++) {
            SBYCylTile *t = [[SBYCylTile alloc] initWithFrame:CGRectMake(col * w, row * h, w, h)];
            t.layer.contents = (__bridge id)img.CGImage;
            t.layer.contentsRect = CGRectMake((CGFloat)col / SBY_COLS, (CGFloat)row / SBY_ROWS, 1.0 / SBY_COLS, 1.0 / SBY_ROWS);
            t.layer.compositingFilter = @"screenBlendMode";   // black parts don't cover the other page
            [page addSubview:t];
            [tiles addObject:t];
        }
    }
    page.tiles = tiles;
    return page;
}

- (instancetype)initWithContainer:(UIView *)container from:(UIView *)from to:(UIView *)to direction:(int)dir {
    if (!(self = [super init]) || ![SBYCylinder available]) return nil;
    CGSize size = container.bounds.size;
    _dir = dir;
    _seed = arc4random();
    _overlay = [[UIView alloc] initWithFrame:container.bounds];
    _overlay.backgroundColor = [UIColor blackColor];
    _overlay.userInteractionEnabled = NO;
    _slotA = [[UIView alloc] initWithFrame:_overlay.bounds];
    _slotB = [[UIView alloc] initWithFrame:_overlay.bounds];
    _pageA = SBYSlice(from, size);
    _pageB = SBYSlice(to, size);
    [_slotA addSubview:_pageA];
    [_slotB addSubview:_pageB];
    [_overlay addSubview:_slotA];
    [_overlay addSubview:_slotB];
    [container addSubview:_overlay];
    self.progress = 0.001;
    if (_failed) { [self cleanup]; return nil; }
    return self;
}

- (void)runPage:(SBYCylPage *)page offset:(CGFloat)offset {
    Class cls = NSClassFromString(@"CylinderPageContext");
    id ctx = [cls contextForPage:page];
    CGSize saved = CGSizeZero;
    if (sScreenSize) { saved = *sScreenSize; *sScreenSize = _overlay.bounds.size; }
    [ctx prepareForFrame];
    if (!sManipulate(ctx, offset, _seed)) _failed = YES;
    [ctx finishFrame];
    if (sScreenSize) *sScreenSize = saved;
}

// Cylinder effects are written for sideways paging, so the faces travel sideways while you swipe up or down.
- (void)setProgress:(CGFloat)p {
    _progress = MAX(0, MIN(1, p));
    if (!_overlay) return;
    CGFloat W = _overlay.bounds.size.width, off = _dir * _progress * W;
    _slotA.center = CGPointMake(W / 2 - off, _slotA.center.y);
    _slotB.center = CGPointMake(W / 2 + _dir * W - off, _slotB.center.y);
    @try {
        [self runPage:_pageA offset:off];
        [self runPage:_pageB offset:off - _dir * W];
    } @catch (NSException *e) {
        SBYLogf(@"cylinder: %@", e);
        _failed = YES;
    }
}

- (void)animateTo:(CGFloat)target completion:(void (^)(void))completion {
    _from = _progress;
    _target = target;
    _completion = [completion copy];
    _start = CACurrentMediaTime();
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step)];
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)step {
    CGFloat k = MIN(1, (CACurrentMediaTime() - _start) / 0.45);
    self.progress = _from + (_target - _from) * (1 - pow(1 - k, 3));
    if (k >= 1) [self finish];
}

- (void)cleanup {
    [_link invalidate];
    _link = nil;
    Class cls = NSClassFromString(@"CylinderPageContext");
    if (_pageA) [cls pageWillLayOutIcons:_pageA];
    if (_pageB) [cls pageWillLayOutIcons:_pageB];
    [_overlay removeFromSuperview];
    _overlay = nil;
    _pageA = _pageB = nil;
}

- (void)finish {
    if (_done) return;
    _done = YES;
    [self cleanup];
    void (^c)(void) = _completion;
    _completion = nil;
    if (c) c();
}
@end
