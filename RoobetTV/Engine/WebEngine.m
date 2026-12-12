#import "WebEngine.h"
#import <dlfcn.h>
#import <objc/message.h>

// The tvOS SDK has no WebKit headers. These protocols only declare the signatures used below, so the
// compiler generates correct calls to classes that are looked up at runtime.

@protocol RTCookieStore <NSObject>
- (void)getAllCookies:(void (^)(NSArray<NSHTTPCookie *> *))completion;
- (void)setCookie:(NSHTTPCookie *)cookie completionHandler:(void (^)(void))completion;
@end

@protocol RTDataStore <NSObject>
- (id)_initWithConfiguration:(id)configuration;
- (id<RTCookieStore>)httpCookieStore;
@end

@protocol RTUserContentController <NSObject>
- (void)addUserScript:(id)script;
@end

@protocol RTUserScript <NSObject>
- (id)initWithSource:(NSString *)source injectionTime:(NSInteger)time forMainFrameOnly:(BOOL)mainFrameOnly;
@end

@protocol RTConfiguration <NSObject>
- (id<RTUserContentController>)userContentController;
- (id<RTDataStore>)websiteDataStore;
- (void)setWebsiteDataStore:(id)store;
- (void)setAllowsInlineMediaPlayback:(BOOL)allowed;
- (void)setMediaTypesRequiringUserActionForPlayback:(NSUInteger)types;
@end

@protocol RTFrameInfo <NSObject>
- (BOOL)isMainFrame;
@end

@protocol RTNavigationAction <NSObject>
- (NSURLRequest *)request;
- (id<RTFrameInfo>)targetFrame;
@end

@protocol RTNavigationResponse <NSObject>
- (NSURLResponse *)response;
- (BOOL)isForMainFrame;
- (BOOL)canShowMIMEType;
@end

@protocol RTFocusedElement <NSObject>
- (NSInteger)type;
- (NSString *)value;
- (NSString *)placeholder;
- (NSString *)label;
- (BOOL)isUserInitiated;
@end

@protocol RTWebView <NSObject>
- (id)initWithFrame:(CGRect)frame configuration:(id)configuration;
- (id<RTConfiguration>)configuration;
- (void)setNavigationDelegate:(id)delegate;
- (void)setUIDelegate:(id)delegate;
- (void)_setInputDelegate:(id)delegate;
- (void (^)(void))_retainActiveFocusedState;
- (void)_setOverrideDeviceScaleFactor:(CGFloat)scale;
- (UIScrollView *)scrollView;
- (NSURL *)URL;
- (BOOL)canGoBack;
- (id)loadRequest:(NSURLRequest *)request;
- (id)loadHTMLString:(NSString *)html baseURL:(NSURL *)url;
- (id)reload;
- (id)goBack;
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id, NSError *))completion;
@end

// Values from WebKit's WKNavigationDelegate.h, WKNavigationDelegatePrivate.h and _WKInputDelegate.h.
static const NSInteger RTPolicyCancel = 0;
static const NSInteger RTPolicyAllow = 1;
static const NSInteger RTPolicyAllowWithoutAppLink = 3; // never hands the link to another app
static const NSInteger RTInputSessionAuto = 0;
static const NSInteger RTInputSessionDisallow = 2;

// WKInputType values from _WKFocusedElementInfo.h.
enum { RTInputContentEditable = 1, RTInputPassword = 3, RTInputEmail = 6, RTInputURL = 7,
       RTInputPhone = 8, RTInputNumber = 9, RTInputNumberPad = 10 };

// Calibrated for a TV across the room: the page is laid out 1280 wide and enlarged to 1920.
// WebKit's own pageZoom is not used because it leaves the layout 1920 wide and cuts off the right side.
static const CGFloat RTViewScale = 1.5;

static Class RTClass(NSString *name) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // The simulator prefixes system paths with its runtime root.
        NSString *root = NSProcessInfo.processInfo.environment[@"SIMULATOR_ROOT"] ?: @"";
        for (NSString *folder in @[@"Frameworks", @"PrivateFrameworks"]) {
            NSString *path = [NSString stringWithFormat:@"%@/System/Library/%@/WebKit.framework/WebKit", root, folder];
            if (dlopen(path.UTF8String, RTLD_NOW | RTLD_GLOBAL)) return;
        }
        NSLog(@"[Engine] WebKit did not load: %s", dlerror());
    });
    return NSClassFromString(name);
}

