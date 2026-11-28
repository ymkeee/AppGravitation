#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreMotion/CoreMotion.h>

// Preferences
static BOOL _pfTweakEnabled = YES;
static BOOL _pfFingerGravityEnabled = YES;
static CGFloat _pfGravityStrength = 0.85;

#define kPrefsIdentifier CFSTR("com.appgravitation.prefs")
#define kPrefsNotification CFSTR("com.appgravitation.prefs/ReloadPrefs")
#define kPrefsPath @"/var/mobile/Library/Preferences/com.appgravitation.prefs.plist"

@interface AGVItemRecord : NSObject
@property (nonatomic, weak) UIView *originalView;
@property (nonatomic, strong) UIView *snapshotView;
@property (nonatomic, assign) CGPoint originalCenter;
@end

@implementation AGVItemRecord
@end

@interface AGVOverlayView : UIView <UICollisionBehaviorDelegate>
@property (nonatomic, strong) UIDynamicAnimator *animator;
@property (nonatomic, strong) UIGravityBehavior *gravityBehavior;
@property (nonatomic, strong) UICollisionBehavior *collisionBehavior;
@property (nonatomic, strong) UIFieldBehavior *fingerGravityBehavior;
@property (nonatomic, strong) CMMotionManager *motionManager;
@property (nonatomic, strong) NSMutableArray<AGVItemRecord *> *records;
@property (nonatomic, assign) BOOL fingerGravityEnabled;
@property (nonatomic, assign) CGFloat gravityStrength;
@end

@implementation AGVOverlayView

- (void)startWithRecords:(NSArray<AGVItemRecord *> *)records {
    self.records = [records mutableCopy];
    self.backgroundColor = [UIColor clearColor];
    self.userInteractionEnabled = self.fingerGravityEnabled;

    NSMutableArray<UIView *> *items = [NSMutableArray arrayWithCapacity:records.count];
    for (AGVItemRecord *rec in records) {
        [self addSubview:rec.snapshotView];
        [items addObject:rec.snapshotView];
        rec.originalView.hidden = YES;
    }

    self.animator = [[UIDynamicAnimator alloc] initWithReferenceView:self];

    UIDynamicItemBehavior *itemBehavior = [[UIDynamicItemBehavior alloc] initWithItems:items];
    itemBehavior.elasticity = 0.25;
    itemBehavior.friction = 0.4;
    itemBehavior.resistance = 0.9;
    itemBehavior.angularResistance = 1.6;

    self.gravityBehavior = [[UIGravityBehavior alloc] initWithItems:items];
    self.gravityBehavior.gravityDirection = CGVectorMake(0.0, 0.6);

    self.collisionBehavior = [[UICollisionBehavior alloc] initWithItems:items];
    self.collisionBehavior.translatesReferenceBoundsIntoBoundary = YES;
    self.collisionBehavior.collisionMode = UICollisionBehaviorModeEverything;
    self.collisionBehavior.collisionDelegate = self;

    [self.animator addBehavior:itemBehavior];
    [self.animator addBehavior:self.collisionBehavior];
    [self.animator addBehavior:self.gravityBehavior];

    __weak AGVOverlayView *weakSelf = self;
    self.motionManager = [[CMMotionManager alloc] init];
    if (self.motionManager.deviceMotionAvailable) {
        self.motionManager.deviceMotionUpdateInterval = 1.0 / 60.0;
        [self.motionManager startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue]
                                                withHandler:^(CMDeviceMotion * _Nullable motion, NSError * _Nullable error) {
            if (error || !motion) return;
            CGFloat s = weakSelf.gravityStrength;
            weakSelf.gravityBehavior.gravityDirection = CGVectorMake(motion.gravity.x * s, -motion.gravity.y * s);
        }];
    }
}

