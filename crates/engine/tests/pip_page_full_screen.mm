#import "ArdiaPictureInPictureInternal.h"

#import <objc/runtime.h>

#include <cstdio>

static NSMutableArray<NSDictionary *> *gEmitted;
static BOOL gAppActive;
static __weak NSWindow *gKeyWindow;
static NSHashTable<NSWindow *> *gVisibleWindows;
static NSHashTable<NSWindow *> *gUncoveredWindows;
static NSHashTable<NSWindow *> *gFullScreenWindows;

void ACPiPEmit(NSDictionary *event) { [gEmitted addObject:event]; }

uint64_t ACPiPTabIdent(ArdiaCoreTab *tab) { return tab ? 7 : 0; }

extern "C" bool ardia_bridge_background_guard_installed(void) { return false; }

@interface ACFakeTab : NSObject
@property(nonatomic, strong) NSView *view;
@property(nonatomic, strong) NSMutableArray<NSString *> *calls;
@end

@implementation ACFakeTab
- (instancetype)init {
  if ((self = [super init])) _calls = [NSMutableArray array];
  return self;
}
- (NSString *)url {
  return @"https://tv.example/";
}
- (BOOL)audible {
  return YES;
}
- (void)noteShownByHost:(BOOL)shown {
  [_calls addObject:shown ? @"shown" : @"hidden"];
}
- (void)callPage:(NSString *)kind json:(NSString *)json {
}
- (void)exitPictureInPicture {
  [_calls addObject:@"exit"];
}
@end

static int gFailures;

static void Expect(bool held, const char *what) {
  printf("%s %s\n", held ? "ok" : "FAILED", what);
  if (!held) gFailures++;
}

static void Swap(Class cls, SEL sel, id block) {
  Method method = class_getInstanceMethod(cls, sel);
  method_setImplementation(method, imp_implementationWithBlock(block));
}

static void FakeAppKitState() {
  Swap(NSApplication.class, @selector(isActive), ^BOOL(NSApplication *) {
    return gAppActive;
  });
  Swap(NSApplication.class, @selector(keyWindow), ^NSWindow *(NSApplication *) {
    return gAppActive ? gKeyWindow : nil;
  });
  Swap(NSWindow.class, @selector(isVisible), ^BOOL(NSWindow *window) {
    return [gVisibleWindows containsObject:window];
  });
  Swap(NSWindow.class, @selector(occlusionState), ^NSWindowOcclusionState(NSWindow *window) {
    return [gUncoveredWindows containsObject:window] ? NSWindowOcclusionStateVisible : 0;
  });
  Swap(NSWindow.class, @selector(styleMask), ^NSWindowStyleMask(NSWindow *window) {
    return [gFullScreenWindows containsObject:window] ? NSWindowStyleMaskFullScreen : NSWindowStyleMaskBorderless;
  });
  Swap(object_getClass(NSEvent.class), @selector(pressedMouseButtons), ^NSUInteger(id) {
    return 0;
  });
}

static void Forget(NSWindow *window) {
  [gFullScreenWindows removeObject:window];
  [gVisibleWindows removeObject:window];
  [gUncoveredWindows removeObject:window];
  gKeyWindow = nil;
}

static ArdiaCoreTab *FullScreenPageOnScreen() {
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1728, 1080)
                                                 styleMask:NSWindowStyleMaskBorderless
                                                   backing:NSBackingStoreBuffered
                                                     defer:YES];
  window.releasedWhenClosed = NO;
  [gVisibleWindows addObject:window];
  [gUncoveredWindows addObject:window];
  ACFakeTab *tab = [ACFakeTab new];
  tab.view = [[NSView alloc] initWithFrame:window.contentView.bounds];
  [window.contentView addSubview:tab.view];
  gAppActive = YES;
  gKeyWindow = window;
  ardia_pip::NoteHostShown((ArdiaCoreTab *)tab, YES);
  ardia_pip::NotePageFullScreen((ArdiaCoreTab *)tab, YES);
  [gFullScreenWindows addObject:window];
  return (ArdiaCoreTab *)tab;
}