/// Site storage in Caches: on a real Apple TV the default location is not writable.
static id RTMakeDataStore(void) {
    id configuration = [[RTClass(@"_WKWebsiteDataStoreConfiguration") alloc] init];
    Class storeClass = RTClass(@"WKWebsiteDataStore");
    if (!configuration || ![storeClass instancesRespondToSelector:@selector(_initWithConfiguration:)]) return nil;

    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *base = [caches URLByAppendingPathComponent:@"WebData" isDirectory:YES];
    NSDictionary<NSString *, NSString *> *folders = @{
        @"LocalStorage": @"_setWebStorageDirectory:",
        @"IndexedDB": @"_setIndexedDBDatabaseDirectory:",
        @"CacheStorage": @"_setCacheStorageDirectory:",
        @"ServiceWorkers": @"_setServiceWorkerRegistrationDirectory:",
        @"Statistics": @"_setResourceLoadStatisticsDirectory:",
        @"NetworkCache": @"setNetworkCacheDirectory:",
        @"General": @"setGeneralStorageDirectory:",
        @"HSTS": @"setHSTSStorageDirectory:",
    };
    for (NSString *name in folders) {
        SEL setter = NSSelectorFromString(folders[name]);
        if (![configuration respondsToSelector:setter]) {
            NSLog(@"[Engine] Storage folder %@ is not supported", name);
            continue;
        }
        NSURL *folder = [base URLByAppendingPathComponent:name isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
        ((void (*)(id, SEL, NSURL *))objc_msgSend)(configuration, setter, folder);
    }
    return [(id<RTDataStore>)[storeClass alloc] _initWithConfiguration:configuration];
}

@implementation WebEngine {
    UIView *_container;
    UIView<RTWebView> *_webView;
    void (^_releaseFocus)(void);
}

- (instancetype)initWithFrame:(CGRect)frame {
    Class webViewClass = RTClass(@"WKWebView");
    Class configurationClass = RTClass(@"WKWebViewConfiguration");
    if (!webViewClass || !configurationClass) return nil;
    if (!(self = [super init])) return nil;

    // A missing private method raises an exception; report "no engine" instead of crashing at launch.
    @try {
        id<RTConfiguration> configuration = [[configurationClass alloc] init];
        [configuration setAllowsInlineMediaPlayback:YES];
        [configuration setMediaTypesRequiringUserActionForPlayback:0];
        id store = RTMakeDataStore();
        if (store) [configuration setWebsiteDataStore:store];

        // Holding Select must act as a held touch, not open WebKit's link menu or select text.
        NSString *style = @"(()=>{const s=document.createElement('style');"
            "s.textContent='*{-webkit-touch-callout:none}:not(input):not(textarea){-webkit-user-select:none}';"
            "document.documentElement?.appendChild(s)})()";
        id script = [(id<RTUserScript>)[RTClass(@"WKUserScript") alloc] initWithSource:style injectionTime:1 forMainFrameOnly:NO];
        [[configuration userContentController] addUserScript:script];

        // Slots use Web Audio, which WebKit plays as "ambient" sound: silent on Apple TV. Ask for the category video
        // uses. Main frame only, because WebKit ignores the request in third-party frames; it covers their sound too.
        NSString *sound = @"try{navigator.audioSession.type='playback'}catch(e){}";
        id soundScript = [(id<RTUserScript>)[RTClass(@"WKUserScript") alloc] initWithSource:sound injectionTime:0 forMainFrameOnly:YES];
        [[configuration userContentController] addUserScript:soundScript];

        // While a large frame (a game) is on screen, pause the site's endlessly looping decorations around it.
        // Animations that end by themselves keep running, because menus and dialogs use them to appear.
        // With window.__gameOnly set, everything but the game and open dialogs is hidden too, so it need not be drawn.
        // It is an adopted sheet because the site's content security policy may refuse a <style> element.
        NSString *calm = @"(()=>{const paused=new Set(),sheet=new CSSStyleSheet();"
            "sheet.replaceSync('body{visibility:hidden!important}[data-rt-game],[role=dialog]{visibility:visible!important}');"
            "setInterval(()=>{"
            "const game=[...document.querySelectorAll('iframe')].find(f=>{const r=f.getBoundingClientRect();"
            "return r.width*r.height>innerWidth*innerHeight/4});"
            "const hide=!!(game&&window.__gameOnly),sheets=document.adoptedStyleSheets;"
            "if(hide)game.setAttribute('data-rt-game','');"
            "if(hide!==sheets.includes(sheet))document.adoptedStyleSheets=hide?[...sheets,sheet]:sheets.filter(s=>s!==sheet);"
            "if(game){for(const a of document.getAnimations())"
            "if(a.playState==='running'&&a.effect?.getComputedTiming().iterations===Infinity){a.pause();paused.add(a)}}"
            "else{for(const a of paused)if(a.playState==='paused')a.play();paused.clear()}},2000)})()";
        id calmScript = [(id<RTUserScript>)[RTClass(@"WKUserScript") alloc] initWithSource:calm injectionTime:1 forMainFrameOnly:YES];
        [[configuration userContentController] addUserScript:calmScript];

        CGRect layout = CGRectMake(0, 0, frame.size.width / RTViewScale, frame.size.height / RTViewScale);
        _webView = (UIView<RTWebView> *)[(id<RTWebView>)[webViewClass alloc] initWithFrame:layout configuration:configuration];
        _container = [[UIView alloc] initWithFrame:frame];
        _webView.center = CGPointMake(CGRectGetMidX(_container.bounds), CGRectGetMidY(_container.bounds));
        _webView.transform = CGAffineTransformMakeScale(RTViewScale, RTViewScale);
        [_container addSubview:_webView];
        [_webView setNavigationDelegate:self];
        [_webView setUIDelegate:self];
        [_webView _setInputDelegate:self];
        _webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    } @catch (NSException *exception) {
        NSLog(@"[Engine] WebKit setup failed: %@", exception);
        return nil;
    }
    return _webView ? self : nil;
}

- (UIView *)view { return _container; }
- (UIScrollView *)scrollView { return _webView.scrollView; }
- (BOOL)canGoBack { return _webView.canGoBack; }
- (NSURL *)URL { return _webView.URL; }

- (void)loadURL:(NSURL *)url { [_webView loadRequest:[NSURLRequest requestWithURL:url]]; }
- (void)loadHTML:(NSString *)html baseURL:(NSURL *)baseURL { [_webView loadHTMLString:html baseURL:baseURL]; }
- (void)reload { [_webView reload]; }
- (void)goBack { [_webView goBack]; }

- (void)setRenderScale:(CGFloat)scale {
    if ([_webView respondsToSelector:@selector(_setOverrideDeviceScaleFactor:)]) [_webView _setOverrideDeviceScaleFactor:scale];
}

- (void)evaluate:(NSString *)script completion:(void (^)(id))completion {
    [_webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        if (completion) completion(error ? nil : result);
    }];
}

