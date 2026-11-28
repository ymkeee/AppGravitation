#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreMotion/CoreMotion.h>

// Preferences
static BOOL _pfTweakEnabled = YES;
static BOOL _pfFingerGravityEnabled = YES;
static CGFloat _pfGravityStrength = 3.0;

#define kPrefsIdentifier CFSTR("com.appgravitation.prefs")
#define kPrefsNotification CFSTR("com.appgravitation.prefs/ReloadPrefs")
#define kPrefsPath @"/var/mobile/Library/Preferences/com.appgravitation.prefs.plist"

@interface AGVViewState : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, assign) CGPoint originalCenter;
@property (nonatomic, assign) CGAffineTransform originalTransform;
@property (nonatomic, assign) BOOL originalClipsToBounds;
@end

@implementation AGVViewState
@end

@interface UIWindow (AppGravitation) <UICollisionBehaviorDelegate>
@property (nonatomic, strong) CMMotionManager *agv_motionManager;
@property (nonatomic, strong) UIDynamicAnimator *agv_animator;
@property (nonatomic, strong) UIGravityBehavior *agv_gravityBehavior;
@property (nonatomic, strong) UICollisionBehavior *agv_collisionBehavior;
@property (nonatomic, strong) UIFieldBehavior *agv_fingerGravityBehavior;
@property (nonatomic, strong) NSMutableArray<AGVViewState *> *agv_savedViewStates;
@property (nonatomic, strong) NSMutableArray<AGVViewState *> *agv_savedAncestorStates;
@property (nonatomic, strong) NSMutableArray<UIScrollView *> *agv_savedScrollViews;
@property (nonatomic, assign) BOOL agv_gravityActive;
@property (nonatomic, assign) NSTimeInterval agv_lastShakeTime;

- (void)agv_toggleGravity;
- (void)agv_startGravity;
- (void)agv_stopGravity;
@end

static BOOL agv_isAtomicView(UIView *view) {
    if ([view isKindOfClass:[UIControl class]] ||
        [view isKindOfClass:[UILabel class]] ||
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
    if (view.backgroundColor &&
        ![view.backgroundColor isEqual:[UIColor clearColor]] &&
        CGColorGetAlpha(view.backgroundColor.CGColor) > 0.05) {
        return YES;
    }
    if (view.layer.contents != nil || view.layer.borderWidth > 0.0) {
        return YES;
    }
    return NO;
}

static void agv_collectElements(UIView *view, UIWindow *window, NSMutableArray<UIView *> *results, NSUInteger maxCount) {
    if (!view || results.count >= maxCount) return;
    if (view.hidden || view.alpha < 0.05) return;
    if (view.bounds.size.width < 2.0 || view.bounds.size.height < 2.0) return;

    CGRect frameInWindow = [view convertRect:view.bounds toView:window];
    if (!CGRectIntersectsRect(frameInWindow, window.bounds)) return;

    CGFloat windowArea = window.bounds.size.width * window.bounds.size.height;
    CGFloat viewArea = frameInWindow.size.width * frameInWindow.size.height;
    BOOL isTooLarge = (windowArea > 0 && viewArea > windowArea * 0.75);

    if (view != window && !isTooLarge) {
        if (agv_isAtomicView(view)) {
            [results addObject:view];
            return;
        }
        if (agv_isVisibleLeafView(view) && view.bounds.size.width >= 4.0 && view.bounds.size.height >= 4.0) {
            [results addObject:view];
            return;
        }
    }

    NSArray<UIView *> *subviews = [view.subviews copy];
    for (UIView *subview in subviews) {
        agv_collectElements(subview, window, results, maxCount);
        if (results.count >= maxCount) break;
    }
}

%hook UIWindow

%property (nonatomic, strong) CMMotionManager *agv_motionManager;
%property (nonatomic, strong) UIDynamicAnimator *agv_animator;
%property (nonatomic, strong) UIGravityBehavior *agv_gravityBehavior;
%property (nonatomic, strong) UICollisionBehavior *agv_collisionBehavior;
%property (nonatomic, strong) UIFieldBehavior *agv_fingerGravityBehavior;
%property (nonatomic, strong) NSMutableArray *agv_savedViewStates;
%property (nonatomic, strong) NSMutableArray *agv_savedAncestorStates;
%property (nonatomic, strong) NSMutableArray *agv_savedScrollViews;
%property (nonatomic, assign) BOOL agv_gravityActive;
%property (nonatomic, assign) NSTimeInterval agv_lastShakeTime;

- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;

    if (!_pfTweakEnabled) return;

    if (motion == UIEventSubtypeMotionShake || event.subtype == UIEventSubtypeMotionShake) {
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
        if (now - targetWindow.agv_lastShakeTime < 0.6) return;
        targetWindow.agv_lastShakeTime = now;

        [targetWindow agv_toggleGravity];
    }
}