- (void)stopAndRestoreWithCompletion:(void (^)(void))completion {
    [self.motionManager stopDeviceMotionUpdates];
    self.motionManager = nil;

    [self.animator removeAllBehaviors];
    self.animator = nil;
    self.gravityBehavior = nil;
    self.collisionBehavior = nil;
    self.fingerGravityBehavior = nil;
    self.userInteractionEnabled = NO;

    NSArray<AGVItemRecord *> *recordsCopy = [self.records copy];

    [UIView animateWithDuration:1.2
                          delay:0.0
         usingSpringWithDamping:0.85
          initialSpringVelocity:1.0
                        options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        for (AGVItemRecord *rec in recordsCopy) {
            rec.snapshotView.transform = CGAffineTransformIdentity;
            rec.snapshotView.center = rec.originalCenter;
        }
    } completion:^(BOOL finished) {
        for (AGVItemRecord *rec in recordsCopy) {
            if (rec.originalView) {
                rec.originalView.hidden = NO;
            }
            [rec.snapshotView removeFromSuperview];
        }
        [self removeFromSuperview];
        if (completion) completion();
    }];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.fingerGravityEnabled) return;
    UITouch *touch = [touches anyObject];
    if (!touch) return;

    CGPoint point = [touch locationInView:self];
    if (!self.fingerGravityBehavior) {
        self.fingerGravityBehavior = [UIFieldBehavior radialGravityFieldWithPosition:point];
        for (AGVItemRecord *rec in self.records) {
            [self.fingerGravityBehavior addItem:rec.snapshotView];
        }
        self.fingerGravityBehavior.strength = 50.0;
        self.fingerGravityBehavior.minimumRadius = 100.0;
        self.fingerGravityBehavior.region = [UIRegion infiniteRegion];
        [self.animator addBehavior:self.fingerGravityBehavior];
    } else {
        self.fingerGravityBehavior.position = point;
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.fingerGravityEnabled || !self.fingerGravityBehavior) return;
    UITouch *touch = [touches anyObject];
    if (!touch) return;

    CGPoint point = [touch locationInView:self];
    CGFloat force = (touch.force > 0.0) ? touch.force : 2.0;
    self.fingerGravityBehavior.strength = 50.0 * force;
    self.fingerGravityBehavior.position = point;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.fingerGravityBehavior) {
        [self.animator removeBehavior:self.fingerGravityBehavior];
        self.fingerGravityBehavior = nil;
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.fingerGravityBehavior) {
        [self.animator removeBehavior:self.fingerGravityBehavior];
        self.fingerGravityBehavior = nil;
    }
}

@end

@interface UIWindow (AppGravitation)
@property (nonatomic, strong) AGVOverlayView *agv_overlayView;
@property (nonatomic, assign) BOOL agv_gravityActive;
@property (nonatomic, assign) NSTimeInterval agv_lastShakeTime;

- (void)agv_handleShake;
- (void)agv_toggleGravity;
@end

static BOOL agv_hasVisibleBackground(UIView *view) {
    return (view.backgroundColor &&
            ![view.backgroundColor isEqual:[UIColor clearColor]] &&
            CGColorGetAlpha(view.backgroundColor.CGColor) > 0.05);
}

static BOOL agv_isAtomicView(UIView *view) {
    if ([view isKindOfClass:[UIControl class]]) {
        if (view.subviews.count == 0 && view.layer.contents == nil && !agv_hasVisibleBackground(view)) {
            return NO;
        }
        return YES;
    }

    if ([view isKindOfClass:[UILabel class]] ||
        [view isKindOfClass:[UIImageView class]] ||
        [view isKindOfClass:[UITextView class]] ||
        [view isKindOfClass:[UIProgressView class]] ||
        [view isKindOfClass:[UIActivityIndicatorView class]] ||
        [view isKindOfClass:[UISearchBar class]]) {
        return YES;
    }

    NSString *cls = NSStringFromClass([view class]);
    if ([cls isEqualToString:@"UITabBarButton"] ||
        [cls isEqualToString:@"_UIButtonBarButton"] ||
        [cls isEqualToString:@"UINavigationButton"]) {
        return YES;
    }

    return NO;
}

static BOOL agv_isVisibleLeafView(UIView *view) {
    if (view.subviews.count > 0) return NO;
    if (agv_hasVisibleBackground(view)) return YES;
    if (view.layer.contents != nil || view.layer.borderWidth > 0.0) return YES;
    return NO;
}

static BOOL agv_isDuplicateRect(CGRect rect, NSMutableArray<NSValue *> *seenRects) {
    for (NSValue *val in seenRects) {
        CGRect r = [val CGRectValue];
        if (fabs(r.origin.x - rect.origin.x) < 4.0 &&
            fabs(r.origin.y - rect.origin.y) < 4.0 &&
            fabs(r.size.width - rect.size.width) < 8.0 &&
            fabs(r.size.height - rect.size.height) < 8.0) {
            return YES;
        }
    }
    return NO;
}

static void agv_collectElements(UIView *view, UIWindow *window, NSMutableArray<UIView *> *results, NSMutableArray<NSValue *> *seenRects, NSUInteger maxCount) {
    if (!view || results.count >= maxCount) return;
    if ([view isKindOfClass:[AGVOverlayView class]]) return;
    if (view.hidden || view.alpha < 0.05) return;
    if (view.bounds.size.width < 4.0 || view.bounds.size.height < 4.0) return;

    NSString *cls = NSStringFromClass([view class]);
    if ([cls containsString:@"ScrollIndicator"]) return;

    CGRect frameInWindow = [view convertRect:view.bounds toView:window];
    if (!CGRectIntersectsRect(frameInWindow, window.bounds)) return;

    CGFloat windowArea = window.bounds.size.width * window.bounds.size.height;
    CGFloat viewArea = frameInWindow.size.width * frameInWindow.size.height;
    BOOL isTooLarge = (windowArea > 0.0 && viewArea > windowArea * 0.42) ||
                      (frameInWindow.size.width > window.bounds.size.width * 0.88 &&
                       frameInWindow.size.height > window.bounds.size.height * 0.35);

    if (view != window && !isTooLarge) {
        if (agv_isAtomicView(view) || view.layer.contents != nil || agv_isVisibleLeafView(view)) {
            if (!agv_isDuplicateRect(frameInWindow, seenRects)) {
                [seenRects addObject:[NSValue valueWithCGRect:frameInWindow]];
                [results addObject:view];
            }
            return;
        }
    }

    NSArray<UIView *> *subviews = [view.subviews copy];
    for (UIView *subview in subviews) {
        agv_collectElements(subview, window, results, seenRects, maxCount);
        if (results.count >= maxCount) break;
    }
}

