// similFranz Controller — morfologia dell'ECG nella regia: dati e nomi clinici (uguali alla web regia), combinazioni che il
// monitor rifiuta (spente con il motivo), un pannello a gruppi riusato nella regia (pannello «Morfologia ECG» della tessera
// Ritmo · FC) e nell'editor degli scenari (finestra «Morfologia ECG della fase»). Portato da CtlEcgMorph.kt (Android, 22/11).
// API del cuore: {"command":"set_ecg_morphology","value":{…campi parziali…}} oppure "normal"; "ecg_morphology" anche dentro
// "transition". Stato: ecg_morphology {st, st_mm, bbb, av_block, pr_ms, escape, extra, interpretation, label}.
#import <UIKit/UIKit.h>
@class CtlButton;

// elenchi @[@[valore, nome], …]
NSArray<NSArray<NSString *> *> *CtlEcgST(void);
NSArray<NSArray<NSString *> *> *CtlEcgBBB(void);
NSArray<NSArray<NSString *> *> *CtlEcgAV(void);
NSArray<NSArray<NSString *> *> *CtlEcgExtra(void);

// Morfologia (immutabile) come la vede la regia
@interface CtlMorph : NSObject
@property (nonatomic, readonly, copy) NSString *st, *bbb, *av, *esc;
@property (nonatomic, readonly) double stMm;
@property (nonatomic, readonly) NSInteger pr;
@property (nonatomic, readonly, copy) NSArray<NSString *> *extra;
@property (nonatomic, readonly) BOOL interp;
@property (nonatomic, readonly) BOOL isNormal;
+ (instancetype)normal;                                                    // tutto "none", interp YES
- (NSString *)get:(NSString *)field;                                       // st | bbb | av_block
- (CtlMorph *)copyWith:(void (^)(NSMutableDictionary *f))change;           // chiavi: st, stMm, bbb, av, pr, esc, extra, interp
@end

CtlMorph *CtlEcgOf(NSDictionary *state);
CtlMorph *CtlEcgParse(id v);                                               // oggetto dello stato o di una fase, "normal", nil
CtlMorph *CtlEcgMerge(CtlMorph *base, id partOrNormal);                    // base + modifica parziale (campi dell'API) o "normal"
id CtlEcgPayload(CtlMorph *m);                                             // "normal" oppure i soli campi che contano
NSString *CtlEcgName(NSArray<NSArray<NSString *> *> *list, NSString *v);
NSString *CtlEcgShort(CtlMorph *m, BOOL mm);                               // «STEMI inf · BAV 1°» (al più tre voci, poi «+N»)
NSString *CtlEcgShortOf(id v);
NSString *CtlEcgTrimNum(double v);
NSString *CtlEcgWhy(CtlMorph *m, NSString *field, NSString *value);        // motivo per cui non è permessa; nil = permessa
NSString *CtlEcgErrIt(NSString *e);

// Pannello a gruppi (dentro una vista che scorre). now = com'è adesso (pieno con «●»), eff = come sarà (in «Prepara»: bordo
// giallo + IN ATTESA), pick(parte, chiave, tasto) = scelta (parte: dizionario dei campi dell'API oppure "normal").
@interface CtlEcgPanel : NSObject
- (instancetype)initWithView:(UIView *)v width:(CGFloat)W now:(CtlMorph *(^)(void))now eff:(CtlMorph *(^)(void))eff
                        pick:(void (^)(id part, NSString *key, CtlButton *b))pick showInterp:(BOOL)showInterp onInterp:(void (^)(BOOL on))onInterp;
@property (nonatomic, readonly) NSMutableArray<CtlButton *> *buttons;
@property (nonatomic, readonly) UISwitch *interpSw;
@property (nonatomic, readonly) CGFloat height;
- (CGFloat)build:(CGFloat)y0;                                              // ritorna la y dopo il pannello
- (void)refresh:(BOOL)locked;
@end

// Finestra «Morfologia ECG della fase» dell'editor degli scenari: stessi gruppi della regia, si sceglie senza mandare comandi;
// «Fatto» restituisce "normal" o i campi da salvare nella fase (ecg_morphology).
@interface CtlEcgPicker : UIViewController
- (instancetype)initWithInitial:(id)initial current:(CtlMorph *)current;
@property (nonatomic, copy) void (^onDone)(id payload);
@end