- (void)sendEvent:(UIEvent *)event {
    if (self.agv_gravityActive && _pfFingerGravityEnabled && event.type == UIEventTypeTouches) {
        UITouch *touch = [[event allTouches] anyObject];
        if (touch) {
            CGPoint point = [touch locationInView:self];
            if (touch.phase == UITouchPhaseBegan) {
                if (!self.agv_fingerGravityBehavior) {
                    self.agv_fingerGravityBehavior = [UIFieldBehavior radialGravityFieldWithPosition:point];
                    for (id<UIDynamicItem> item in self.agv_gravityBehavior.items) {
                        [self.agv_fingerGravityBehavior addItem:item];
                    }
                    self.agv_fingerGravityBehavior.strength = 50.0;
                    self.agv_fingerGravityBehavior.minimumRadius = 100.0;
                    self.agv_fingerGravityBehavior.region = [UIRegion infiniteRegion];
                    [self.agv_animator addBehavior:self.agv_fingerGravityBehavior];
                } else {
                    self.agv_fingerGravityBehavior.position = point;
                }
            } else if (touch.phase == UITouchPhaseMoved) {
                if (self.agv_fingerGravityBehavior) {
                    CGFloat force = (touch.force > 0.0) ? touch.force : 2.0;
                    self.agv_fingerGravityBehavior.strength = 50.0 * force;
                    self.agv_fingerGravityBehavior.position = point;
                }
            } else if (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled) {
                if (self.agv_fingerGravityBehavior) {
                    [self.agv_animator removeBehavior:self.agv_fingerGravityBehavior];
                    self.agv_fingerGravityBehavior = nil;
                }
            }
        }
        return;
    }

    %orig;
}

%new
- (void)agv_toggleGravity {
    if (!self.agv_gravityActive) {
        [self agv_startGravity];
    } else {
        [self agv_stopGravity];
    }
}

