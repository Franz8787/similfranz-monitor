#import <UIKit/UIKit.h>
#import "AppDelegate.h"
#import "SFHomeKey.h"

int main(int argc, char *argv[]) {
    @autoreleasepool {
        // tasto Home = SCARICA solo con il monitor in primo piano (SFHomeKey); uscendo si toglie sempre
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) { [SFHomeKey activate:YES]; }];
        [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) { [SFHomeKey activate:NO]; }];
        [nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:nil usingBlock:^(NSNotification *n) { [SFHomeKey activate:NO]; }];
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