static UIView *agv_createSnapshot(UIView *view) {
    UIView *snap = [view snapshotViewAfterScreenUpdates:NO];
    if (!snap) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:view.bounds];
        UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
            [view.layer renderInContext:ctx.CGContext];
        }];
        snap = [[UIImageView alloc] initWithImage:img];
    }
    return snap;
}

%hook UIWindow

%property (nonatomic, strong) AGVOverlayView *agv_overlayView;
%property (nonatomic, assign) BOOL agv_gravityActive;
%property (nonatomic, assign) NSTimeInterval agv_lastShakeTime;

- (void)sendEvent:(UIEvent *)event {
    if (_pfTweakEnabled && event.type == UIEventTypeMotion && event.subtype == UIEventSubtypeMotionShake) {
        [self agv_handleShake];
    }
    %orig;
}

- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;

    if (!_pfTweakEnabled) return;

    if (motion == UIEventSubtypeMotionShake || event.subtype == UIEventSubtypeMotionShake) {
        [self agv_handleShake];
    }
}

%new
- (void)agv_handleShake {
    UIWindow *targetWindow = self;
    if (targetWindow.windowLevel != UIWindowLevelNormal && targetWindow.windowScene) {
        for (UIWindow *w in targetWindow.windowScene.windows) {
            if (w.windowLevel == UIWindowLevelNormal && !w.hidden && w.alpha > 0.0) {
                targetWindow = w;
                break;
            }
        }
    }

    NSTimeInterval now = CACurrentMediaTime();
    if (now - targetWindow.agv_lastShakeTime < 0.7) return;
    targetWindow.agv_lastShakeTime = now;

    [targetWindow agv_toggleGravity];
}

%new
- (void)agv_toggleGravity {
    if (!self.agv_gravityActive) {
        NSMutableArray<UIView *> *elements = [NSMutableArray array];
        NSMutableArray<NSValue *> *seenRects = [NSMutableArray array];
        agv_collectElements(self, self, elements, seenRects, 100);
        if (elements.count == 0) return;

        NSMutableArray<AGVItemRecord *> *records = [NSMutableArray arrayWithCapacity:elements.count];
        for (UIView *v in elements) {
            CGRect frameInWindow = [v convertRect:v.bounds toView:self];
            UIView *snap = agv_createSnapshot(v);
            if (!snap) continue;

            snap.frame = frameInWindow;

            AGVItemRecord *rec = [[AGVItemRecord alloc] init];
            rec.originalView = v;
            rec.snapshotView = snap;
            rec.originalCenter = snap.center;
            [records addObject:rec];
        }

        if (records.count == 0) return;

        self.agv_gravityActive = YES;
        AGVOverlayView *overlay = [[AGVOverlayView alloc] initWithFrame:self.bounds];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        overlay.fingerGravityEnabled = _pfFingerGravityEnabled;
        overlay.gravityStrength = _pfGravityStrength;
        [self addSubview:overlay];
        self.agv_overlayView = overlay;

        [overlay startWithRecords:records];
    } else {
        self.agv_gravityActive = NO;
        AGVOverlayView *overlay = self.agv_overlayView;
        self.agv_overlayView = nil;
        [overlay stopAndRestoreWithCompletion:nil];
    }
}

%end

static void agv_reloadPrefs(void) {
    NSDictionary *prefs = nil;
    CFArrayRef keyList = CFPreferencesCopyKeyList(kPrefsIdentifier, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keyList) {
        prefs = (NSDictionary *)CFBridgingRelease(CFPreferencesCopyMultiple(keyList, kPrefsIdentifier, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
        CFRelease(keyList);
    }
    if (!prefs) {
        prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
    }

    if (prefs) {
        _pfTweakEnabled = prefs[@"tweakEnabled"] ? [prefs[@"tweakEnabled"] boolValue] : YES;
        _pfFingerGravityEnabled = prefs[@"fingerGravity"] ? [prefs[@"fingerGravity"] boolValue] : YES;
        _pfGravityStrength = prefs[@"gravityStrength"] ? [prefs[@"gravityStrength"] doubleValue] : 0.85;
        if (_pfGravityStrength < 0.2) _pfGravityStrength = 0.85;
    }
}

static void agv_preferencesChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    CFPreferencesAppSynchronize(kPrefsIdentifier);
    agv_reloadPrefs();
}

%ctor {
    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
    if (!bundleID || [bundleID isEqualToString:@"com.apple.springboard"]) {
        return;
    }

    agv_reloadPrefs();

    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(),
        NULL,
        agv_preferencesChanged,
        kPrefsNotification,
        NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately
    );

    %init;
}
