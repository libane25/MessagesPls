#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MPLFilesPicker : NSObject
+ (void)presentFromViewController:(UIViewController *)presenter
                       completion:(void (^)(NSArray<NSURL *> *urls))completion;
@end

NS_ASSUME_NONNULL_END