static NSArray<NSString *> *Told(ArdiaCoreTab *tab) {
  NSMutableArray<NSString *> *calls = [(ACFakeTab *)tab calls];
  NSArray<NSString *> *taken = [calls copy];
  [calls removeAllObjects];
  return taken;
}

static NSUInteger KeepsCounted() {
  NSUInteger count = 0;
  for (NSDictionary *event in gEmitted)
    if ([event[@"name"] isEqual:@"autoPictureInPictureKept"] && [event[@"payload"][@"reason"] isEqual:@"pageFullScreen"]) count++;
  return count;
}

static void UserIn(BOOL active) {
  gAppActive = active;
  [NSNotificationCenter.defaultCenter
      postNotificationName:active ? NSApplicationDidBecomeActiveNotification : NSApplicationDidResignActiveNotification
                            object:NSApp];
}

static void OutOfSight(ArdiaCoreTab *tab) {
  [gUncoveredWindows removeObject:tab.view.window];
  UserIn(NO);
}

static void BackInSight(ArdiaCoreTab *tab) {
  [gUncoveredWindows addObject:tab.view.window];
  UserIn(YES);
}

static void Camera(BOOL on) {
  ardia_pip::NoteMediaAccess(nil, @{@"camera" : @(on)});
}

static void LeavingKeepsAFullScreenPage() {
  [gEmitted removeAllObjects];
  ArdiaCoreTab *tab = FullScreenPageOnScreen();
  NSWindow *window = tab.view.window;
  Expect([Told(tab) isEqual:@[ @"shown" ]], "a playing tab on screen is shown to Chrome");

  OutOfSight(tab);
  Expect(Told(tab).count == 0, "leaving the Space of a page in full screen, or covering its window, tells Chrome nothing");
  Expect(KeepsCounted() == 1, "keeping a full-screen page is counted once");

  [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidChangeOcclusionStateNotification object:NSApp];
  [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidResignKeyNotification object:nil];
  Expect(Told(tab).count == 0 && KeepsCounted() == 1, "another look while away still tells Chrome nothing, and counts nothing more");

  BackInSight(tab);
  Expect(Told(tab).count == 0, "coming back tells Chrome nothing, so the page is still in full screen");

  OutOfSight(tab);
  ardia_pip::NotePageFullScreen(tab, NO);
  Expect([Told(tab) isEqual:@[ @"hidden" ]], "a page that left full screen meanwhile hides its playing tab again");

  BackInSight(tab);
  Expect([Told(tab) isEqual:@[ @"shown" ]], "coming back to a page that is no longer full screen shows the tab again");

  ardia_pip::NotePageFullScreen(tab, YES);
  OutOfSight(tab);
  ardia_pip::NoteHostShown(tab, NO);
  Expect([Told(tab) isEqual:@[ @"hidden" ]], "switching to another tab still hides a page in full screen");

  ardia_pip::NoteHostShown(tab, NO);
  Forget(window);
}

static void MissionControlKeepsAFullScreenPage() {
  [gEmitted removeAllObjects];
  ArdiaCoreTab *tab = FullScreenPageOnScreen();
  NSWindow *window = tab.view.window;
  Told(tab);
  [gUncoveredWindows removeObject:window];
  [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidChangeOcclusionStateNotification object:window];
  Expect(Told(tab).count == 0 && KeepsCounted() == 1, "Mission Control, which reports the window out of sight while Ardia stays active, tells Chrome nothing");
  [gUncoveredWindows addObject:window];
  [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidChangeOcclusionStateNotification object:window];
  Expect(Told(tab).count == 0, "leaving Mission Control tells Chrome nothing");
  ardia_pip::NoteHostShown(tab, NO);
  Forget(window);
}