#pragma mark - Cookies

- (void)getCookies:(void (^)(NSArray<NSHTTPCookie *> *))completion {
    [[[[_webView configuration] websiteDataStore] httpCookieStore] getAllCookies:completion];
}

- (void)setCookies:(NSArray<NSHTTPCookie *> *)cookies completion:(void (^)(void))completion {
    id<RTCookieStore> store = [[[_webView configuration] websiteDataStore] httpCookieStore];
    dispatch_group_t group = dispatch_group_create();
    for (NSHTTPCookie *cookie in cookies) {
        dispatch_group_enter(group);
        [store setCookie:cookie completionHandler:^{ dispatch_group_leave(group); }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), completion);
}

#pragma mark - Text entry (_WKInputDelegate)

- (NSInteger)_webView:(id)webView decidePolicyForFocusedElement:(id<RTFocusedElement>)info {
    NSInteger type = info.type;
    if (type < RTInputContentEditable || type > RTInputNumberPad) return RTInputSessionAuto;
    if (!info.isUserInitiated || _releaseFocus) return RTInputSessionDisallow;

    // Without this the page field loses focus as soon as the tvOS keyboard appears.
    _releaseFocus = [_webView _retainActiveFocusedState];

    UIKeyboardType keyboard = UIKeyboardTypeDefault;
    if (type == RTInputEmail) keyboard = UIKeyboardTypeEmailAddress;
    if (type == RTInputURL) keyboard = UIKeyboardTypeURL;
    if (type == RTInputPhone || type == RTInputNumber || type == RTInputNumberPad) keyboard = UIKeyboardTypeDecimalPad;
    BOOL secure = type == RTInputPassword;
    NSString *title = info.label.length ? info.label : (info.placeholder.length ? info.placeholder : (secure ? @"Password" : @"Enter text"));
    NSString *value = secure ? @"" : (info.value ?: @"");

    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate engine:self wantsTextWithTitle:title currentValue:value secure:secure keyboard:keyboard];
    });
    return RTInputSessionDisallow; // keeps WebKit's own keyboard away; the element stays focused in the page
}