%new
- (void)agv_startGravity {
    if (self.agv_gravityActive) return;

    NSMutableArray<UIView *> *elements = [NSMutableArray array];
    agv_collectElements(self, self, elements, 120);
    if (elements.count == 0) return;

    self.agv_gravityActive = YES;
    self.agv_savedViewStates = [NSMutableArray arrayWithCapacity:elements.count];
    self.agv_savedAncestorStates = [NSMutableArray array];
    self.agv_savedScrollViews = [NSMutableArray array];

    NSMutableSet<NSValue *> *seenAncestors = [NSMutableSet set];

    for (UIView *item in elements) {
        AGVViewState *state = [[AGVViewState alloc] init];
        state.view = item;
        state.originalCenter = item.center;
        state.originalTransform = item.transform;
        state.originalClipsToBounds = item.clipsToBounds;
        [self.agv_savedViewStates addObject:state];

        UIView *ancestor = item.superview;
        while (ancestor && ancestor != self) {
            NSValue *ptr = [NSValue valueWithPointer:(__bridge const void *)ancestor];
            if (![seenAncestors containsObject:ptr]) {
                [seenAncestors addObject:ptr];

                if (ancestor.clipsToBounds) {
                    AGVViewState *ancState = [[AGVViewState alloc] init];
                    ancState.view = ancestor;
                    ancState.originalClipsToBounds = YES;
                    [self.agv_savedAncestorStates addObject:ancState];
                    ancestor.clipsToBounds = NO;
                }

                if ([ancestor isKindOfClass:[UIScrollView class]]) {
                    UIScrollView *sv = (UIScrollView *)ancestor;
                    if (sv.scrollEnabled) {
                        [self.agv_savedScrollViews addObject:sv];
                        sv.scrollEnabled = NO;
                    }
                }
            }
            ancestor = ancestor.superview;
        }
    }

    self.agv_animator = [[UIDynamicAnimator alloc] initWithReferenceView:self];

    self.agv_gravityBehavior = [[UIGravityBehavior alloc] initWithItems:elements];
    self.agv_gravityBehavior.gravityDirection = CGVectorMake(0.0, 1.0);

    self.agv_collisionBehavior = [[UICollisionBehavior alloc] initWithItems:elements];
    self.agv_collisionBehavior.translatesReferenceBoundsIntoBoundary = YES;
    self.agv_collisionBehavior.collisionMode = UICollisionBehaviorModeEverything;
    self.agv_collisionBehavior.collisionDelegate = self;

    [self.agv_animator addBehavior:self.agv_collisionBehavior];
    [self.agv_animator addBehavior:self.agv_gravityBehavior];

    __weak UIWindow *weakSelf = self;
    self.agv_motionManager = [[CMMotionManager alloc] init];
    if (self.agv_motionManager.deviceMotionAvailable) {
        self.agv_motionManager.deviceMotionUpdateInterval = 1.0 / 60.0;
        [self.agv_motionManager startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue]
                                                    withHandler:^(CMDeviceMotion * _Nullable motion, NSError * _Nullable error) {
            if (error || !motion) return;
            CGFloat strength = _pfGravityStrength;
            weakSelf.agv_gravityBehavior.gravityDirection = CGVectorMake(motion.gravity.x * strength, -motion.gravity.y * strength);
        }];
    }
}

%new
- (void)agv_stopGravity {
    if (!self.agv_gravityActive) return;
    self.agv_gravityActive = NO;

    [self.agv_motionManager stopDeviceMotionUpdates];
    self.agv_motionManager = nil;

    [self.agv_animator removeAllBehaviors];
    self.agv_animator = nil;
    self.agv_gravityBehavior = nil;
    self.agv_collisionBehavior = nil;
    self.agv_fingerGravityBehavior = nil;

    NSArray<AGVViewState *> *viewStates = [self.agv_savedViewStates copy];
    NSArray<AGVViewState *> *ancestorStates = [self.agv_savedAncestorStates copy];
    NSArray<UIScrollView *> *scrollViews = [self.agv_savedScrollViews copy];

    [self.agv_savedViewStates removeAllObjects];
    [self.agv_savedAncestorStates removeAllObjects];
    [self.agv_savedScrollViews removeAllObjects];

    [UIView animateWithDuration:0.85
                          delay:0.0
         usingSpringWithDamping:0.75
          initialSpringVelocity:4.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        for (AGVViewState *state in viewStates) {
            UIView *v = state.view;
            if (v && v.superview) {
                v.transform = state.originalTransform;
                v.center = state.originalCenter;
            }
        }
    } completion:^(BOOL finished) {
        for (AGVViewState *state in ancestorStates) {
            UIView *anc = state.view;
            if (anc) {
                anc.clipsToBounds = state.originalClipsToBounds;
            }
        }
        for (UIScrollView *sv in scrollViews) {
            sv.scrollEnabled = YES;
        }
    }];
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
        _pfGravityStrength = prefs[@"gravityStrength"] ? [prefs[@"gravityStrength"] doubleValue] : 3.0;
        if (_pfGravityStrength < 0.5) _pfGravityStrength = 3.0;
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