static void ACallInFullScreenStillFollowsTheUser() {
  [gEmitted removeAllObjects];
  ArdiaCoreTab *tab = FullScreenPageOnScreen();
  NSWindow *window = tab.view.window;
  Told(tab);
  ardia_pip::NoteMediaAccess(tab, @{@"camera" : @NO, @"microphone" : @YES, @"screen" : @NO});
  Expect(Told(tab).count == 0, "a call starting in a page in full screen tells Chrome nothing while the user is there");

  OutOfSight(tab);
  Expect([Told(tab) isEqual:@[ @"hidden" ]], "leaving a call in full screen still hides the tab, so its Picture in Picture follows the user");
  Expect(KeepsCounted() == 0, "nothing is kept for a call");

  ardia_pip::NoteMediaAccess(tab, @{@"camera" : @NO, @"microphone" : @NO, @"screen" : @NO});
  Expect([Told(tab) isEqual:@[ @"shown" ]], "a call that ends while the user is away leaves its page in full screen, so the tab is shown to Chrome again");
  Expect(KeepsCounted() == 1, "and that page is kept from then on");

  BackInSight(tab);
  ardia_pip::NoteMediaAccess(tab, @{@"camera" : @YES, @"microphone" : @NO, @"screen" : @YES});
  OutOfSight(tab);
  Expect([Told(tab) isEqual:@[ @"hidden" ]], "a call that starts while the user is there follows them out again");
  ardia_pip::NoteHostShown(tab, NO);
  Forget(window);
}

static void HidingTheAppStillHidesAFullScreenPage() {
  [gEmitted removeAllObjects];
  ArdiaCoreTab *tab = FullScreenPageOnScreen();
  NSWindow *window = tab.view.window;
  Told(tab);
  [gUncoveredWindows removeObject:window];
  [gVisibleWindows removeObject:window];
  [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidHideNotification object:NSApp];
  UserIn(NO);
  Expect([Told(tab) isEqual:@[ @"hidden" ]], "hiding Ardia hides a page in full screen");
  Expect(KeepsCounted() == 0, "a hidden window keeps nothing");
  ardia_pip::NoteHostShown(tab, NO);
  Forget(window);
}

static void OnlyAFullScreenPageInAFullScreenWindowIsKept() {
  [gEmitted removeAllObjects];
  ArdiaCoreTab *tab = FullScreenPageOnScreen();
  NSWindow *window = tab.view.window;
  Told(tab);
  [gFullScreenWindows removeAllObjects];
  OutOfSight(tab);
  Expect([Told(tab) isEqual:@[ @"hidden" ]], "a page in full screen whose window is not hides its tab when the window leaves sight");

  BackInSight(tab);
  ardia_pip::NotePageFullScreen(tab, NO);
  Told(tab);
  OutOfSight(tab);
  Expect([Told(tab) isEqual:@[ @"hidden" ]], "a tab that is not in page full screen is hidden when its window leaves sight");
  Expect(KeepsCounted() == 0, "nothing is kept for a tab whose page is not in full screen");
  ardia_pip::NoteHostShown(tab, NO);
  Forget(window);
}

int main() {
  @autoreleasepool {
    gEmitted = [NSMutableArray array];
    gVisibleWindows = [NSHashTable weakObjectsHashTable];
    gUncoveredWindows = [NSHashTable weakObjectsHashTable];
    gFullScreenWindows = [NSHashTable weakObjectsHashTable];
    [NSApplication sharedApplication];
    FakeAppKitState();

    ardia_pip::NotePageFullScreen(nil, YES);
    Camera(YES);
    LeavingKeepsAFullScreenPage();
    MissionControlKeepsAFullScreenPage();
    ACallInFullScreenStillFollowsTheUser();
    HidingTheAppStillHidesAFullScreenPage();
    OnlyAFullScreenPageInAFullScreenWindowIsKept();
    printf("%d failed\n", gFailures);
    return gFailures ? 1 : 0;
  }
}
