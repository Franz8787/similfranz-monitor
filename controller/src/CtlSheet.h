// similFranz Controller — pannello di scelta nel tema del controller (al posto degli action sheet di sistema). Portato da CtlSheet.kt.
// Velo scuro + carta CTL_CARD, titolo 20 pt, voci come tessere (CtlButton ≥ 48 punti) in 1-3 colonne, sezioni, scorrimento,
// «Chiudi» in basso a destra; tocco fuori = Chiudi. Modo conferma (alert): tasti affiancati, il tocco fuori non chiude.
#import <UIKit/UIKit.h>
@class CtlButton;

typedef NS_ENUM(NSInteger, CtlSheetStyle) { CtlSheetNormal = 0, CtlSheetDestructive, CtlSheetCancel };

@interface CtlSheetItem : NSObject
+ (instancetype)itemWithTitle:(NSString *)title handler:(void (^)(CtlButton *b))handler;
@property (nonatomic, copy) NSString *title, *sub, *thumb, *icon, *ident, *selectedText;   // selectedText di serie «● In uso»
@property (nonatomic) CtlSheetStyle style;
@property (nonatomic) BOOL selected, keepOpen, locked;
@property (nonatomic, copy) void (^handler)(CtlButton *b);
@end

@interface CtlSheetSection : NSObject
+ (instancetype)sectionWithTitle:(NSString *)title items:(NSArray<CtlSheetItem *> *)items empty:(NSString *)empty;
@property (nonatomic, copy) NSString *title, *empty;
@property (nonatomic, copy) NSArray<CtlSheetItem *> *items;
@end

@interface CtlSheet : NSObject
+ (instancetype)actions:(NSString *)title message:(NSString *)message;
+ (instancetype)confirm:(NSString *)title message:(NSString *)message;    // alert = YES, cancelTitle «Annulla»
+ (CtlSheet *)current;                                                     // pannello aperto (verifiche da Mac) o nil
@property (nonatomic, copy) NSString *title, *message, *banner, *cancelTitle, *idPrefix;
@property (nonatomic) NSInteger columns;                                   // 0 = automatico
@property (nonatomic) BOOL alert, hasCancel;
@property (nonatomic, copy) void (^onCancel)(void);
@property (nonatomic, readonly) UIView *root;
- (void)addItem:(CtlSheetItem *)item;
- (void)addTitle:(NSString *)title style:(CtlSheetStyle)style handler:(void (^)(void))handler;   // CtlSheetCancel = tasto di chiusura
- (void)addSection:(CtlSheetSection *)section;
- (void)present;                     // sopra tutto (finestra dell'app)
- (void)markSelected:(CtlSheetItem *)item;
- (void)note:(NSString *)text color:(UIColor *)color sec:(double)sec;
- (void)cancel;
- (void)dismiss;
@end

NSString *CtlLayoutKindName(NSString *kind);
@interface CtlLayoutThumb : UIView
- (instancetype)initWithFrame:(CGRect)frame kind:(NSString *)kind;
@end
