// SPDX-License-Identifier: AGPL-3.0-only
#import <AppKit/AppKit.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#include <set>
#include <string>

// Offsets for the EVKey 3.3.8 Universal executable verified by build.py.
#if defined(__aarch64__)
static constexpr uintptr_t languageOffset = 0x5e648;
static constexpr uintptr_t browserSetOffset = 0x5e578;
static constexpr uintptr_t statusItemOffset = 0x5dea8;
static constexpr uintptr_t toggleOffset = 0x15064;
#elif defined(__x86_64__)
static constexpr uintptr_t languageOffset = 0x5e8c8;
static constexpr uintptr_t browserSetOffset = 0x5e7f8;
static constexpr uintptr_t statusItemOffset = 0x5e118;
static constexpr uintptr_t toggleOffset = 0x152c8;
#endif

@interface SKeyDashboard : NSObject
+ (instancetype)shared;
- (void)synchronizeMode:(NSInteger)mode button:(NSStatusBarButton *)button announce:(BOOL)announce;
- (void)openSettings;
@end

static const uint8_t *engineImage;
static Method updateIconMethod;
static Method updateSelectMethod;
static void (*originalUpdateIcon)(id, SEL);
static NSInteger lastMode = -1;
static __weak NSMenu *configuredMenu;
static NSMenuItem *englishItem;
static NSMenuItem *vietnameseItem;

static NSInteger engineMode() {
    return *reinterpret_cast<const int32_t *>(engineImage + languageOffset);
}

static NSStatusItem *engineStatusItem() {
    auto slot = reinterpret_cast<NSStatusItem *__unsafe_unretained const *>(engineImage + statusItemOffset);
    return *slot;
}

static void updateDashboard() {
    NSInteger mode = engineMode();
    if (mode != 0 && mode != 1) return;
    BOOL announce = lastMode >= 0 && lastMode != mode;
    lastMode = mode;
    englishItem.state = mode == 0 ? NSControlStateValueOn : NSControlStateValueOff;
    vietnameseItem.state = mode == 1 ? NSControlStateValueOn : NSControlStateValueOff;
    [SKeyDashboard.shared synchronizeMode:mode button:engineStatusItem().button announce:announce];
}

static void updateIcon(id receiver, SEL selector) {
    originalUpdateIcon(receiver, selector);
    dispatch_async(dispatch_get_main_queue(), ^{ updateDashboard(); });
}

static void selectEngineMode(NSInteger target) {
    NSInteger current = engineMode();
    if ((current != 0 && current != 1) || target == current) return;
    reinterpret_cast<void (*)()>(reinterpret_cast<uintptr_t>(engineImage) + toggleOffset)();
    Class menu = objc_getClass("MainMenu");
    updateIcon(menu, method_getName(updateIconMethod));
    if (updateSelectMethod != nullptr) {
        auto updateSelection = reinterpret_cast<void (*)(id, SEL)>(method_getImplementation(updateSelectMethod));
        updateSelection(menu, method_getName(updateSelectMethod));
    }
}

@interface SKeyMenuActions : NSObject
- (void)settings:(NSMenuItem *)sender;
- (void)selectLanguage:(NSMenuItem *)sender;
@end

@implementation SKeyMenuActions
- (void)settings:(NSMenuItem *)sender { [SKeyDashboard.shared openSettings]; }
- (void)selectLanguage:(NSMenuItem *)sender { selectEngineMode(sender.tag); }
@end

static SKeyMenuActions *actions;

static NSMenuItem *menuItem(NSString *title, SEL selector, NSInteger tag) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:selector keyEquivalent:@""];
    item.target = actions;
    item.tag = tag;
    return item;
}

static void configureMenu() {
    NSStatusItem *item = engineStatusItem();
    NSMenu *menu = item.menu;
    if (menu == nil || configuredMenu == menu) return;
    if (actions == nil) actions = [SKeyMenuActions new];
    englishItem = menuItem(@"Tiếng Anh", @selector(selectLanguage:), 0);
    vietnameseItem = menuItem(@"Tiếng Việt", @selector(selectLanguage:), 1);
    [menu insertItem:menuItem(@"Giao diện SKey…", @selector(settings:), 0) atIndex:0];
    [menu insertItem:vietnameseItem atIndex:1];
    [menu insertItem:englishItem atIndex:2];
    [menu insertItem:NSMenuItem.separatorItem atIndex:3];
    configuredMenu = menu;
}

static void prepareEngine() {
    engineImage = reinterpret_cast<const uint8_t *>(_dyld_get_image_header(0));
    Class menu = objc_getClass("MainMenu");
    updateIconMethod = class_getClassMethod(menu, sel_registerName("UpdateIcon"));
    updateSelectMethod = class_getClassMethod(menu, sel_registerName("UpdateSelect"));
    if (updateIconMethod == nullptr) return;
    originalUpdateIcon = reinterpret_cast<void (*)(id, SEL)>(
        method_setImplementation(updateIconMethod, reinterpret_cast<IMP>(updateIcon)));

    auto &browserIDs = *reinterpret_cast<std::set<std::string> *>(
        const_cast<uint8_t *>(engineImage) + browserSetOffset);
    if (browserIDs.size() == 14 && browserIDs.count("org.mozilla.firefox") == 1) {
        browserIDs.insert("app.zen-browser.zen");
    }
}

__attribute__((constructor))
static void startBridge() {
    @autoreleasepool {
#if SKEY_VERIFY_ENGINE
        NSString *bundle = @"local.evkey.runloopfix.ve.verify";
#else
        NSString *bundle = @"local.evkey.runloopfix.ve";
#endif
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:bundle]) return;
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"SKey": @10}];
        [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillFinishLaunchingNotification
                                                        object:nil queue:nil
                                                   usingBlock:^(NSNotification *note) { prepareEngine(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidFinishLaunchingNotification
                                                        object:nil queue:nil
                                                   usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (updateIconMethod == nullptr) return;
                configureMenu();
                updateDashboard();
#if SKEY_VERIFY_ENGINE
                NSInteger initial = engineMode();
                selectEngineMode(1 - initial);
                BOOL switched = engineMode() == 1 - initial;
                selectEngineMode(initial);
                BOOL restored = engineMode() == initial;
                NSLog(@"SKey engine test: initial=%ld switched=%d restored=%d menu=%d",
                      (long)initial, switched, restored, configuredMenu != nil);
                exit(switched && restored && configuredMenu != nil ? 0 : 1);
#endif
            });
        }];
    }
}
