// similFranz Controller — visore dei PDF (UIWebView, iOS 9) con «Condividi» (UIActivityViewController) e la cartella Storia Sim.
#import <UIKit/UIKit.h>
@interface CtlPdfViewer : UIViewController
- (instancetype)initWithPath:(NSString *)path;      // path nil = elenco dei PDF della cartella Storia Sim
@end
