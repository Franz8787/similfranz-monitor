// similFranz Controller — pannello «Avanzate» (4 schede: Linee · PVC, Ventilazione, Distrattori, Esami) + trend. Portato da CtlMancanti.kt.
#import <UIKit/UIKit.h>
#import "CtlTrend.h"
@class CtlModel;

@interface CtlFxPanel : UIView
- (instancetype)initWithFrame:(CGRect)frame model:(CtlModel *)m;
@property (nonatomic, copy) BOOL (^observing)(void);
@property (nonatomic, copy) NSString *(^obsWho)(void);
@property (nonatomic, copy) void (^flash)(NSString *text);
@property (nonatomic, readonly) BOOL isOpen;
- (void)openIn:(UIView *)parent tab:(NSInteger)tab;
- (void)close;
- (void)refresh;
- (void)setMsg:(NSString *)text color:(UIColor *)color;
- (void)scrollTo:(CGFloat)y;
@end