- (void)insertText:(NSString *)text {
    [_webView becomeFirstResponder];
    UIView<UIKeyInput> *content = [self contentView];
    [content selectAll:nil];
    if (text.length) [content insertText:text];
    else [content deleteBackward];
    [self cancelTextEntry];
}

- (void)cancelTextEntry {
    if (_releaseFocus) _releaseFocus();
    _releaseFocus = nil;
}

- (UIView<UIKeyInput> *)contentView {
    for (UIView *view in _webView.scrollView.subviews) {
        if ([view isKindOfClass:NSClassFromString(@"WKContentView")]) return (UIView<UIKeyInput> *)view;
    }
    return nil;
}

#pragma mark - Navigation (WKNavigationDelegate)

// Also called for every server redirect, so a redirect cannot leave the allowed hosts.
- (void)webView:(id)webView decidePolicyForNavigationAction:(id<RTNavigationAction>)action
                                            decisionHandler:(void (^)(NSInteger))decisionHandler {
    NSURL *url = action.request.URL;
    id<RTFrameInfo> target = action.targetFrame;
    if (!target) { // a new window: always refused in createWebView, which also shows the message
        decisionHandler(RTPolicyAllowWithoutAppLink);
        return;
    }
    if (url && [self.delegate engine:self shouldLoadURL:url inMainFrame:target.isMainFrame]) {
        decisionHandler(RTPolicyAllowWithoutAppLink);
        return;
    }
    decisionHandler(RTPolicyCancel);
    [self.delegate engine:self didBlockURL:url];
}

- (void)webView:(id)webView decidePolicyForNavigationResponse:(id<RTNavigationResponse>)response
                                              decisionHandler:(void (^)(NSInteger))decisionHandler {
    NSURL *url = response.response.URL;
    BOOL allowed = response.canShowMIMEType && url &&
        [self.delegate engine:self shouldLoadURL:url inMainFrame:response.isForMainFrame];
    decisionHandler(allowed ? RTPolicyAllow : RTPolicyCancel);
    if (!allowed && response.isForMainFrame) [self.delegate engine:self didBlockURL:url];
}

- (void)webView:(id)webView didStartProvisionalNavigation:(id)navigation { [self.delegate engineDidStartLoading:self]; }
- (void)webView:(id)webView didFinishNavigation:(id)navigation { [self.delegate engineDidFinishLoading:self]; }
- (void)webView:(id)webView didFailNavigation:(id)navigation withError:(NSError *)error { [self failWithError:error]; }
- (void)webView:(id)webView didFailProvisionalNavigation:(id)navigation withError:(NSError *)error { [self failWithError:error]; }

- (void)webViewWebContentProcessDidTerminate:(id)webView {
    [self cancelTextEntry];
    [self.delegate engine:self didFailWithMessage:@"The page stopped unexpectedly."];
}

- (void)failWithError:(NSError *)error {
    BOOL replaced = [error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled;
    BOOL blockedByPolicy = [error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102;
    if (replaced || blockedByPolicy) [self.delegate engineDidFinishLoading:self]; // the old page is still there
    else [self.delegate engine:self didFailWithMessage:error.localizedDescription];
}

#pragma mark - Windows and dialogs (WKUIDelegate)

// Returning nil means no window opens. Links to Roobet itself continue in this view.
- (id)webView:(id)webView createWebViewWithConfiguration:(id)configuration
                                     forNavigationAction:(id<RTNavigationAction>)action windowFeatures:(id)features {
    NSURL *url = action.request.URL;
    if (url && [self.delegate engine:self shouldLoadURL:url inMainFrame:YES]) [self loadURL:url];
    else [self.delegate engine:self didBlockURL:url];
    return nil;
}

- (void)webView:(id)webView runJavaScriptAlertPanelWithMessage:(NSString *)message
                                              initiatedByFrame:(id)frame completionHandler:(void (^)(void))completion {
    [self.delegate engine:self showDialog:message hasCancel:NO completion:^(BOOL accepted) { completion(); }];
}

- (void)webView:(id)webView runJavaScriptConfirmPanelWithMessage:(NSString *)message
                                                initiatedByFrame:(id)frame completionHandler:(void (^)(BOOL))completion {
    [self.delegate engine:self showDialog:message hasCancel:YES completion:completion];
}

@end
