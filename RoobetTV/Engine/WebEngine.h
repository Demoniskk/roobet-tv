#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class WebEngine;

@protocol WebEngineDelegate <NSObject>
- (BOOL)engine:(WebEngine *)engine shouldLoadURL:(NSURL *)url inMainFrame:(BOOL)mainFrame NS_SWIFT_NAME(engine(_:shouldLoad:inMainFrame:));
- (void)engine:(WebEngine *)engine didBlockURL:(nullable NSURL *)url NS_SWIFT_NAME(engine(_:didBlock:));
- (void)engineDidStartLoading:(WebEngine *)engine;
- (void)engineDidFinishLoading:(WebEngine *)engine;
- (void)engine:(WebEngine *)engine didFailWithMessage:(NSString *)message;
/// The user selected a text field. Answer with insertText: or cancelTextEntry.
- (void)engine:(WebEngine *)engine wantsTextWithTitle:(NSString *)title
  currentValue:(NSString *)value secure:(BOOL)secure keyboard:(UIKeyboardType)keyboard;
/// alert() and confirm() from the page. Call the completion exactly once.
- (void)engine:(WebEngine *)engine showDialog:(NSString *)message
     hasCancel:(BOOL)hasCancel completion:(void (^)(BOOL accepted))completion;
@end

/// Wraps the private tvOS WKWebView. All private WebKit use in the app is in this folder.
@interface WebEngine : NSObject

/// nil when this tvOS version has no usable WebKit.
- (nullable instancetype)initWithFrame:(CGRect)frame NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, weak, nullable) id<WebEngineDelegate> delegate;
@property (nonatomic, readonly) UIView *view;
@property (nonatomic, readonly) UIScrollView *scrollView;
@property (nonatomic, readonly) BOOL canGoBack;
@property (nonatomic, readonly, nullable) NSURL *URL;

- (void)loadURL:(NSURL *)url NS_SWIFT_NAME(load(_:));
- (void)loadHTML:(NSString *)html baseURL:(NSURL *)baseURL;
- (void)reload;
- (void)goBack;
/// Pixels drawn per page point. Lower is faster but softer; games read it when they load.
- (void)setRenderScale:(CGFloat)scale;
- (void)evaluate:(NSString *)script completion:(nullable void (^)(id _Nullable result))completion;

/// Replaces the content of the field reported by wantsTextWithTitle.
- (void)insertText:(NSString *)text;
- (void)cancelTextEntry;

- (void)getCookies:(void (^)(NSArray<NSHTTPCookie *> *cookies))completion;
- (void)setCookies:(NSArray<NSHTTPCookie *> *)cookies completion:(void (^)(void))completion;

@end

NS_ASSUME_NONNULL_END
